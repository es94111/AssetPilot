package attachments

import (
	"errors"
	"net/http"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 壓縮後的照片已經寫好，程式在更新資料庫之前結束。資料庫記的位置與大小要仍然相符，
// 完整備份才不會失敗，而且再執行一次就會完成。
func TestCompressStopsHalfway(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	original := pngPhoto(t)
	st.bucket.objects["p"] = original
	testdb.Exec(t, st.Store, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, object_key, filename, mime_type, byte_size, created_at)
		VALUES ('p', 'u1', 'tx', 's3', 'p', 'a', 'image/png', $1, 1)`, len(original))
	consistent := func() bool {
		key := testdb.One[string](t, st.Store, "SELECT object_key FROM transaction_attachments")
		return len(st.bucket.objects[key]) == testdb.One[int](t, st.Store, "SELECT byte_size FROM transaction_attachments")
	}
	st.bucket.before = func(r *http.Request) error { // 收尾的刪除也來不及執行
		if r.Method == http.MethodDelete {
			return errors.New("程式已經結束")
		}
		return nil
	}
	allow := refuse(t, st.Store, "transaction_attachments", "UPDATE")
	if got, err := st.service().CompressExisting(t.Context()); err != nil || got.Failed != 1 || len(st.bucket.objects) != 2 {
		t.Fatalf("%+v %v，物件 %d 個", got, err, len(st.bucket.objects))
	}
	if !consistent() {
		t.Error("中斷後，資料庫記的大小和實際的照片不同")
	}
	allow()
	st.bucket.before = nil
	got, err := st.service().CompressExisting(t.Context())
	if err != nil || got.Recompressed != 1 || !consistent() || st.bucket.objects["p"] != nil {
		t.Errorf("重新執行得到 %+v %v，相符=%v，原檔還在=%v", got, err, consistent(), st.bucket.objects["p"] != nil)
	}
}
