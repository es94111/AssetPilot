package backup

import (
	"context"
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// during 在匯出資料庫之後、讀取照片之前執行 change，再完成一次備份。
// 收集資料的每個階段都會呼叫 watch，有匯出檔、還沒有 deployment.json 的那一次就是這個時間點。
func (r *resticSite) during(change func(attempt int)) (*savedSnapshot, error) {
	r.t.Helper()
	id := r.request(202)
	conn, err := r.s.maintenanceConn(r.t.Context())
	if err != nil {
		r.t.Fatal(err)
	}
	defer func() { _ = conn.Close(context.WithoutCancel(r.t.Context())) }()
	run, err := activeRun(r.t.Context(), r.s.queries())
	if err != nil || run == nil || run.ID != id {
		r.t.Fatal(run, err)
	}
	exported := 0
	return r.s.snapshot(r.t.Context(), r.repo, run, conn, func() func() {
		if _, err := os.Stat(filepath.Join(os.TempDir(), "assetpilot-restic-"+id, "database.dump")); err == nil {
			if _, err := os.Stat(filepath.Join(os.TempDir(), "assetpilot-restic-"+id, "deployment.json")); errors.Is(err, fs.ErrNotExist) {
				exported++
				change(exported)
			}
		}
		return func() {}
	})
}

func (r *resticSite) manifest() (m manifest, folder string) {
	r.t.Helper()
	list := r.files.list()
	if len(list) != 1 {
		r.t.Fatalf("應有一份快照：%+v", list)
	}
	folder = filepath.Join(r.files.path("data"), list[0].ID, list[0].Paths[0])
	b, err := os.ReadFile(filepath.Join(folder, "manifest.json"))
	if err == nil {
		err = json.Unmarshal(b, &m)
	}
	if err != nil {
		r.t.Fatal(err)
	}
	return m, folder
}

// 備份途中使用者刪除一張照片是正常的使用，備份要繼續完成。
func TestPhotoDeletedDuringBackup(t *testing.T) {
	t.Parallel()
	r := newResticSite(t, testdb.New(t), nil)
	r.seed()
	r.attach("gone", "local")
	r.attach("kept", "local")
	saved, err := r.during(func(int) {
		if found, err := attachments.From(r.s.d).Delete(t.Context(), "owner", "tx", "gone"); err != nil || !found {
			t.Error(found, err)
		}
	})
	if err != nil || saved.knownGaps != 0 {
		t.Fatal(saved, err)
	}
	m, _ := r.manifest()
	if len(m.Attachments) != 2 || m.Attachments[0].Gap != gapDeleted || m.Attachments[0].File != "" || m.Attachments[1].Gap != "" || m.Attachments[1].File == "" {
		t.Errorf("%+v", m.Attachments)
	}
}

// 備份途中照片換了位置與大小（重新壓縮）：資料庫匯出檔記的是舊的，所以整次重新開始，兩者才對得起來。
func TestPhotoMovedDuringBackup(t *testing.T) {
	t.Parallel()
	const smaller = "smaller photo"
	move := func(r *resticSite, name string) {
		sealed, err := attachments.From(r.s.d).EncryptPhoto(t.Context(), "owner", []byte(smaller))
		if err != nil {
			t.Fatal(err)
		}
		b := r.s.bucket()
		b.mu.Lock()
		defer b.mu.Unlock()
		b.objects = map[string][]byte{"/photos/" + name: sealed} // 舊的物件已經刪除
		testdb.Exec(t, r.s.d.Store, "UPDATE transaction_attachments SET object_key = $1, byte_size = $2, mime_type = 'image/png'", name, len(smaller))
	}
	r := newResticSite(t, testdb.New(t), nil)
	r.seed()
	r.attach("photo", "s3")
	exports := 0
	if _, err := r.during(func(attempt int) {
		if exports = attempt; attempt == 1 {
			move(r, "photo-new.jpg")
		}
	}); err != nil {
		t.Fatal(err)
	}
	m, folder := r.manifest()
	if exports != 2 || len(m.Attachments) != 1 || *m.Attachments[0].ObjectKey != "photo-new.jpg" {
		t.Fatalf("匯出了 %d 次，%+v", exports, m.Attachments)
	}
	// 照還原說明把檔案放回 objectKey 之後，照片打得開，大小也和資料庫相同。
	b, err := os.ReadFile(filepath.Join(folder, m.Attachments[0].File))
	if err != nil {
		t.Fatal(err)
	}
	if plain, err := attachments.From(r.s.d).DecryptPhoto(t.Context(), "owner", b); err != nil || string(plain) != smaller {
		t.Errorf("得到 %q %v", plain, err)
	}

	// 一直在變就放棄這一次，不會無限重來。
	r = newResticSite(t, testdb.New(t), nil)
	r.seed()
	r.attach("photo", "s3")
	_, err = r.during(func(attempt int) { exports = attempt; move(r, string(rune('a'+attempt))) })
	var code resticError
	if !errors.As(err, &code) || code != "attachment_size_changed" || exports != 2 {
		t.Errorf("匯出了 %d 次，得到 %v", exports, err)
	}
	r.noStage()
}

// deleter 在第一次檢查取消時刪除檔案，剛好是列出目錄之後、讀取檔案之前。
type deleter struct {
	context.Context
	left  int
	files []string
}

func (d *deleter) Err() error {
	if d.left--; d.left == 0 {
		for _, f := range d.files {
			_ = os.RemoveAll(f)
		}
	}
	return nil
}

func TestCopyTreeSkipsVanishedFiles(t *testing.T) {
	t.Parallel()
	root := t.TempDir()
	at := func(name string) string { return filepath.Join(root, name) }
	for _, name := range []string{"a", "b", "c/inner", "d"} {
		if err := errors.Join(os.MkdirAll(filepath.Dir(at(name)), 0o700), os.WriteFile(at(name), []byte(name), 0o600), os.Chtimes(at(name), fixedNow, fixedNow)); err != nil {
			t.Fatal(err)
		}
	}
	target := filepath.Join(t.TempDir(), "copy")
	// 第 1 次檢查是根目錄，第 2 次是 a。這時 b 和 c 已經列在清單裡。
	if err := copyTree(&deleter{Context: t.Context(), left: 2, files: []string{at("b"), at("c")}}, root, target, "/none/.env"); err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]bool{"a": true, "b": false, "d": true} {
		info, err := os.Stat(filepath.Join(target, name))
		if (err == nil) != want || want && !info.ModTime().Equal(fixedNow.Truncate(time.Second)) {
			t.Errorf("%s：%v", name, err)
		}
	}
	if err := copyTree(t.Context(), at("missing"), target+"2", "/none/.env"); !errors.Is(err, fs.ErrNotExist) {
		t.Error("整個資料目錄不存在時不能當成正常：", err)
	}
}
