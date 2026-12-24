// Package backup 負責整個資料庫的匯出與還原、Restic 定期備份，以及搬遷包。
//
// 大型資料庫都是邊讀邊寫，不會整份放進記憶體。明文的 SQL 不寫到磁碟。
package backup

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"errors"
	"strings"
	"unicode/utf8"

	"golang.org/x/crypto/scrypt"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const (
	magic       = "APB1"
	saltBytes   = 16
	nonceOffset = len(magic) + saltBytes
	headerBytes = nonceOffset + 12
	overhead    = headerBytes + 16
)

var (
	ErrInvalidFile        = errors.New("invalid_file")
	ErrUnsupportedVersion = errors.New("unsupported_version")
	ErrDecryption         = errors.New("decryption_failed")
)

// ValidPassphrase 對應 Array.from 的字元數和 TextEncoder 的位元組數。
// 檢查空白不會改變實際用來加解密的字串。
func ValidPassphrase(s string) bool {
	return len(s) <= 1024 && utf8.ValidString(s) && !strings.ContainsAny(s, "\r\n") &&
		jsin.Trim(s) != "" && utf8.RuneCountInString(s) >= 16
}

func archiveBlock(phrase string, salt []byte) (cipher.Block, error) {
	// APB1 既有參數。變更任何一項都會使舊版備份無法還原。
	key, err := scrypt.Key([]byte(phrase), salt, 32768, 8, 3, 32)
	if err != nil {
		return nil, err
	}
	defer clear(key)
	return aes.NewCipher(key)
}

func archiveGCM(phrase string, salt []byte) (cipher.AEAD, error) {
	block, err := archiveBlock(phrase, salt)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}

func EncryptArchive(sql, phrase string) ([]byte, error) {
	if sql == "" || !utf8.ValidString(sql) {
		return nil, ErrInvalidFile
	}
	if !ValidPassphrase(phrase) {
		return nil, errors.New("備份密語格式錯誤")
	}
	header := make([]byte, headerBytes)
	copy(header, magic)
	if _, err := rand.Read(header[len(magic):]); err != nil {
		return nil, err
	}
	gcm, err := archiveGCM(phrase, header[len(magic):nonceOffset])
	if err != nil {
		return nil, err
	}
	// APB1 以含 nonce 的完整檔頭為 AAD，標籤存放在密文之前。
	plaintext := []byte(sql)
	defer clear(plaintext)
	sealed := gcm.Seal(nil, header[nonceOffset:], plaintext, header)
	split := len(sealed) - gcm.Overhead()
	return bytes.Join([][]byte{header, sealed[split:], sealed[:split]}, nil), nil
}

func checkHeader(file []byte) error {
	if len(file) <= overhead || !bytes.HasPrefix(file, []byte("APB")) {
		return ErrInvalidFile
	}
	if !bytes.HasPrefix(file, []byte(magic)) {
		return ErrUnsupportedVersion
	}
	return nil
}

func decrypt(gcm cipher.AEAD, file []byte) (string, error) {
	header := file[:headerBytes]
	sealed := make([]byte, 0, len(file)-headerBytes)
	sealed = append(sealed, file[overhead:]...)
	sealed = append(sealed, file[headerBytes:overhead]...)
	plaintext, err := gcm.Open(nil, header[nonceOffset:], sealed, header)
	if err != nil {
		return "", ErrDecryption
	}
	defer clear(plaintext)
	if !utf8.Valid(plaintext) {
		return "", ErrDecryption
	}
	// Node TextDecoder 預設移除開頭的 UTF-8 BOM。
	return string(bytes.TrimPrefix(plaintext, []byte("\ufeff"))), nil
}

// DecryptSnapshot 對應一次 withNewBackupArchive 產生的檔案。只在本次呼叫內
// 共用相同 salt 的衍生金鑰，每份檔案各自驗證。任一份失敗都不回傳部分結果。
func DecryptSnapshot(files [][]byte, phrase string) ([]string, error) {
	if len(files) == 0 {
		return nil, ErrInvalidFile
	}
	var salt []byte
	for i, file := range files {
		if err := checkHeader(file); err != nil {
			return nil, err
		}
		current := file[len(magic):nonceOffset]
		if i == 0 {
			salt = current
		} else if !bytes.Equal(current, salt) {
			return nil, ErrDecryption
		}
	}
	gcm, err := archiveGCM(phrase, salt)
	if err != nil {
		return nil, err
	}
	out := make([]string, len(files))
	for i, file := range files {
		out[i], err = decrypt(gcm, file)
		if err != nil {
			return nil, err
		}
	}
	return out, nil
}

func DecryptArchive(file []byte, phrase string) (string, error) {
	rows, err := DecryptSnapshot([][]byte{file}, phrase)
	if err != nil {
		return "", err
	}
	return rows[0], nil
}
