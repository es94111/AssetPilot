package userdata

import (
	"archive/zip"
	"hash/crc32"
	"io"
	"os"
	"strings"
	"time"
)

// compressFrom 以上的資料檔才壓縮。50 萬筆交易的 JSON 約 300 MB，不壓縮就超過上傳的上限，
// 匯得出來卻還原不回去。Node 不壓縮，但讀得懂壓縮過的檔案。照片本來就壓縮過，不再處理。
const compressFrom = 1 << 20

// bundleWriter 產生和 JSZip 逐位元組相同的 ZIP：不壓縮、先寫資料夾、沒有 data descriptor。
// 檔案大小會寫進稽核，也用來和 Node 逐位元組比對。
//
// 檔案大小和 CRC 要寫在內容前面，所以每個檔案先寫到 scratch 算出來，再搬到 out。
// 兩個都是暫存檔，大帳號匯出時不會把整份內容放進記憶體。
type bundleWriter struct {
	out, scratch *os.File
	zip          *zip.Writer
	now          time.Time
	date, time   uint16
	folders      map[string]bool
}

func newBundleWriter(now time.Time) (*bundleWriter, error) {
	out, err := tempFile()
	if err != nil {
		return nil, err
	}
	scratch, err := tempFile()
	if err != nil {
		_ = out.Close()
		return nil, err
	}
	now = now.UTC() // JSZip 用 UTC 寫入檔案時間
	return &bundleWriter{
		out: out, scratch: scratch, zip: zip.NewWriter(out), folders: map[string]bool{}, now: now,
		date: uint16((now.Year()-1980)<<9 | int(now.Month())<<5 | now.Day()),
		time: uint16(now.Hour()<<11 | now.Minute()<<5 | now.Second()/2),
	}, nil
}

// add 新增一個檔案，內容由 fill 寫入。
func (w *bundleWriter) add(name string, fill func(io.Writer) error) error {
	if folder, _, ok := strings.Cut(name, "/"); ok && !w.folders[folder] {
		w.folders[folder] = true
		if _, err := w.header(name[:len(folder)+1], 0, 0, 0x10); err != nil {
			return err
		}
	}
	if _, err := w.scratch.Seek(0, io.SeekStart); err != nil {
		return err
	}
	sum := crc32.NewIEEE()
	if err := fill(io.MultiWriter(w.scratch, sum)); err != nil {
		return err
	}
	size, err := w.scratch.Seek(0, io.SeekCurrent)
	if err != nil {
		return err
	}
	var f io.Writer
	if size >= compressFrom && !strings.HasPrefix(name, photoFolder) {
		f, err = w.zip.CreateHeader(&zip.FileHeader{Name: name, Method: zip.Deflate, Modified: w.now})
	} else {
		f, err = w.header(name, sum.Sum32(), size, 0)
	}
	if err != nil {
		return err
	}
	_, err = io.Copy(f, io.NewSectionReader(w.scratch, 0, size))
	return err
}

func (w *bundleWriter) addBytes(name string, body []byte) error {
	return w.add(name, func(out io.Writer) error { _, err := out.Write(body); return err })
}

func (w *bundleWriter) header(name string, crc uint32, size int64, attrs uint32) (io.Writer, error) {
	return w.zip.CreateRaw(&zip.FileHeader{
		Name: name, Method: zip.Store, CreatorVersion: 20, ReaderVersion: 10, ExternalAttrs: attrs,
		ModifiedDate: w.date, ModifiedTime: w.time, //nolint:staticcheck // CreateRaw 只看這兩個欄位
		CRC32: crc, CompressedSize64: uint64(size), UncompressedSize64: uint64(size),
	})
}

// finish 寫完目錄，回傳大小並回到開頭。成功後由呼叫端關閉 out。
func (w *bundleWriter) finish() (size int64, err error) {
	if err = w.zip.Close(); err != nil {
		return 0, err
	}
	if size, err = w.out.Seek(0, io.SeekCurrent); err != nil {
		return 0, err
	}
	_, err = w.out.Seek(0, io.SeekStart)
	return size, err
}
