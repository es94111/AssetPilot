package backup

import (
	"bytes"
	"encoding/json"
	jsonv2 "encoding/json/v2"
	"errors"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// 讀取備份與還原的請求，對應 lib/backupRequests.ts。

const maxRestoreFile = maxRestoreBytes + int64(overhead)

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

// readRestore 對應 readBackupRestore。
func readRestore(r *http.Request) (file []byte, phrase string, err error) {
	if mediaType(r) != "multipart/form-data" || r.Body == nil {
		return nil, "", &InputError{Code: "invalid_request"}
	}
	if r.ContentLength > maxRestoreFile+64<<10 {
		return nil, "", &InputError{Code: "too_large"}
	}
	reader, err := r.MultipartReader()
	if err != nil {
		return nil, "", &InputError{Code: "incomplete_upload"}
	}
	var hasFile, isFile, hasPhrase bool
	for {
		part, err := reader.NextRawPart()
		if errors.Is(err, io.EOF) {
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
