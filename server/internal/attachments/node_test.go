package attachments

import (
	"bytes"
	"image"
	"image/draw"
	"image/jpeg"
	"math"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestGoldenImageMime(t *testing.T) {
	for i, c := range golden.Load[struct {
		Body  []byte `json:"body"`
		Out   string `json:"out"`
		Error string `json:"error"`
	}](t, "image-mime") {
		got, err := detectImage(c.Body)
		if got != c.Out || (err == nil) != (c.Error == "") || err != nil && err.Error() != c.Error {
			t.Errorf("第 %d 筆 %q：%q %v，應為 %q %q", i, c.Body, got, err, c.Out, c.Error)
		}
	}
}

// 檔名包含路徑、大寫副檔名、中文、emoji 與過長的情況，兩邊存進資料庫的路徑要相同。
var names = []string{
	"receipt.png", "IMG.JPG", "收據 1.Png", "🌕.jpg", "a/b\\c.png", "../../etc/passwd", "..", ".", "...", ".jpg", "a.", "a.b.c", "x/", "/", "/a.png/",
	"noext", "a.ta r", "a.J-P/G", "é.jpé", "a..jpg", "a.jpg.JPG", strings.Repeat("長", 90) + ".jpeg", strings.Repeat("a", 79) + "b.png", "Kelvin.\u212a", "a b\"'%&.webp", ".a.b", "a.b/.c",
}

func TestNodeInterop(t *testing.T) {
	old := masterKey()
	for name, env := range map[string]vars{
		"沒有加密":  {},
		"單一主金鑰": {"PHOTO_MASTER_KEY": masterKey()},
		"換過主金鑰": {"PHOTO_MASTER_KEY": masterKey(), "PHOTO_MASTER_KEY_OLD": old},
		"金鑰環": {"PHOTO_MASTER_KEY": masterKey(), "KEYRING_ROOT_KEK": masterKey(), "KEYRING_ENABLE": "true",
			"JWT_SECRET": strings.Repeat("j", 40), "API_TOKEN_ENCRYPTION_KEY": strings.Repeat("a", 40)},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			st := setup(t, testdb.New(t), env)
			st.Keys = keyring.NewDB(keyring.Options{Store: st.Store, Env: st.Env, Now: st.Now, HTTP: st.HTTP, Log: st.Log})
			encrypted := len(env) > 0
			if name == "換過主金鑰" { // u1 的 DEK 用舊的主金鑰包裝
				before := setupKeys(st, vars{"PHOTO_MASTER_KEY": old})
				if _, err := before.EncryptPhoto(t.Context(), "u1", []byte("x")); err != nil {
					t.Fatal(err)
				}
			}
			var job nodeJob
			var mine []Row
			for i, filename := range names {
				body := []byte(png1x1 + filename + string(rune('A'+i)))
				saved, err := st.service().add(t.Context(), "u1", "tx", storageLocal, defaultMaxBytes, upload{filename, "image/png", body})
				if err != nil {
					t.Fatalf("%q：%v", filename, err)
				}
				job.Read = append(job.Read, saved.ID)
				row, err := st.service().queries().AttachmentsByID(t.Context(), saved.ID)
				if err != nil {
					t.Fatal(err)
				}
				mine = append(mine, Row(row))
				// u1 用 Go 建立的金鑰，u2 用 Node 建立的金鑰。
				job.Save = append(job.Save, nodeSave{"u1", "tx", filename, body}, nodeSave{"u2", "tx", filename, body})
			}
			got := node(t, st, env, job)
			for i := range names {
				if !bytes.Equal(got.Read[i], job.Save[2*i].Body) {
					t.Errorf("%q：Node 讀不回 Go 存的照片", names[i])
				}
				path := strings.Replace(mine[i].localPath(), mine[i].ID, "*", 1)
				if want := strings.Replace(got.Saved[2*i].localPath(), got.Saved[2*i].ID, "*", 1); path != want {
					t.Errorf("%q：路徑 %s，Node 是 %s", names[i], path, want)
				}
				if a, b := mine[i], got.Saved[2*i]; a.Filename != b.Filename || a.MimeType != b.MimeType || *a.ByteSize != *b.ByteSize || a.objectKey() != b.objectKey() || *a.Bucket != *b.Bucket || *a.Endpoint != *b.Endpoint {
					t.Errorf("%q：資料列不同 %+v %+v", names[i], a, b)
				}
			}
			for i, row := range got.Saved {
				raw, err := st.service().ReadStored(t.Context(), row, true)
				if err != nil || keyring.IsEncryptedPhoto(raw.Body) != encrypted {
					t.Fatalf("加密狀態不正確：%v", err)
				}
				file, err := st.service().Read(t.Context(), row)
				if err != nil || !bytes.Equal(file.Body, job.Save[i].Body) {
					t.Errorf("%q：Go 讀不回 Node 存的照片 %v", row.Filename, err)
				}
			}
		})
	}
}

// average 把圖片分成四個角落，回傳各自的平均顏色。
func average(img image.Image) (out [4][3]float64) {
	b := img.Bounds()
	rgba := image.NewRGBA(image.Rect(0, 0, b.Dx(), b.Dy()))
	draw.Draw(rgba, rgba.Rect, img, b.Min, draw.Src)
	var n [4]float64
	for y := range b.Dy() {
		for x := range b.Dx() {
			i := 0
			if 2*x >= b.Dx() {
				i++
			}
			if 2*y >= b.Dy() {
				i += 2
			}
			p := rgba.Pix[rgba.PixOffset(x, y):]
			n[i]++
			for c := range 3 {
				out[i][c] += float64(p[c])
			}
		}
	}
	for i := range out {
		for c := range 3 {
			out[i][c] /= max(1, n[i])
		}
	}
	return out
}

// 同一批圖片分別交給 sharp 和 Go。尺寸、方向、顏色、要不要壓縮和拒絕條件都要相同。
func TestCompressMatchesSharp(t *testing.T) {
	env := vars{"PHOTO_MASTER_KEY": masterKey()}
	left := setup(t, testdb.New(t), env)
	got := node(t, left, env, nodeJob{Compress: true})
	right := setup(t, testdb.New(t), env)
	for i, p := range got.Photos {
		sealed, err := right.service().EncryptPhoto(t.Context(), "u1", p.Before)
		if err != nil {
			t.Fatal(err)
		}
		right.bucket.objects[p.Name] = sealed
		mimeType := "image/any"
		if p.Name == "text" {
			mimeType = "text/plain"
		}
		testdb.Exec(t, right.Store, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, object_key, filename, mime_type, byte_size, created_at)
			VALUES ($1, 'u1', 'tx', 's3', $1, $1, $2, $3, $4)`, p.Name, mimeType, len(p.Before), i)
	}
	result, err := right.service().CompressExisting(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	failed := func(c Compressed) map[string]string {
		out := map[string]string{}
		for _, f := range c.Errors {
			out[f.ID] = f.Error
		}
		return out
	}
	nodeFailed, goFailed := failed(got.Result), failed(result)
	t.Logf("Node %+v\nGo %+v", got.Result, result)
	for _, p := range got.Photos {
		if (nodeFailed[p.Name] == "") != (goFailed[p.Name] == "") {
			t.Errorf("%s：Node 錯誤 %q，Go 錯誤 %q", p.Name, nodeFailed[p.Name], goFailed[p.Name])
			continue
		}
		row, err := right.service().queries().AttachmentsByID(t.Context(), p.Name)
		if err != nil {
			t.Fatal(err)
		}
		after, err := right.service().DecryptPhoto(t.Context(), "u1", right.bucket.objects[*row.ObjectKey]) // 壓縮後換了位置
		if err != nil {
			t.Fatal(err)
		}
		changed := !bytes.Equal(after, p.Before)
		if p.Name == "cmyk" { // 唯一刻意不同的一種：Go 不處理
			if changed || len(p.After) == 0 {
				t.Error("CMYK 應該由 sharp 壓縮、Go 保留原檔")
			}
			continue
		}
		if changed != (len(p.After) > 0) || row.MimeType != p.MimeType || *row.ByteSize != int64(len(after)) {
			t.Errorf("%s：Go 有沒有壓縮 %v（%s，%d），Node %v（%s，%d）", p.Name, changed, row.MimeType, *row.ByteSize, len(p.After) > 0, p.MimeType, p.ByteSize)
			continue
		}
		if !changed {
			continue
		}
		a, err := jpeg.Decode(bytes.NewReader(after))
		if err != nil {
			t.Fatal(p.Name, err)
		}
		b, err := jpeg.Decode(bytes.NewReader(p.After))
		if err != nil {
			t.Fatal(p.Name, err)
		}
		if a.Bounds() != b.Bounds() {
			t.Errorf("%s：尺寸 %v，Node 是 %v", p.Name, a.Bounds(), b.Bounds())
			continue
		}
		if _, gray := b.(*image.Gray); gray {
			t.Errorf("%s：sharp 改成輸出單色，Go 也要跟著改", p.Name)
		}
		worst := 0.0
		x, y := average(a), average(b)
		for i := range x {
			for c := range 3 {
				worst = max(worst, math.Abs(x[i][c]-y[i][c]))
			}
		}
		t.Logf("%s：%v，%d → Go %d、Node %d，角落平均色差 %.1f", p.Name, a.Bounds().Max, len(p.Before), len(after), len(p.After), worst)
		// P3 在 sharp 會換算成 sRGB，像素值本來就不同。
		if strings.HasPrefix(p.Name, "p3") {
			if meta := readMetadata(after, "image/jpeg"); !bytes.Equal(meta.profile, readMetadata(p.Before, map[bool]string{true: "image/png", false: "image/jpeg"}[p.Name == "p3-png"]).profile) || meta.profile == nil {
				t.Errorf("%s：色彩描述檔沒有保留", p.Name)
			}
		} else if worst > 5 {
			t.Errorf("%s：角落平均色差 %.1f", p.Name, worst)
		}
	}
}
