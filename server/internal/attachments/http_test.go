package attachments

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const operations = "data_operation_audit_log WHERE action = $1 AND result = $2 AND user_id = 'u1' AND role = 'user' AND user_agent = 'test-agent' AND ip_address = '192.0.2.1' AND metadata = $3"

func TestLifecycle(t *testing.T) {
	st := setup(t, testdb.New(t), vars{"PHOTO_MASTER_KEY": masterKey()})
	w := st.upload(photo{name: "a.png", body: png1x1 + "1"}, photo{name: `收據%22b`, mimeType: "IMAGE/anything", body: "GIF89a2"}, photo{field: "other", name: "x", body: "略過"}, photo{name: "empty.png"})
	if w.Code != http.StatusCreated {
		t.Fatal(w.Code, w.Body)
	}
	created := decode[struct {
		Attachments []uploaded `json:"attachments"`
	}](t, w.Body.Bytes()).Attachments
	if len(created) != 2 || created[0].Storage != "local" || created[1].MimeType != "image/gif" || created[1].Filename != `收據"b` {
		t.Fatalf("%+v", created)
	}
	if st.count(operations, "upload_transaction_photo", "success", `{"transaction_id":"tx","storage":"local","rows":2,"byteSize":16}`) != 1 {
		t.Error("上傳的稽核不正確")
	}
	for _, name := range st.files() {
		raw, err := os.ReadFile(filepath.Join(st.dir, name))
		if err != nil || !keyring.IsEncryptedPhoto(raw) || strings.Contains(string(raw), "PNG") {
			t.Errorf("%s 沒有加密 %v", name, err)
		}
	}
	list := decode[struct {
		Attachments []Item `json:"attachments"`
	}](t, st.do("GET", "u1", "tx/attachments", "", nil).Body.Bytes()).Attachments
	path := "tx/attachments/" + created[0].ID
	if len(list) != 2 || list[0].URL != "/api/transactions/"+path+"/file?ledgerId=book" || list[0].ByteSize != 9 || list[0].CreatedAt == 0 {
		t.Errorf("%+v", list)
	}
	w = st.do("GET", "u1", path+"/file", "", nil)
	if w.Code != 200 || w.Body.String() != png1x1+"1" || w.Header().Get("Content-Type") != "image/png" ||
		w.Header().Get("Content-Disposition") != `inline; filename="a.png"` || w.Header().Get("X-Content-Type-Options") != "nosniff" || w.Header().Get("Cache-Control") != "private, max-age=300" {
		t.Error(w.Code, w.Header(), w.Body)
	}
	// 早期資料可能有 SVG，不能在本站直接開啟。
	testdb.Exec(t, st.Store, "UPDATE transaction_attachments SET mime_type = 'image/svg+xml', filename = '圖 (1)!.svg' WHERE id = $1", created[0].ID)
	w = st.do("GET", "u1", path+"/file", "", nil)
	if w.Header().Get("Content-Type") != "application/octet-stream" || w.Header().Get("Content-Disposition") != `attachment; filename="%E5%9C%96%20(1)!.svg"` {
		t.Error(w.Header())
	}
	for _, c := range [][2]string{{"GET", "tx/attachments"}, {"GET", path + "/file"}, {"DELETE", path}, {"DELETE", "tx/attachments/none"}, {"GET", "none/attachments"}, {"POST", "none/attachments"}} {
		user := "u2"
		if strings.Contains(c[1], "none") {
			user = "u1"
		}
		if w := st.do(c[0], user, c[1], "", nil); w.Code != 404 || w.Body.String() != `{"error":"NotFound"}` {
			t.Errorf("%s %s：%d %s", c[0], c[1], w.Code, w.Body)
		}
		if w := st.do(c[0], "", c[1], "", nil); w.Code != 401 {
			t.Errorf("%s %s 沒有登入：%d", c[0], c[1], w.Code)
		}
	}
	if w := st.do("DELETE", "u1", path, "", nil); w.Code != 200 || w.Body.String() != `{"ok":true}` {
		t.Error(w.Code, w.Body)
	}
	if st.count(operations, "delete_transaction_photo", "success", `{"transaction_id":"tx","attachment_id":"`+created[0].ID+`"}`) != 1 {
		t.Error("刪除的稽核不正確")
	}
	if files := st.files(); len(files) != 1 || !strings.Contains(files[0], created[1].ID) || st.count("transaction_attachments") != 1 {
		t.Error("應該只剩下另一張", files)
	}
}

func TestReadPhotosStopsAfterOverflow(t *testing.T) {
	photos := make([]photo, maxUploads+10)
	for i := range photos {
		photos[i] = photo{name: "a.png", body: png1x1}
	}
	kind, body := form(photos...)
	files, ok := readPhotos(request(http.MethodPost, "u1", "tx/attachments", kind, body))
	if !ok || len(files) != maxUploads+1 {
		t.Errorf("應只讀到第一張超額照片，得到 %d 張，格式有效 %v", len(files), ok)
	}
}

func TestUploadRejects(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	testdb.Exec(t, st.Store, "UPDATE system_settings SET transaction_photo_max_bytes = 1572864 WHERE id = 1") // 1.5 MB 會顯示成 2
	six := make([]photo, 6)
	for i := range six {
		six[i] = photo{name: "a", body: png1x1}
	}
	good, body := form(photo{name: "a", body: png1x1})
	for name, c := range map[string]struct {
		contentType, body string
		photos            []photo
		status            int
		message           string
	}{
		"沒有內容":  {"", "", nil, 400, "上傳內容格式無效"},
		"JSON":  {"application/json", "{}", nil, 400, "上傳內容格式無效"},
		"沒有邊界":  {"multipart/form-data", string(body), nil, 400, "上傳內容格式無效"},
		"截斷":    {good, string(body[:len(body)-10]), nil, 400, "上傳內容格式無效"},
		"空的":    {good, "", nil, 400, "上傳內容格式無效"},
		"一般表單":  {"application/x-www-form-urlencoded", "photos=a", nil, 400, "請選擇照片"},
		"其他欄位":  {"", "", []photo{{field: "other", name: "a", body: png1x1}}, 400, "請選擇照片"},
		"六張":    {"", "", six, 400, "單筆交易最多上傳 5 張照片"},
		"不是圖片":  {"", "", []photo{{name: "a", mimeType: "text/plain", body: png1x1}}, 400, "只支援圖片檔案"},
		"SVG":   {"", "", []photo{{name: "a", mimeType: "Image/SVG+xml", body: "<svg/>"}}, 400, "不支援 SVG 檔案"},
		"假的PNG": {"", "", []photo{{name: "a", body: "<svg/>"}}, 400, "照片內容無法辨識為點陣圖（不支援 SVG 或其他檔案格式）"},
		"太大":    {"", "", []photo{{name: "a", body: png1x1 + strings.Repeat("x", 1572864)}}, 400, "照片不可超過 2 MB"},
	} {
		if c.photos != nil {
			contentType, b := form(c.photos...)
			c.contentType, c.body = contentType, string(b)
		}
		w := st.do("POST", "u1", "tx/attachments", c.contentType, []byte(c.body))
		if w.Code != c.status || w.Body.String() != `{"error":"`+c.message+`"}` {
			t.Errorf("%s：%d %s", name, w.Code, w.Body)
		}
	}
	if st.count("transaction_attachments") != 0 || len(st.files()) != 0 {
		t.Error("被拒絕的上傳留下了資料")
	}
	if n := st.count(operations, "upload_transaction_photo", "failed", `{"transaction_id":"tx","storage":"local","failure_reason":"不支援 SVG 檔案"}`); n != 1 {
		t.Error("失敗的稽核", n)
	}
	// 其中一張不能用就全部不存，改好後重新上傳才不會重複。
	if w := st.upload(photo{name: "a", body: png1x1}, photo{name: "b", body: "壞的"}, photo{name: "c", body: png1x1}); w.Code != 400 || st.count("transaction_attachments") != 0 || len(st.files()) != 0 {
		t.Error(w.Code, st.files())
	}
}

func TestStorageStatus(t *testing.T) {
	s := testdb.New(t)
	st := setup(t, s, vars{"MEGA_S4_PREFIX": "ignored"})
	want := `{"local":{"configured":true,"directory":"` + st.dir + `"},"s3":{"configured":true,"missing":[],"endpoint":"https://s3.eu-central-1.s4.mega.io","region":"eu-central-1","bucket":"photos","prefix":"ignored"},"maxBytes":10485760,"encryptionEnabled":false}`
	if w := st.do("GET", "admin", "attachments/storage", "", nil); w.Code != 200 || w.Body.String() != want {
		t.Errorf("%d %s\n應為 %s", w.Code, w.Body, want)
	}
	// 一般使用者看不到伺服器的路徑與儲存桶。
	want = `{"local":{"configured":true,"directory":""},"s3":{"configured":true,"missing":[],"endpoint":"","region":"","bucket":"","prefix":""},"maxBytes":10485760,"encryptionEnabled":false}`
	if w := st.do("GET", "u1", "attachments/storage", "", nil); w.Code != 200 || w.Body.String() != want {
		t.Errorf("%d %s\n應為 %s", w.Code, w.Body, want)
	}
	for _, c := range []struct {
		env     vars
		setting string
		want    string
	}{
		{nil, "s3", "s3"}, {nil, " s3 ", "s3"}, {nil, "", "local"}, {nil, "S3", "local"},
		{vars{"MEGA_S4_BUCKET": ""}, "s3", "local"},
		{vars{"S3_ENDPOINT": "https://s3.example.com"}, "s3", "local"}, // 只填 S3_ENDPOINT 時，照片的其他設定都還缺
	} {
		testdb.Exec(t, s, "UPDATE system_settings SET transaction_photo_storage = $1 WHERE id = 1", c.setting)
		all := vars{"MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "secret", "MEGA_S4_BUCKET": "photos"}
		for k, v := range c.env {
			all[k] = v
		}
		if got, _, err := setupKeys(st, all).settings(t.Context()); err != nil || got != c.want {
			t.Errorf("%v %q：%s %v", c.env, c.setting, got, err)
		}
	}
}

// 讀取失敗的文字和 Node 相同，資料庫錯誤則不能帶出內容。
func TestReadFailures(t *testing.T) {
	st := setup(t, testdb.New(t), vars{"PHOTO_MASTER_KEY": masterKey()})
	read := func(id string) *httptest.ResponseRecorder {
		return st.do("GET", "u1", "tx/attachments/"+id+"/file", "", nil)
	}
	add := func(id, storage, local, object string) {
		testdb.Exec(t, st.Store, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, local_path, object_key, filename, mime_type, byte_size, created_at)
			VALUES ($1, 'u1', 'tx', $2, $3, $4, 'a', 'image/png', 1, 1)`, id, storage, local, object)
	}
	add("missing", "local", "u1/none.png", "")
	add("escape", "local", "../secret", "")
	add("absolute", "local", "/etc/passwd", "")
	add("root", "local", "", "")
	add("object", "s3", "", "gone")
	add("unknown", "ftp", "", "")
	add("sealed", "s3", "", "sealed")
	st.bucket.objects["sealed"] = []byte("APX1" + strings.Repeat("x", 60))
	for id, want := range map[string]string{
		"missing": "找不到照片的檔案", // 不能帶出伺服器上的路徑，完整的原因在紀錄裡
		"escape":  "路徑超出允許範圍", "absolute": "路徑超出允許範圍", "root": "路徑超出允許範圍",
		"object": "S3 讀取失敗（HTTP 404）：", "unknown": "照片儲存位置無效", "sealed": "找不到使用者照片金鑰，無法解密",
	} {
		if w := read(id); w.Code != 500 || w.Body.String() != `{"error":"`+want+`"}` {
			t.Errorf("%s：%d %s", id, w.Code, w.Body)
		}
	}
	if !strings.Contains(st.log.String(), st.dir+"/u1/none.png") {
		t.Error("紀錄裡應該有完整的路徑，管理員才查得到")
	}
	if _, err := st.service().EncryptPhoto(t.Context(), "u1", nil); err != nil {
		t.Fatal(err)
	}
	if w := read("sealed"); w.Code != 500 || w.Body.String() != `{"error":"Unsupported state or unable to authenticate data"}` {
		t.Error(w.Body)
	}
	testdb.Exec(t, st.Store, "ALTER TABLE user_photo_keys RENAME TO gone")
	if w := read("sealed"); w.Code != 500 || strings.Contains(w.Body.String(), "user_photo_keys") {
		t.Error("帶出了資料庫錯誤", w.Body)
	}
}

// 還原照片時交易剛好被刪除，或使用者在另一個分頁刪除帳號，不能留下沒有主人的檔案與資料列，之後沒有功能會清掉它。
func TestRestoredPhotoNeedsItsTransaction(t *testing.T) {
	st := setup(t, testdb.New(t), nil)
	id := strings.Repeat("a", 32)
	err := st.service().RestoreFromBundle(t.Context(), "deleted-user", Row{ID: id, TransactionID: strings.Repeat("b", 32), Filename: "a.png"}, pngPhoto(t))
	if n := st.count("transaction_attachments WHERE id = $1", id); !errors.Is(err, errGone) || n != 0 || len(st.files()) != 0 {
		t.Errorf("留下 %d 列與檔案 %v（%v）", n, st.files(), err)
	}
}
