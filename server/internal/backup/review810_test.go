package backup

import (
	"bytes"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// 經過真正的 HTTP 連線，用分段傳輸與固定長度送出各種瀏覽器和工具的表單格式。
func TestReviewRestoreFormsOverHTTP(t *testing.T) {
	const boundary = "----WebKitFormBoundary7MA4YWxkTrZu0gW"
	file := bytes.Repeat([]byte("a\r\n--b"), 5<<20) // 30 MiB，內容含有像分隔線的文字
	filePart := "--" + boundary + "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"備份 1.apb\"\r\nContent-Type: application/octet-stream\r\n\r\n"
	phrasePart := "--" + boundary + "\r\nContent-Disposition: form-data; name=\"passphrase\"\r\n\r\n" + testPhrase + "\r\n"
	var got []byte
	var gotPhrase string
	var gotErr error
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if gotErr = checkRestore(r); gotErr == nil {
			got, gotPhrase, gotErr = readRestoreLimited(r, maxRestoreBody)
		}
	}))
	defer server.Close()
	for _, c := range []struct {
		name, end string
		fileFirst bool
		ok        bool
	}{
		{"Chrome、Firefox、Safari：結尾有換行", "--" + boundary + "--\r\n", true, true},
		{"密語在前", "--" + boundary + "--\r\n", false, true},
		{"結尾沒有換行", "--" + boundary + "--", true, true},
		{"結尾後有多餘的空行", "--" + boundary + "--\r\n\r\n", true, true},
		{"沒有結尾", "", true, false},
		{"結尾只有一半", "--" + boundary, true, false},
	} {
		for _, chunked := range []bool{false, true} {
			parts := []io.Reader{strings.NewReader(filePart), bytes.NewReader(file), strings.NewReader("\r\n")}
			size := int64(len(filePart) + len(file) + 2 + len(phrasePart) + len(c.end))
			if c.fileFirst {
				parts = append(parts, strings.NewReader(phrasePart))
			} else {
				parts = append([]io.Reader{strings.NewReader(phrasePart)}, parts...)
			}
			r, err := http.NewRequestWithContext(t.Context(), http.MethodPost, server.URL, io.MultiReader(append(parts, strings.NewReader(c.end))...))
			if err != nil {
				t.Fatal(err)
			}
			r.Header.Set("Content-Type", "multipart/form-data; boundary="+boundary)
			if r.ContentLength = size; chunked {
				r.ContentLength = -1
			}
			res, err := http.DefaultClient.Do(r)
			if err != nil {
				t.Fatal(err)
			}
			_ = res.Body.Close()
			if ok := gotErr == nil && bytes.Equal(got, file) && gotPhrase == testPhrase; ok != c.ok {
				t.Errorf("%s（分段 %v）：錯誤 %v，收到 %d 位元組", c.name, chunked, gotErr, len(got))
			}
		}
	}
}
