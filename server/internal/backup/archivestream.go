package backup

import (
	"bytes"
	"crypto/cipher"
	"crypto/rand"
	"errors"
	"io"
	"time"
	"unicode/utf8"

	"github.com/es94111/AssetPilot/server/internal/ids"
)

// archiveKey 對應 withNewBackupArchive：同一次還原的回復副本共用一把衍生金鑰，
// 才能在開始動到資料庫以前就把費時的計算做完。
type archiveKey struct {
	salt  []byte
	block cipher.Block
}

func newArchiveKey(phrase string) (*archiveKey, error) {
	if !ValidPassphrase(phrase) {
		return nil, errors.New("備份密語格式錯誤")
	}
	salt := make([]byte, saltBytes)
	if _, err := rand.Read(salt); err != nil {
		return nil, err
	}
	block, err := archiveBlock(phrase, salt)
	if err != nil {
		return nil, err
	}
	return &archiveKey{salt, block}, nil
}

// encrypt 把 write 寫出的 SQL 加密成一份 APB1，內容和 EncryptArchive 的格式相同。
func (k *archiveKey) encrypt(dst io.WriteSeeker, write func(io.Writer) error) error {
	header := append([]byte(magic), k.salt...)
	header = append(header, make([]byte, headerBytes-nonceOffset)...)
	if _, err := rand.Read(header[nonceOffset:]); err != nil {
		return err
	}
	stream, err := newGCMStream(k.block, header[nonceOffset:], header)
	if err != nil {
		return err
	}
	w, err := newSealWriter(dst, stream, header)
	if err != nil {
		return err
	}
	if err := write(w); err != nil {
		return err
	}
	return w.Close()
}

// open 解開同一把金鑰加密的檔案。
func (k *archiveKey) open(src io.ReaderAt, size int64) (SQLSource, error) {
	header, err := readHeader(src, size)
	if err != nil {
		return nil, err
	}
	if !bytes.Equal(header[len(magic):nonceOffset], k.salt) {
		return nil, ErrDecryption
	}
	source, err := openSealed(src, size, k.block, header[nonceOffset:], header, int64(headerBytes))
	if err != nil {
		return nil, err
	}
	if valid, err := validUTF8(source); err != nil {
		return nil, err
	} else if !valid {
		return nil, ErrDecryption
	}
	return source, nil
}

// OpenArchive 對應 decryptBackupArchive，但不把解開的 SQL 放進記憶體。
// 整份驗證通過才回傳。使用期間 src 不能關閉或改變。
func OpenArchive(src io.ReaderAt, size int64, phrase string) (SQLSource, error) {
	header, err := readHeader(src, size)
	if err != nil {
		return nil, err
	}
	salt := header[len(magic):nonceOffset]
	block, err := archiveBlock(phrase, salt)
	if err != nil {
		return nil, err
	}
	return (&archiveKey{salt, block}).open(src, size)
}

func readHeader(src io.ReaderAt, size int64) ([]byte, error) {
	head := make([]byte, min(size, int64(overhead)+1))
	if _, err := src.ReadAt(head, 0); err != nil && !errors.Is(err, io.EOF) {
		return nil, err
	}
	if err := checkHeader(head); err != nil {
		return nil, err
	}
	return head[:headerBytes], nil
}

// validUTF8 對應 TextDecoder 的 fatal 選項。
func validUTF8(source SQLSource) (bool, error) {
	r, err := source()
	if err != nil {
		return false, err
	}
	defer func() { _ = r.Close() }()
	buf, kept := make([]byte, 64<<10), 0
	for {
		n, err := r.Read(buf[kept:])
		n += kept
		kept = 0
		// 結尾可能只讀到半個字，留到下一次。
		for back := 1; back < utf8.UTFMax && back <= n && err == nil; back++ {
			if c := buf[n-back]; utf8.RuneStart(c) {
				if !utf8.FullRune(buf[n-back : n]) {
					kept = back
				}
				break
			}
		}
		if !utf8.Valid(buf[:n-kept]) {
			return false, nil
		}
		copy(buf, buf[n-kept:n])
		if errors.Is(err, io.EOF) {
			return true, nil
		}
		if err != nil {
			return false, err
		}
	}
}

// archiveName 對應 makeBackupArchiveFilename。
func archiveName(prefix string, now time.Time) string {
	return prefix + "-" + now.UTC().Format("20060102150405") + "-" + ids.UUID() + ".apb"
}
