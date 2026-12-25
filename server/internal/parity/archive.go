package parity

import (
	"bytes"
	"fmt"
	"mime/multipart"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"
)

// Retain only archives downloaded by this same local side. Nothing is loaded
// from the file system or sent to a caller-supplied URL.
func (s *Side) replayArchive(c Case) (*bytes.Buffer, string, error) {
	if c.Method != "POST" || len(c.Body) != 0 || c.Raw != nil || c.Form != nil {
		return nil, "", fmt.Errorf("%s：還原請求內容不唯一", c.Name)
	}
	if c.Replay == "bundle" && c.Path == "/api/account/data-bundle" && len(s.bundle) > 0 {
		return bytes.NewBuffer(s.bundle), "application/zip", nil
	}
	if c.Replay != "apb" || c.Path != "/api/database/import" || len(s.backup) == 0 || s.Inputs["backupPhrase"] == "" {
		return nil, "", fmt.Errorf("%s：缺少本站匯出檔或還原設定錯誤", c.Name)
	}
	buf := new(bytes.Buffer)
	writer := multipart.NewWriter(buf)
	if err := writer.WriteField("passphrase", s.Inputs["backupPhrase"]); err != nil {
		return nil, "", err
	}
	part, err := writer.CreateFormFile("file", "fixture.apb")
	if err != nil {
		return nil, "", err
	}
	if _, err = part.Write(s.backup); err != nil {
		return nil, "", err
	}
	if err = writer.Close(); err != nil {
		return nil, "", err
	}
	return buf, writer.FormDataContentType(), nil
}

var disposition = regexp.MustCompile(`^attachment; filename="assetpilot-postgres-backup-([0-9]{14})-([a-f0-9-]{36})\.apb"$`)

func (s *Side) captureBackup(c Case, res *http.Response, body []byte) ([]byte, string, error) {
	h := res.Header
	// Next.js can stream the response using HTTP/1.1 chunked framing.
	framing := h.Get("Content-Length")
	if framing == "" && slices.Equal(res.TransferEncoding, []string{"chunked"}) {
		framing = "chunked"
	}
	lengthOK := framing == "chunked" && h.Get("Content-Length") == "" || framing == strconv.Itoa(len(body))
	match := disposition.FindStringSubmatch(h.Get("Content-Disposition"))
	if c.Method != "POST" || c.Path != "/api/database/export" || len(match) != 3 || !challengeKey.MatchString(match[2]) ||
		h.Get("Content-Type") != "application/octet-stream" || !lengthOK ||
		len(body) <= 48 || !bytes.HasPrefix(body, []byte("APB1")) {
		return nil, "", fmt.Errorf("%s：備份檔名符合=%t、類型符合=%t、長度符合=%t、格式符合=%t", c.Name,
			len(match) == 3 && challengeKey.MatchString(match[2]), h.Get("Content-Type") == "application/octet-stream",
			lengthOK, bytes.HasPrefix(body, []byte("APB1")))
	}
	s.backup = body
	// Compare the exact timestamp and archive size. The random salt must
	// differ, and each ciphertext must later be accepted by its own importer.
	h.Set("Content-Disposition", disposition.ReplaceAllString(h.Get("Content-Disposition"), `attachment; filename="assetpilot-postgres-backup-${1}-[uuid].apb"`))
	return fmt.Appendf(nil, "APB1 %d %s", len(body), framing), string(body[4:20]), nil
}

// PostgreSQL 18 起，Node 會在欄位定義外重複輸出 NOT NULL。
// duplicateSQL 由測試資料庫實際的限制逐條計算，不從待比對的回應推算。
type archiveLengths struct {
	duplicateSQL int
	auditDigits  int
}

func (s *archiveLengths) mega(node, goSize int) bool {
	if goSize <= 48 || node-goSize != s.duplicateSQL {
		return false
	}
	// 下一份備份含上傳紀錄，十進位長度的位數也會影響大小。
	s.auditDigits = len(strconv.Itoa(node)) - len(strconv.Itoa(goSize))
	return true
}

func (s archiveLengths) export(left, right string) bool {
	// captureBackup 已檢查各自的 Content-Length 等於實際位元組數。
	size := func(body string) (int, bool) {
		fields := strings.Fields(body)
		if len(fields) != 3 || fields[0] != "APB1" {
			return 0, false
		}
		n, _ := strconv.Atoi(fields[1])
		return n, fields[2] == "chunked"
	}
	a, chunkA := size(left)
	b, chunkB := size(right)
	return b > 48 && chunkA == chunkB && a-b == s.duplicateSQL+s.auditDigits
}
