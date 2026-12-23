package userdata

import (
	"archive/zip"
	"bytes"
	"hash/crc32"
	"strings"
	"time"
)

// bundleWriter 產生和 JSZip 逐位元組相同的 ZIP：不壓縮、先寫資料夾、沒有 data descriptor。
// 檔案大小會寫進稽核，也用來和 Node 逐位元組比對。
type bundleWriter struct {
	out     bytes.Buffer
	zip     *zip.Writer
	date    uint16
	time    uint16
	folders map[string]bool
}

func newBundleWriter(now time.Time) *bundleWriter {
	now = now.UTC() // JSZip 用 UTC 寫入檔案時間
	w := &bundleWriter{
		date:    uint16((now.Year()-1980)<<9 | int(now.Month())<<5 | now.Day()),
		time:    uint16(now.Hour()<<11 | now.Minute()<<5 | now.Second()/2),
		folders: map[string]bool{},
	}
	w.zip = zip.NewWriter(&w.out)
	return w
}

func (w *bundleWriter) add(name string, body []byte) error {
	if folder, _, ok := strings.Cut(name, "/"); ok && !w.folders[folder] {
		w.folders[folder] = true
		if err := w.write(name[:len(folder)+1], nil, 0x10); err != nil {
			return err
		}
	}
	return w.write(name, body, 0)
}

func (w *bundleWriter) write(name string, body []byte, attrs uint32) error {
	f, err := w.zip.CreateRaw(&zip.FileHeader{
		Name: name, Method: zip.Store, CreatorVersion: 20, ReaderVersion: 10, ExternalAttrs: attrs,
		ModifiedDate: w.date, ModifiedTime: w.time, //nolint:staticcheck // CreateRaw 只看這兩個欄位
		CRC32: crc32.ChecksumIEEE(body), CompressedSize64: uint64(len(body)), UncompressedSize64: uint64(len(body)),
	})
	if err != nil || len(body) == 0 {
		return err
	}
	_, err = f.Write(body)
	return err
}

func (w *bundleWriter) finish() ([]byte, error) {
	err := w.zip.Close()
	return w.out.Bytes(), err
}
