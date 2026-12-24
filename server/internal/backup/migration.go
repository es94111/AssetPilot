package backup

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"crypto/aes"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// 換機搬遷包，對應 lib/migrationArchive.ts。內容是 gzip 壓縮後加密的 JSON，兩邊可以互相讀取。

const (
	migrationMagic   = "APM1"
	migrationVersion = 1
	migrationHeader  = int64(len(migrationMagic) + 12)
)

// MigrationPhotoDEK 與下面的型別對應 lib/migrationArchive.ts 的同名介面。
type MigrationPhotoDEK struct {
	UserID    string `json:"user_id"`
	DEK       string `json:"dek"`
	CreatedAt int64  `json:"created_at"`
}

type MigrationWebhookSecret struct {
	ID     string `json:"id"`
	Secret string `json:"secret"`
}

type MigrationSecrets struct {
	PhotoDEKs      []MigrationPhotoDEK      `json:"photoDeks"`
	WebhookSecrets []MigrationWebhookSecret `json:"webhookSecrets"`
}

type MigrationCounts struct {
	PhotoDEKs      int `json:"photoDeks"`
	WebhookSecrets int `json:"webhookSecrets"`
}

type MigrationManifest struct {
	FormatVersion      int             `json:"formatVersion"`
	CreatedAt          string          `json:"createdAt"`
	Counts             MigrationCounts `json:"counts"`
	IncludesPhotoFiles bool            `json:"includesPhotoFiles"`
	Checksum           string          `json:"checksum"`
}

// MigrationPayload 是解開並驗證過的搬遷包。SQL 每次從搬遷包重新解密，交給 RestoreSQL 使用。
type MigrationPayload struct {
	Manifest MigrationManifest
	SQL      SQLSource
	SQLBytes int64
	Secrets  MigrationSecrets
}

// ParseMigrationKey 對應 parseMigrationKey。
func ParseMigrationKey(raw string) ([]byte, error) {
	text := jsin.Trim(raw)
	if text == "" {
		return nil, errors.New("缺少搬遷金鑰（ASSETPILOT_MIGRATION_KEY 或 --key-file）")
	}
	// Node 的 base64 也接受網址用的字元、換行和省略的補位。
	text = strings.NewReplacer("-", "+", "_", "/", "\r", "", "\n", "", " ", "").Replace(text)
	key, err := base64.RawStdEncoding.DecodeString(strings.TrimRight(text, "="))
	if err != nil || len(key) != 32 {
		return nil, errors.New("搬遷金鑰必須是 base64 編碼的 32 bytes")
	}
	return key, nil
}

// GenerateMigrationKey 對應 generateMigrationKey。
func GenerateMigrationKey() string {
	var key [32]byte
	_, _ = rand.Read(key[:]) // crypto/rand 失敗時會直接中止程式
	return base64.StdEncoding.EncodeToString(key[:])
}

var errMigrationKey = errors.New("搬遷金鑰長度錯誤")

// PackMigrationArchive 對應 buildMigrationPayload 加上 packMigrationArchive，邊產生邊加密。
//
// writeSQL 通常直接呼叫 CreateSQL。dst 要從頭開始寫，失敗時內容不完整，呼叫端要刪掉。
func PackMigrationArchive(dst io.WriteSeeker, key []byte, secrets MigrationSecrets, now time.Time, writeSQL func(io.Writer) error) (manifest MigrationManifest, sqlBytes int64, err error) {
	fail := func(err error) (MigrationManifest, int64, error) { return MigrationManifest{}, 0, err }
	if len(key) != 32 {
		return fail(errMigrationKey)
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return fail(err)
	}
	header := make([]byte, migrationHeader)
	copy(header, migrationMagic)
	if _, err := rand.Read(header[len(migrationMagic):]); err != nil {
		return fail(err)
	}
	stream, err := newGCMStream(block, header[len(migrationMagic):], []byte(migrationMagic))
	if err != nil {
		return fail(err)
	}
	sealed, err := newSealWriter(dst, stream, header)
	if err != nil {
		return fail(err)
	}
	encodedSecrets, err := json.Marshal(secrets)
	if err != nil {
		return fail(err)
	}
	// 檢查碼要讀完 SQL 才算得出來，所以 manifest 放在最後。讀取的一方不看欄位順序。
	zip := gzip.NewWriter(sealed)
	out := bufio.NewWriterSize(zip, 64<<10)
	_, _ = out.WriteString(`{"sql":"`)
	text := &jsonText{w: out, sum: sha256.New()}
	if err := writeSQL(text); err != nil {
		return fail(err)
	}
	text.sum.Write([]byte{0})
	text.sum.Write(encodedSecrets)
	manifest = MigrationManifest{
		FormatVersion: migrationVersion, CreatedAt: now.UTC().Format("2006-01-02T15:04:05.000Z"),
		Counts:   MigrationCounts{len(secrets.PhotoDEKs), len(secrets.WebhookSecrets)},
		Checksum: hex.EncodeToString(text.sum.Sum(nil)),
	}
	encoded, err := json.Marshal(manifest)
	if err != nil {
		return fail(err)
	}
	_, _ = out.WriteString(`","secrets":`)
	_, _ = out.Write(encodedSecrets)
	_, _ = out.WriteString(`,"manifest":`)
	_, _ = out.Write(encoded)
	_ = out.WriteByte('}')
	for _, finish := range []func() error{out.Flush, zip.Close, sealed.Close} { // 前面的寫入錯誤會保留到 Flush
		if err := finish(); err != nil {
			return fail(err)
		}
	}
	return manifest, text.n, nil
}

var errMigrationDecrypt = errors.New("搬遷包解密失敗：金鑰錯誤或檔案已遭竄改")

// UnpackMigrationArchive 對應 unpackMigrationArchive。整份驗證通過才回傳，
// 用到 payload.SQL 的期間 src 不能關閉。
func UnpackMigrationArchive(src io.ReaderAt, size int64, key []byte) (*MigrationPayload, error) {
	if len(key) != 32 {
		return nil, errMigrationKey
	}
	header := make([]byte, migrationHeader)
	if size > migrationHeader+tagBytes {
		if _, err := src.ReadAt(header, 0); err != nil {
			return nil, err
		}
	}
	if !bytes.HasPrefix(header, []byte(migrationMagic)) {
		return nil, errors.New("不是有效的 AssetPilot 搬遷包")
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	sealed, err := openSealed(src, size, block, header[len(migrationMagic):], []byte(migrationMagic), migrationHeader)
	if errors.Is(err, ErrDecryption) {
		return nil, errMigrationDecrypt
	}
	if err != nil {
		return nil, err
	}

	sum := &countedHash{Hash: sha256.New()}
	rest, err := splitMigration(sealed, sum)
	if err != nil {
		return nil, err
	}
	sqlBytes := sum.n
	var fields struct {
		Manifest *struct {
			FormatVersion any             `json:"formatVersion"`
			CreatedAt     string          `json:"createdAt"`
			Counts        MigrationCounts `json:"counts"`
			Checksum      string          `json:"checksum"`
		} `json:"manifest"`
		Secrets jsontext.Value `json:"secrets"`
	}
	var secrets MigrationSecrets
	if json.Unmarshal(rest, &fields) != nil || fields.Manifest == nil || json.Unmarshal(fields.Secrets, &secrets) != nil {
		return nil, errMigrationFormat
	}
	m := fields.Manifest
	if m.FormatVersion != float64(migrationVersion) {
		return nil, fmt.Errorf("不支援的搬遷包版本：%v", m.FormatVersion)
	}
	// Node 對解析後的內容重新產生 JSON，搬遷包裡本來就是同一種寫法，直接用原文計算。
	_, _ = sum.Write(append([]byte{0}, fields.Secrets...)) // 雜湊不會失敗
	if hex.EncodeToString(sum.Sum(nil)) != m.Checksum {
		return nil, errors.New("搬遷包 checksum 驗證失敗")
	}
	if m.Counts != (MigrationCounts{len(secrets.PhotoDEKs), len(secrets.WebhookSecrets)}) {
		return nil, errors.New("搬遷包資料筆數與 manifest 不符")
	}
	return &MigrationPayload{
		Manifest: MigrationManifest{FormatVersion: migrationVersion, CreatedAt: m.CreatedAt, Counts: m.Counts, Checksum: m.Checksum},
		SQL: func() (io.ReadCloser, error) {
			r, w := io.Pipe()
			go func() {
				_, err := splitMigration(sealed, w)
				_ = w.CloseWithError(err) // 讀取的一方提早關閉時，寫入會失敗並結束
			}()
			return r, nil
		},
		SQLBytes: sqlBytes, Secrets: secrets,
	}, nil
}
