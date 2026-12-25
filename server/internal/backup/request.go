package backup

import (
	"bytes"
	"context"
	"encoding/json"
	jsonv2 "encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// 讀取備份與還原的請求，對應 lib/backupRequests.ts。

const (
	maxRestoreFile = maxRestoreBytes + int64(overhead)
	maxRestoreBody = maxRestoreFile + 64<<10
)

func mediaType(r *http.Request) string {
	kind, _, _ := strings.Cut(httpapi.Header(r.Header, "Content-Type"), ";")
	return strings.ToLower(strings.TrimSpace(kind))
}

// readPassphrase 對應 readBackupPassphrase。
func readPassphrase(r *http.Request) (string, error) {
	if mediaType(r) != "application/json" || r.Body == nil {
		return "", &InputError{Code: "invalid_request"}
	}
	const limit = 8 << 10 // 1 KiB 的密語全部跳脫後是 6 KiB
	b, err := io.ReadAll(io.LimitReader(r.Body, limit+1))
	if err != nil {
		return "", &InputError{Code: "invalid_request"}
	}
	if len(b) > limit {
		return "", &InputError{Code: "invalid_passphrase"}
	}
	b = bytes.TrimPrefix(b, []byte("\ufeff"))
	var body any
	if json.Unmarshal(b, &body) != nil {
		return "", &InputError{Code: "invalid_request"}
	}
	object, _ := body.(map[string]any)
	phrase, _ := object["passphrase"].(string)
	// 落單的代理字元會被換成 U+FFFD，照樣加密的話，使用者之後打不出同樣的密語。
	if strings.ContainsRune(phrase, '\ufffd') && jsonv2.Unmarshal(b, &body) != nil {
		phrase = ""
	}
	if !ValidPassphrase(phrase) {
		return "", &InputError{Code: "invalid_passphrase"}
	}
	return phrase, nil
}

const (
	// uploadLimit 是上傳還原檔的總期限。200 MiB 在 1.5 Mbps 的手機網路大約要 19 分鐘。
	uploadLimit = 20 * time.Minute
	// uploadIdle 是多久沒有收到內容就當成斷線。手機切換基地台通常幾秒就恢復。
	uploadIdle = time.Minute
)

// checkRestore 只看標頭就能拒絕的先拒絕，不必取得還原鎖。
func checkRestore(r *http.Request) error {
	if mediaType(r) != "multipart/form-data" || r.Body == nil {
		return &InputError{Code: "invalid_request"}
	}
	if r.ContentLength > maxRestoreBody {
		return &InputError{Code: "too_large"}
	}
	return nil
}

// lockedBody 在還原鎖中途失去時停止讀取。這時別人已經可以開始還原，不能再繼續占用記憶體。
type lockedBody struct {
	io.ReadCloser
	ctx  context.Context
	slow bool // 太久沒有收到內容
}

func (b *lockedBody) Read(p []byte) (int, error) {
	if err := context.Cause(b.ctx); err != nil {
		return 0, err
	}
	n, err := b.ReadCloser.Read(p)
	b.slow = b.slow || errors.Is(err, os.ErrDeadlineExceeded)
	return n, err
}

// receive 收下上傳的檔案，最多約 200 MiB，所以要在取得還原鎖之後才呼叫。ctx 是持有鎖的期間。
func (s *Service) receive(ctx context.Context, r *http.Request) (file []byte, phrase string, err error) {
	httpapi.AllowSlowUpload(r, s.uploadIdle, s.uploadLimit)
	body, held := &lockedBody{ReadCloser: r.Body, ctx: ctx}, *r
	held.Body = body
	file, phrase, err = readRestoreLimited(&held, maxRestoreBody)
	if lost := context.Cause(ctx); lost != nil {
		return nil, "", lost
	}
	if err != nil && body.slow {
		err = &InputError{Code: "incomplete_upload", Detail: fmt.Sprintf("上傳太慢，所以停止了：超過 %s沒有收到內容，或總共超過 %s。資料沒有改變，請換較快的網路再試。", limitText(s.uploadIdle), limitText(s.uploadLimit))}
	}
	return file, phrase, err
}

// 分段上傳可能沒有 Content-Length。整份表單共用上限，包含忽略的欄位和結尾後的資料。
func readRestoreLimited(r *http.Request, limit int64) ([]byte, string, error) {
	body := &io.LimitedReader{R: r.Body, N: limit + 1}
	r.Body = io.NopCloser(body)
	file, phrase, err := readRestore(r)
	if err == nil {
		if _, readErr := io.Copy(io.Discard, body); readErr != nil {
			return nil, "", &InputError{Code: "incomplete_upload"}
		}
	}
	if body.N == 0 {
		return nil, "", &InputError{Code: "too_large"}
	}
	return file, phrase, err
}

// readRestore 對應 readBackupRestore。標頭已經由 checkRestore 檢查。
func readRestore(r *http.Request) (file []byte, phrase string, err error) {
	reader, err := r.MultipartReader()
	if err != nil {
		return nil, "", &InputError{Code: "incomplete_upload"}
	}
	var hasFile, isFile, hasPhrase bool
	for {
		part, err := reader.NextRawPart()
		if err == io.EOF { //nolint:errorlint // 包過的 EOF 表示表單沒有正常結尾
			break
		}
		if err != nil {
			return nil, "", &InputError{Code: "incomplete_upload"}
		}
		// 同名欄位只看第一個，和 FormData.get 相同。
		switch name := part.FormName(); {
		case name == "file" && !hasFile:
			hasFile, isFile = true, hasFilename(part)
			if file, err = io.ReadAll(io.LimitReader(part, maxRestoreFile+1)); err == nil && int64(len(file)) > maxRestoreFile {
				return nil, "", &InputError{Code: "too_large"}
			}
		case name == "passphrase" && !hasPhrase:
			hasPhrase = true
			var b []byte
			if b, err = io.ReadAll(io.LimitReader(part, 8<<10)); !hasFilename(part) {
				phrase = string(b)
			}
		}
		if err != nil {
			return nil, "", &InputError{Code: "incomplete_upload"}
		}
	}
	if !isFile || len(file) == 0 {
		return nil, "", &InputError{Code: "invalid_file"}
	}
	if !ValidPassphrase(phrase) {
		return nil, "", &InputError{Code: "invalid_passphrase"}
	}
	return file, phrase, nil
}

func hasFilename(part *multipart.Part) bool {
	_, params, err := mime.ParseMediaType(part.Header.Get("Content-Disposition"))
	_, ok := params["filename"]
	return err == nil && ok
}

// uploaded 解開上傳的備份。加密檔整份驗證通過才回傳，舊版 .sql 只檢查編碼與檔頭。
func uploaded(file []byte, phrase string) (source SQLSource, encrypted bool, err error) {
	if bytes.HasPrefix(file, []byte("APB")) {
		source, err = OpenArchive(bytes.NewReader(file), int64(len(file)), phrase)
		for _, known := range []error{ErrInvalidFile, ErrUnsupportedVersion, ErrDecryption} {
			if errors.Is(err, known) {
				err = &InputError{Code: known.Error()}
			}
		}
		return source, true, err
	}
	if len(file) > maxRestoreBytes {
		return nil, false, &InputError{Code: "too_large"}
	}
	source = func() (io.ReadCloser, error) { return io.NopCloser(bytes.NewReader(file)), nil }
	valid, err := validUTF8(source)
	if err == nil && valid {
		valid, err = isLegacySQL(source)
	}
	if err == nil && !valid {
		err = &InputError{Code: "invalid_file"}
	}
	return source, false, err
}
