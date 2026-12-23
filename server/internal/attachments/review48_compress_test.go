package attachments

import (
	"bytes"
	"errors"
	"image"
	"image/png"
	"net/http"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 48 號審查：壓縮照片時先覆寫物件再更新資料庫。兩者之間程式被結束，資料庫記的大小就永遠不對，
// 之後每一次 Restic 備份都會以 attachment_size_changed 失敗，再執行一次壓縮也修不好。
//
// 這裡讓資料庫更新與放回原檔都失敗，留下的狀態和程式在兩步之間被結束相同。
func TestReview48InterruptedCompressionLeavesWrongSize(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	img := image.NewRGBA(image.Rect(0, 0, 64, 64)) // 單色圖，重新壓縮的結果大小相同
	for i := range img.Pix {
		img.Pix[i] = 200
	}
	var b bytes.Buffer
	if err := (&png.Encoder{CompressionLevel: png.NoCompression}).Encode(&b, img); err != nil {
		t.Fatal(err)
	}
	original := b.Bytes()
	st.bucket.objects["p"] = original
	testdb.Exec(t, st.Store, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, object_key, filename, mime_type, byte_size, created_at)
		VALUES ('p', 'u1', 'tx', 's3', 'p', 'a', 'image/png', $1, 1)`, len(original))
	puts := 0
	st.bucket.before = func(r *http.Request) error {
		if r.Method == http.MethodPut {
			if puts++; puts > 1 {
				return errors.New("程式已經結束")
			}
		}
		return nil
	}
	allow := refuse(t, st.Store, "transaction_attachments", "UPDATE")
	if got, err := st.service().CompressExisting(t.Context()); err != nil || got.Failed != 1 {
		t.Fatalf("%+v %v", got, err)
	}
	allow()
	st.bucket.before = nil
	if recorded, actual := testdb.One[int](t, st.Store, "SELECT byte_size FROM transaction_attachments"), len(st.bucket.objects["p"]); recorded != actual {
		t.Logf("中斷後資料庫記的大小是 %d，實際是 %d，這時的 Restic 備份會失敗", recorded, actual)
	}

	again, err := st.service().CompressExisting(t.Context()) // 管理員重新執行
	if err != nil {
		t.Fatal(err)
	}
	recorded, actual := testdb.One[int](t, st.Store, "SELECT byte_size FROM transaction_attachments"), len(st.bucket.objects["p"])
	if recorded != actual {
		t.Errorf("重新執行後 %+v，資料庫記的大小是 %d，實際是 %d", again, recorded, actual)
	}
}
