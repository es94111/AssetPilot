package userdata

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"errors"
	"hash/crc32"
	"io"
	"strings"
	"time"
)

// maxUnzipped 限制解壓縮後的總大小。內容可以壓得很小，沒有上限會吃光記憶體。
const maxUnzipped = 1 << 30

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

var errZip = bundleError("無法讀取 ZIP 檔，請確認上傳的是未損毀的備份檔")

// bundleReader 讀取上傳的 ZIP，同名的檔案以最後一個為準，和 JSZip 相同。
type bundleReader map[string]*zip.File

// openBundle 對應 JSZip.loadAsync(buffer, { checkCRC32: true })，先確認每個檔案都沒有損毀。
func openBundle(body []byte) (bundleReader, error) {
	z, err := zip.NewReader(bytes.NewReader(body), int64(len(body)))
	if err != nil {
		return nil, errZip
	}
	files, left := bundleReader{}, int64(maxUnzipped)
	for _, f := range z.File {
		if strings.HasSuffix(f.Name, "/") {
			continue
		}
		r, err := f.Open()
		if err != nil {
			return nil, errZip
		}
		n, err := io.Copy(io.Discard, io.LimitReader(r, left+1)) // 讀到結尾才會核對 CRC
		_ = r.Close()
		if left -= n; err != nil || left < 0 {
			return nil, errZip
		}
		files[f.Name] = f
	}
	return files, nil
}

// read 讀出一個檔案，沒有這個檔案時 ok 是 false。
func (b bundleReader) read(name string) (body []byte, ok bool, err error) {
	f := b[name]
	if f == nil {
		return nil, false, nil
	}
	r, err := f.Open()
	if err != nil {
		return nil, true, err
	}
	body, err = io.ReadAll(io.LimitReader(r, maxUnzipped))
	return body, true, errors.Join(err, r.Close())
}

// json 對應 readJsonEntry，沒有這個檔案時是 nil。
func (b bundleReader) json(name string) (any, error) {
	body, ok, err := b.read(name)
	if err != nil || !ok {
		return nil, err
	}
	var v any
	// 用第 1 版 encoding/json，重複欄位以最後一個為準，和 JavaScript 相同。
	if json.Unmarshal(body, &v) != nil {
		return nil, bundleError(name + " 格式錯誤，備份檔可能已損毀")
	}
	return v, nil
}
