package userdata

import (
	"archive/zip"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"strings"
)

// ZIP 的上限。上傳最多 200 MiB，照片本身已經壓縮過，解開後的總量不會比上傳多多少。
const (
	maxFiles        = 20_000    // 每張照片一個檔案。平均 100 KB 的照片，200 MiB 只放得下兩千張
	maxDirectory    = 4 << 20   // 檔案目錄的大小，正常每個檔案約 100 位元組
	maxPhotoBytes   = 50 << 20  // 單張照片。照片會整張讀進記憶體，預設的上傳上限是 10 MiB
	maxPhotosBytes  = 512 << 20 // 所有照片解開後的總量
	maxManifestSize = 64 << 10
	photoFolder     = "attachments/"
)

var errZip = bundleError("無法讀取 ZIP 檔，請確認上傳的是未損毀的備份檔")

// bundleReader 讀取上傳的 ZIP，同名的檔案以最後一個為準，和 JSZip 相同。
type bundleReader map[string]*zip.File

// directoryReader 在讀取目錄時限制總量。zip.NewReader 會把整個目錄放進記憶體，
// 檔案數寫在標頭裡但可以造假，所以只能從實際讀了多少來限制。
type directoryReader struct {
	src  io.ReaderAt
	left int
}

var errDirectory = errors.New("ZIP 的目錄太大")

func (d *directoryReader) ReadAt(p []byte, off int64) (int, error) {
	if d.left -= len(p); d.left < 0 {
		return 0, errDirectory
	}
	return d.src.ReadAt(p, off)
}

// openBundle 對應 JSZip.loadAsync(buffer, { checkCRC32: true })。
//
// 先把每個檔案讀過一遍，確認沒有損毀，也沒有超過上限。內容讀完就丟掉，不占記憶體。
func openBundle(src io.ReaderAt, size int64) (bundleReader, error) {
	limited := &directoryReader{src: src, left: maxDirectory + 128<<10} // 另外的空間用來尋找目錄的位置
	z, err := zip.NewReader(limited, size)
	if errors.Is(err, errDirectory) || err == nil && len(z.File) > maxFiles {
		return nil, bundleError(fmt.Sprintf("備份檔裡的檔案超過 %d 個，無法還原", maxFiles))
	}
	if err != nil {
		return nil, errZip
	}
	limited.left = math.MaxInt // 目錄讀完了，之後讀的是內容
	files := bundleReader{}
	data, photos := int64(maxDataBytes), int64(maxPhotosBytes)
	for _, f := range z.File {
		if strings.HasSuffix(f.Name, "/") {
			continue
		}
		if strings.HasPrefix(f.Name, photoFolder) {
			err = verify(f, &photos, maxPhotoBytes, "備份檔裡的照片")
		} else {
			err = verify(f, &data, maxDataBytes, "備份檔裡的資料")
		}
		if err != nil {
			return nil, err
		}
		files[f.Name] = f
	}
	return files, nil
}

// verify 讀過整個檔案。left 是同類檔案剩下的總量，most 是單一檔案的上限。
func verify(f *zip.File, left *int64, most int64, what string) error {
	r, err := f.Open()
	if err != nil {
		return errZip
	}
	defer func() { _ = r.Close() }()
	total := *left
	n, err := io.Copy(io.Discard, io.LimitReader(r, min(total, most)+1)) // 讀到結尾才會核對 CRC
	*left -= n
	switch {
	case err != nil:
		return errZip
	case n > total:
		return bundleError(what + "解開後太大，無法還原")
	case n > most:
		return bundleError(fmt.Sprintf("%s有一個超過 %d MB，無法還原", what, most>>20))
	}
	return nil
}

func (b bundleReader) hasPhoto(id string) bool { return b[photoFolder+id] != nil }

// photo 讀出一張照片，沒有這個檔案時 ok 是 false。大小在 openBundle 已經確認過。
func (b bundleReader) photo(id string) (body []byte, ok bool, err error) {
	f := b[photoFolder+id]
	if f == nil {
		return nil, false, nil
	}
	r, err := f.Open()
	if err != nil {
		return nil, true, err
	}
	body, err = io.ReadAll(io.LimitReader(r, maxPhotoBytes))
	return body, true, errors.Join(err, r.Close())
}

// manifest 讀出 manifest.json，沒有這個檔案時是 nil。
func (b bundleReader) manifest() (any, error) {
	const name = "manifest.json"
	f := b[name]
	if f == nil {
		return nil, nil
	}
	r, err := f.Open()
	if err != nil {
		return nil, err
	}
	body, err := io.ReadAll(io.LimitReader(r, maxManifestSize))
	if err = errors.Join(err, r.Close()); err != nil {
		return nil, err
	}
	var v any
	// 用第 1 版 encoding/json，重複欄位以最後一個為準，和 JavaScript 相同。
	if json.Unmarshal(body, &v) != nil {
		return nil, bundleError(name + " 格式錯誤，備份檔可能已損毀")
	}
	return v, nil
}

// each 逐列讀取一張表，沒有這個檔案時什麼都不做，舊備份會缺少較新的表。
// 每次呼叫都從頭讀起，資料庫交易重跑時可以再讀一次。
func (b bundleReader) each(table string, columns map[string]bool, fn func(row) error) (count int, err error) {
	f := b[dataFile(table)]
	if f == nil {
		return 0, nil
	}
	src, err := f.Open()
	if err != nil {
		return 0, err
	}
	defer func() { _ = src.Close() }()
	r := newRowReader(src, table, columns)
	for {
		v, err := r.next()
		if errors.Is(err, io.EOF) {
			return r.count, nil
		}
		if err == nil {
			err = fn(v)
		}
		if err != nil {
			return r.count, err
		}
	}
}
