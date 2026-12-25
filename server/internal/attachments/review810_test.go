package attachments

import (
	"os"
	"path/filepath"
	"syscall"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

func reviewService(root string) *Service {
	return From(&core.Deps{Env: config.FromMap(vars{"TRANSACTION_PHOTO_LOCAL_DIR": root}), Keys: keyring.Static{}})
}

func reviewWrite(t *testing.T, path string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte("old"), 0o600); err != nil {
		t.Fatal(err)
	}
}

// 改用 os.Root 之後，既有部署的各種資料夾形態都要能讀、改寫、新增與刪除。
func TestReviewExistingPhotoFolders(t *testing.T) {
	for name, prepare := range map[string]func(t *testing.T) (root, stored string){
		"一般資料夾": func(t *testing.T) (string, string) {
			root := t.TempDir()
			reviewWrite(t, filepath.Join(root, "u1/tx/a.png"))
			return root, "u1/tx/a.png"
		},
		"照片資料夾是絕對符號連結": func(t *testing.T) (string, string) {
			disk, root := t.TempDir(), filepath.Join(t.TempDir(), "photos")
			reviewWrite(t, filepath.Join(disk, "u1/tx/a.png"))
			if err := os.Symlink(disk, root); err != nil {
				t.Fatal(err)
			}
			return root, "u1/tx/a.png"
		},
		"上層是符號連結、結尾有斜線": func(t *testing.T) (string, string) {
			disk, link := t.TempDir(), filepath.Join(t.TempDir(), "uploads")
			reviewWrite(t, filepath.Join(disk, "photos/u1/tx/a.png"))
			if err := os.Symlink(disk, link); err != nil {
				t.Fatal(err)
			}
			return link + "/photos/", "u1/tx/a.png"
		},
		"設定是相對路徑": func(t *testing.T) (string, string) {
			t.Chdir(t.TempDir())
			reviewWrite(t, "uploads/transaction-photos/u1/tx/a.png")
			return "", "u1/tx/a.png"
		},
		"資料庫存的是資料夾內的絕對路徑": func(t *testing.T) (string, string) {
			root := t.TempDir()
			at := filepath.Join(root, "u1/tx/a.png")
			reviewWrite(t, at)
			return root, at
		},
		"資料庫存的路徑有多餘的 ./ 與 ..": func(t *testing.T) (string, string) {
			root := t.TempDir()
			reviewWrite(t, filepath.Join(root, "u1/tx/a.png"))
			return root, "./u1/other/../tx/a.png"
		},
		"檔名有中文與空白": func(t *testing.T) (string, string) {
			root := t.TempDir()
			reviewWrite(t, filepath.Join(root, "u1/tx/舊 照片.png"))
			return root, "u1/tx/舊 照片.png"
		},
		"子資料夾是另一個掛載點": func(t *testing.T) (string, string) {
			at, err := os.MkdirTemp("/dev/shm", "review810-")
			if err != nil {
				t.Skip(err)
			}
			t.Cleanup(func() { _ = os.RemoveAll(at) })
			var outer, inner syscall.Stat_t
			if syscall.Stat("/dev", &outer) != nil || syscall.Stat("/dev/shm", &inner) != nil || outer.Dev == inner.Dev {
				t.Skip("/dev/shm 不是獨立的掛載點")
			}
			reviewWrite(t, filepath.Join(at, "a.png"))
			return "/dev", "shm/" + filepath.Base(at) + "/a.png"
		},
	} {
		t.Run(name, func(t *testing.T) {
			root, stored := prepare(t)
			s := reviewService(root)
			row := Row{Storage: storageLocal, LocalPath: &stored, UserID: "u1", TransactionID: "tx", ID: "a", Filename: "a.png"}
			for _, verify := range []bool{false, true} {
				if got, err := s.ReadStored(t.Context(), row, verify); err != nil || string(got.Body) != "old" {
					t.Errorf("verify=%v 讀不到舊照片：%v", verify, err)
				}
			}
			if err := s.overwriteLocal(row, []byte("new")); err != nil {
				t.Errorf("無法改寫：%v", err)
			}
			if got, err := s.ReadStored(t.Context(), row, true); err != nil || string(got.Body) != "new" {
				t.Errorf("改寫後讀不到：%v", err)
			}
			if err := s.remove(t.Context(), row); err != nil {
				t.Errorf("無法刪除：%v", err)
			}
			if root != "/dev" {
				added := Row{Storage: storageLocal, UserID: "u9", TransactionID: "tx", ID: "b", Filename: "b.png"}
				if err := s.save(t.Context(), &added, []byte(png1x1)); err != nil {
					t.Fatalf("無法新增：%v", err)
				}
				dir, _ := s.root()
				info, err := os.Stat(filepath.Join(dir, added.localPath()))
				if err != nil || info.Mode().Perm() != 0o644 {
					t.Errorf("新照片的權限應是 0644：%v %v", info, err)
				}
				if err := s.removeLocal("u9", true); err != nil {
					t.Error(err)
				}
				if _, err := os.Stat(filepath.Join(dir, "u9")); !os.IsNotExist(err) {
					t.Error("使用者的資料夾沒有刪除")
				}
			}
		})
	}
}

// 記錄行為差異：照片資料夾「裡面」用絕對路徑的符號連結，即使指向資料夾內，os.Root 也會拒絕。
// v8.0.1 讀得到。
func TestReviewAbsoluteLinkInsideRoot(t *testing.T) {
	root := t.TempDir()
	reviewWrite(t, filepath.Join(root, "moved/tx/a.png"))
	if err := os.Symlink(filepath.Join(root, "moved"), filepath.Join(root, "u1")); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink("moved", filepath.Join(root, "u2")); err != nil {
		t.Fatal(err)
	}
	for user, readable := range map[string]bool{"u1": false, "u2": true} {
		path := user + "/tx/a.png"
		_, err := reviewService(root).ReadStored(t.Context(), Row{Storage: storageLocal, LocalPath: &path}, false)
		if (err == nil) != readable {
			t.Errorf("%s 讀取結果 %v，預期可讀 %v", user, err, readable)
		}
	}
}
