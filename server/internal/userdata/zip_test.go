package userdata_test

import (
	"archive/zip"
	"bytes"
	"io"
	"testing"
)

type entry struct{ name, body string }

// makeZip 用一般的壓縮方式建立 ZIP，模擬使用者解開後重新壓縮的備份。
func makeZip(t testing.TB, entries ...entry) []byte {
	t.Helper()
	var out bytes.Buffer
	w := zip.NewWriter(&out)
	for _, e := range entries {
		f, err := w.Create(e.name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := io.WriteString(f, e.body); err != nil {
			t.Fatal(err)
		}
	}
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

// compareZips 要求兩個 ZIP 逐位元組相同。不同時列出是哪一個檔案。
func compareZips(t *testing.T, got, want []byte) {
	t.Helper()
	if bytes.Equal(got, want) {
		return
	}
	t.Errorf("Go 的 ZIP 有 %d 位元組，Node 有 %d 位元組，內容不同", len(got), len(want))
	files := func(b []byte) map[string]string {
		z, err := zip.NewReader(bytes.NewReader(b), int64(len(b)))
		if err != nil {
			t.Fatal(err)
		}
		out := map[string]string{}
		for _, f := range z.File {
			r, err := f.Open()
			if err != nil {
				t.Fatal(err)
			}
			body, err := io.ReadAll(r)
			if err != nil {
				t.Fatal(f.Name, err)
			}
			out[f.Name] = string(body)
		}
		return out
	}
	a, b := files(got), files(want)
	for name := range b {
		if a[name] != b[name] {
			t.Errorf("%s\nGo   %.1500s\nNode %.1500s", name, a[name], b[name])
		}
	}
	if len(a) != len(b) {
		t.Errorf("Go 有 %d 個檔案，Node 有 %d 個", len(a), len(b))
	}
}
