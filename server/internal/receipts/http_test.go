package receipts

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"net/textproto"
	"path/filepath"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	path  = "/api/transactions/receipt-ocr"
	photo = "\x89PNG\r\n\x1a\n收據"
)

// site 是設定好供應商的伺服器，也扮演供應商。
type site struct {
	*testapi.API
	t      *testing.T
	db     *store.Store
	reply  *http.Response
	broken bool
	sent   *http.Request
	body   []byte
}

func (s *site) RoundTrip(r *http.Request) (*http.Response, error) {
	s.sent = r
	s.body, _ = io.ReadAll(r.Body)
	if s.broken {
		return nil, io.ErrUnexpectedEOF
	}
	if err := r.Context().Err(); err != nil {
		return nil, err
	}
	return s.reply, nil
}

func (s *site) answer(status int, contentType, body string) {
	s.sent, s.body = nil, nil
	s.reply = &http.Response{StatusCode: status, Header: http.Header{"Content-Type": {contentType}}, Body: io.NopCloser(strings.NewReader(body))}
}

func open(t *testing.T, db *store.Store, env map[string]string) *site {
	t.Helper()
	s := &site{t: t, db: db}
	vars := map[string]string{"TRANSACTION_PHOTO_LOCAL_DIR": filepath.Join(t.TempDir(), "photos")}
	for k, v := range env {
		vars[k] = v
	}
	s.API = testapi.New(t, db, func(rt *httpapi.Router, d *core.Deps) {
		d.Env, d.HTTP, d.Keys = config.FromMap(vars), &http.Client{Transport: s}, keyring.Static{}
		d.Audit = audit.New(audit.Options{Store: db, Env: d.Env, Now: d.Now, Log: d.Log})
		Register(rt, d)
		attachments.Register(rt, d)
	})
	return s
}

func (s *site) scan(user, body string, status int) outcome {
	s.t.Helper()
	return testapi.Read[outcome](s.t, s.Do(user, "POST", path, body), status)
}

func upload(mimeType, image string) string {
	b, _ := json.Marshal(map[string]string{"imageBase64": base64.StdEncoding.EncodeToString([]byte(image)), "mimeType": mimeType})
	return string(b)
}

var custom = map[string]string{"RECEIPT_OCR_PROVIDER": " HTTP ", "RECEIPT_OCR_ENDPOINT": "https://ocr.example.test/api", "RECEIPT_OCR_API_KEY": "secret-key"}

func TestScan(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s := open(t, db, custom)
	s.answer(200, "application/json; charset=utf-8", `{"total":1280,"date":"2026-10-01","merchant":"測試商店","secret":"不可外流"}`)
	s.Want("u1", "POST", path, upload(" Image/PNG ", photo), 200,
		`{"status":"ok","provider":"http","draft":{"amount":1280,"currency":null,"date":"2026-10-01","merchant":"測試商店"},"warnings":[]}`)
	if s.sent.URL.String() != "https://ocr.example.test/api" || s.sent.Header.Get("Authorization") != "Bearer secret-key" ||
		s.sent.Header.Get("X-Image-Mime-Type") != "image/png" || string(s.body) != photo {
		t.Errorf("送出 %v %v %q", s.sent.URL, s.sent.Header, s.body)
	}
	got := testdb.One[string](t, db, "SELECT role || ' ' || result || ' ' || metadata FROM data_operation_audit_log WHERE action = 'receipt_ocr' AND user_id = 'u1'")
	if want := `user success {"provider":"http","status":"ok","source":"upload","fields":{"amount":true,"date":true,"merchant":true},"warnings":[]}`; got != want {
		t.Errorf("稽核得到 %s，應為 %s", got, want)
	}

	for body, want := range map[string]int{
		"": 400, "{": 400, "[]": 400, "null": 400, "{}": 400, `{"imageBase64":"QUJD"}`: 400, `{"mimeType":"image/png"}`: 400,
		`{"imageBase64":"###","mimeType":"image/png"}`: 400, `{"transactionId":"tx"}`: 400, `{"attachmentId":"a"}`: 400,
		`{"transactionId":"tx","attachmentId":"missing"}`: 404,
	} {
		if w := s.Do("u1", "POST", path, body); w.Code != want {
			t.Errorf("%s 得到 %d %s，應為 %d", body, w.Code, w.Body, want)
		}
	}
	if w := s.Do("", "POST", path, "{}"); w.Code != 401 {
		t.Errorf("沒有登入得到 %d", w.Code)
	}
	s.answer(200, "", "")
	if out := s.scan("u1", upload("image/svg+xml", "<svg/>"), 200); out.Status != "failed" || out.Draft != nil || out.Warnings[0] != "unsupported_mime_type" || s.sent != nil {
		t.Errorf("不支援的格式得到 %+v", out)
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM transactions"); n != 0 {
		t.Error("辨識不可以寫入交易")
	}
}

// 供應商出錯時照樣回 200，讓使用者改成手動輸入。訊息不可以帶出金鑰。
func TestProviderReplies(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s := open(t, db, custom)
	for _, c := range []struct {
		status      int
		contentType string
		reply       string
		want        string // 金額 店名，或錯誤訊息
	}{
		{200, "text/plain", "全家便利商店\n總計 NT$ 128", "128 全家便利商店"},
		{200, "text/plain", ` {"text":"全家便利商店\nTotal 45"}`, "45 全家便利商店"},
		{200, "text/plain", "{壞掉的 45", "45 "},
		{200, "application/json", "\ufeff" + `{"text":"總計 999","amount":350,"store":"測試商店"}`, "350 測試商店"},
		{200, "application/json", `{"amount":null,"total":12.5}`, "12.5 "},
		{200, "application/json", `[]`, " "},
		{200, "application/json", `5`, " "},
		{200, "application/json", `<html>`, "OCR 辨識失敗：回應不是有效的 JSON"},
		{500, "text/plain", "secret-key", "OCR 辨識失敗：OCR 供應商回應 500"},
		{0, "", "", "OCR 辨識失敗：fetch failed"},
	} {
		s.answer(c.status, c.contentType, c.reply)
		s.broken = c.status == 0
		out := s.scan("u1", upload("image/png", photo), 200)
		got := out.Message
		if out.Status == "ok" {
			amount, merchant := "", ""
			if out.Draft.Amount != nil {
				b, _ := json.Marshal(*out.Draft.Amount)
				amount = string(b)
			}
			if out.Draft.Merchant != nil {
				merchant = *out.Draft.Merchant
			}
			got = amount + " " + merchant
		}
		if got != c.want || out.Draft == nil {
			t.Errorf("%d %s %s\n得到 %q（%+v）\n應為 %q", c.status, c.contentType, c.reply, got, out, c.want)
		}
	}
	slow := open(t, db, map[string]string{"RECEIPT_OCR_PROVIDER": "http", "RECEIPT_OCR_ENDPOINT": "http://ocr.example.test", "RECEIPT_OCR_TIMEOUT_MS": "0.0001"})
	slow.answer(200, "text/plain", "")
	if out := slow.scan("u1", upload("image/png", photo), 200); out.Message != "OCR 辨識失敗：This operation was aborted" {
		t.Errorf("逾時得到 %+v", out)
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM data_operation_audit_log WHERE action = 'receipt_ocr' AND result = 'failed'"); n != 4 {
		t.Errorf("失敗的稽核有 %d 筆，應為 4", n)
	}
}

func TestProviderKeepsReceiptAtConfiguredEndpoint(t *testing.T) {
	for _, name := range []string{"http", "ocrspace"} {
		p := load(config.FromMap(map[string]string{
			"RECEIPT_OCR_PROVIDER": name, "RECEIPT_OCR_ENDPOINT": "https://ocr.example.test/api", "RECEIPT_OCR_API_KEY": "test-key",
		}))
		s := &site{}
		client := &http.Client{Transport: s}
		s.answer(http.StatusTemporaryRedirect, "text/plain", "")
		s.reply.Header.Set("Location", "https://other.example.test/scan")
		_, err := p.recognize(t.Context(), client, []byte(photo), "image/png")
		if err == nil || err.Error() != "OCR 供應商回應 307" || s.sent == nil || s.sent.URL.String() != p.endpoint || client.CheckRedirect != nil {
			t.Errorf("%s 不應重送收據或更改共用用戶端：%v", name, err)
		}
	}
}

func TestProviderHidesReflectedSettings(t *testing.T) {
	p := load(config.FromMap(map[string]string{"RECEIPT_OCR_PROVIDER": "ocrspace", "RECEIPT_OCR_API_KEY": "test-key"}))
	for _, detail := range []string{p.key, p.endpoint, strings.Repeat("x", 118) + p.key} {
		s := &site{}
		s.answer(http.StatusOK, "application/json", `{"IsErroredOnProcessing":true,"ErrorMessage":"`+detail+`"}`)
		_, err := p.recognize(t.Context(), &http.Client{Transport: s}, []byte(photo), "image/png")
		if err == nil || err.Error() != "OCR.space 處理失敗" {
			t.Error("供應商複述設定時應改用通用的錯誤訊息")
		}
	}
}

func TestConfiguration(t *testing.T) {
	for _, c := range []struct {
		provider, endpoint, key string
		want                    bool
	}{
		{"", "https://a.test", "", false}, {"other", "https://a.test", "k", false}, {"http", "", "", false}, {"http", "a.test/x", "", false}, {"http", "ftp://a.test", "", false},
		{"http", "https://a.test", "", true}, {"HTTP", "http://a.test", "", true}, {"http", "http://a.test", "k", false}, {"http", "https://a.test", "k", true},
		{"ocrspace", "", "k", true}, {"ocrspace", "", "", false}, {"ocrspace", "", " ", false}, {"ocrspace", "http://a.test", "k", false}, {"ocrspace", "https://a.test", "k", true},
	} {
		p := load(config.FromMap(map[string]string{"RECEIPT_OCR_PROVIDER": c.provider, "RECEIPT_OCR_ENDPOINT": c.endpoint, "RECEIPT_OCR_API_KEY": c.key}))
		if p.ready() != c.want {
			t.Errorf("%+v 得到 %v", c, p.ready())
		}
	}
	for text, want := range map[string]int{"": defaultMaxBytes, "0": defaultMaxBytes, "-1": defaultMaxBytes, "x": defaultMaxBytes, "Infinity": defaultMaxBytes, "5.9": 5, "1e9": limitMaxBytes} {
		if got := load(config.FromMap(map[string]string{"RECEIPT_OCR_MAX_BYTES": text})).maxBytes; got != want {
			t.Errorf("上限 %q 得到 %d，應為 %d", text, got, want)
		}
	}
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s := open(t, db, map[string]string{"RECEIPT_OCR_MAX_BYTES": "20"})
	s.Want("u1", "POST", path, upload("image/png", photo), 200, `{"status":"unavailable","provider":"none",
		"draft":{"amount":null,"currency":null,"date":null,"merchant":null},"warnings":["provider_not_configured"],"message":"未設定 OCR 供應商"}`)
	for size, want := range map[int]int{21: 413, 40_000: 413} { // 圖片太大、請求太大
		if w := s.Do("u1", "POST", path, upload("image/png", strings.Repeat("x", size))); w.Code != want {
			t.Errorf("%d 個位元組得到 %d %s", size, w.Code, w.Body)
		}
	}
}

func TestOCRSpace(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s := open(t, db, map[string]string{"RECEIPT_OCR_PROVIDER": "ocrspace", "RECEIPT_OCR_API_KEY": " space-key "})
	s.answer(200, "application/json", `{"IsErroredOnProcessing":false,"ParsedResults":[{"ParsedText":"全家便利商店\n日期: 2026-10-01"},null,{"ParsedText":"總計 NT$ 128"}]}`)
	s.Want("u1", "POST", path, upload("image/png", photo), 200,
		`{"status":"ok","provider":"ocrspace","draft":{"amount":128,"currency":"TWD","date":"2026-10-01","merchant":"全家便利商店"},"warnings":[]}`)
	_, params, err := mime.ParseMediaType(s.sent.Header.Get("Content-Type"))
	if err != nil || s.sent.URL.String() != ocrSpace || s.sent.Header.Get("apikey") != "space-key" {
		t.Fatalf("送出 %v %v %v", s.sent.URL, s.sent.Header, err)
	}
	form, err := multipart.NewReader(bytes.NewReader(s.body), params["boundary"]).ReadForm(1 << 20)
	if err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]string{"language": "cht", "OCREngine": "2", "scale": "true", "detectOrientation": "true"} {
		if got := form.Value[name]; len(got) != 1 || got[0] != want {
			t.Errorf("%s 是 %v", name, got)
		}
	}
	if f := form.File["file"]; len(f) != 1 || f[0].Filename != "receipt" || f[0].Header.Get("Content-Type") != "image/png" || f[0].Size != int64(len(photo)) {
		t.Errorf("檔案是 %+v", f)
	}
	for reply, want := range map[string]string{
		`{"IsErroredOnProcessing":true,"ErrorMessage":["Invalid","API key"]}`: "OCR 辨識失敗：Invalid API key",
		`{"IsErroredOnProcessing":true,"ErrorMessage":"忙碌"}`:                  "OCR 辨識失敗：忙碌",
		`{"IsErroredOnProcessing":true}`:                                      "OCR 辨識失敗：OCR.space 處理失敗",
	} {
		s.answer(200, "application/json", reply)
		if out := s.scan("u1", upload("image/png", photo), 200); out.Message != want {
			t.Errorf("%s 得到 %+v", reply, out)
		}
	}
}

// 用已經加密存放的附件辨識。別人的附件和不存在的一樣。
func TestStoredPhoto(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.User(t, db, "u2")
	testdb.Exec(t, db, "INSERT INTO transactions (id, user_id, type, amount, date, created_at, updated_at) VALUES ('tx', 'u1', 'expense', 1, '2026-12-23', 1, 1)")
	s := open(t, db, custom)
	var b bytes.Buffer
	form := multipart.NewWriter(&b)
	part, err := form.CreatePart(textproto.MIMEHeader{"Content-Disposition": {`form-data; name="photos"; filename="a.png"`}, "Content-Type": {"image/png"}})
	if err == nil {
		_, err = part.Write([]byte(photo))
	}
	if err != nil || form.Close() != nil {
		t.Fatal(err)
	}
	if w := s.Do("u1", "POST", "/api/transactions/tx/attachments", b.String(), "Content-Type", form.FormDataContentType()); w.Code != 201 && w.Code != 200 {
		t.Fatalf("上傳得到 %d %s", w.Code, w.Body)
	}
	id := testdb.One[string](t, db, "SELECT id FROM transaction_attachments")
	body := `{"transactionId":" tx ","attachmentId":"` + id + `"}`
	s.answer(200, "text/plain", "總計 88")
	if out := s.scan("u1", body, 200); out.Status != "ok" || *out.Draft.Amount != 88 || string(s.body) != photo {
		t.Errorf("得到 %+v，送出 %q", out, s.body)
	}
	s.answer(200, "text/plain", "")
	s.scan("u2", body, 404)
	s.scan("u1", strings.Replace(body, " tx ", "other", 1), 404)
	if s.sent != nil {
		t.Error("讀到別人的附件")
	}
	small := open(t, db, map[string]string{"RECEIPT_OCR_PROVIDER": "http", "RECEIPT_OCR_ENDPOINT": "https://ocr.example.test", "RECEIPT_OCR_MAX_BYTES": "3"})
	if out := small.scan("u1", body, 200); out.Status != "failed" || out.Warnings[0] != "image_unreadable" || out.Message != "影像超過 OCR 上限" {
		t.Errorf("附件太大得到 %+v", out)
	}
}
