package golden

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"os/exec"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

// 只使用 extended.mjs 合成的測試資料。錯誤訊息不印出金鑰、明文或整份檔案。
const archivePhrase = "synthetic-backup-roundtrip-only"

func TestCrypto(t *testing.T) {
	rows := load[struct {
		Kind, Purpose, Kid, Value string
		I                         int
		Record                    keyring.WrappedKey
		DEK                       keyring.WrappedDEK
		File                      []byte
		Out                       jsontext.Value
	}](t, "crypto")
	root := sha256.Sum256([]byte("fixture-root"))
	var archives [][]byte
	var expected []string
	counts := map[string]int{}
	valid := 0
	for i, c := range rows {
		if i != c.I {
			t.Fatalf("第 %d 筆的序號不同", i)
		}
		counts[c.Kind]++
		switch c.Kind {
		case "keyring":
			k, err := keyring.UnwrapPurposeKey(c.Record, root[:], c.Purpose, c.Kid)
			if err != nil || !matchesBytes(c.Out, k) {
				t.Fatalf("第 %d 筆用途金鑰不符", i)
			}
			clear(k)
			if _, err := keyring.UnwrapPurposeKey(c.Record, root[:], c.Purpose, c.Kid+"_wrong"); err == nil {
				t.Fatalf("第 %d 筆接受不同識別碼", i)
			}
		case "photo":
			dek, err := keyring.UnwrapDEK(root[:], c.DEK)
			if err != nil {
				t.Fatalf("第 %d 筆照片金鑰不符", i)
			}
			raw, err := keyring.DecryptPhoto(dek, c.File)
			clear(dek)
			if err != nil || !matchesBytes(c.Out, raw) {
				t.Fatalf("第 %d 筆照片內容不符", i)
			}
			clear(raw)
		case "backup":
			var sql string
			if c.Out.Kind() != '"' || json.Unmarshal(c.Out, &sql) != nil {
				t.Fatalf("第 %d 筆備份缺少預期內容", i)
			}
			archives = append(archives, c.File)
			expected = append(expected, sql)
		case "passphrase":
			ok := backup.ValidPassphrase(c.Value)
			if (c.Out.Kind() != 't' && c.Out.Kind() != 'f') || ok != (c.Out.Kind() == 't') {
				t.Fatalf("第 %d 筆密語結果不符", i)
			}
			if ok {
				valid++
			}
		default:
			t.Fatalf("第 %d 筆種類不符", i)
		}
	}
	for _, kind := range []string{"keyring", "photo", "backup", "passphrase"} {
		if counts[kind] != 500 {
			t.Fatalf("%s 應有 500 筆，得到 %d", kind, counts[kind])
		}
	}
	if valid != 211 {
		t.Fatalf("密語應通過 211 筆，得到 %d", valid)
	}
	got, err := backup.DecryptSnapshot(archives, archivePhrase)
	if err != nil || len(got) != len(expected) {
		t.Fatalf("無法讀取備份組：%v", err)
	}
	for i, s := range got {
		if s != expected[i] {
			t.Fatalf("第 %d 份備份內容不符", i)
		}
	}
}

func matchesBytes(raw jsontext.Value, b []byte) bool {
	var encoded string
	return raw.Kind() == '"' && json.Unmarshal(raw, &encoded) == nil && base64.StdEncoding.EncodeToString(b) == encoded
}

func TestCryptoGoToNode(t *testing.T) {
	root := sha256.Sum256([]byte("fixture-root"))
	sample := sha256.Sum256([]byte("fixture-1"))
	wrapped, err := keyring.WrapPurposeKey(sample[:], root[:], "photo", "k_fixture_1")
	if err != nil {
		t.Fatal(err)
	}
	dek, err := keyring.WrapDEK(root[:], sample[:])
	if err != nil {
		t.Fatal(err)
	}
	photo, err := keyring.EncryptPhoto(sample[:], []byte{0xff, 0, 0x80, 1})
	if err != nil {
		t.Fatal(err)
	}
	archive, err := backup.EncryptArchive("測試\x00🙂", archivePhrase)
	if err != nil {
		t.Fatal(err)
	}
	payload, err := json.Marshal(map[string]any{"record": wrapped, "dek": dek, "photo": photo, "archive": archive})
	if err != nil {
		t.Fatal(err)
	}
	cmd := exec.CommandContext(t.Context(), "node", "--experimental-transform-types", "--import", "../../../tests/setup/register.mjs", "../../testdata/verify-go-archive.mjs")
	cmd.Stdin = bytes.NewReader(payload)
	cmd.Env = []string{"NODE_ENV=test", "TZ=UTC"}
	if err := cmd.Run(); err != nil {
		t.Fatalf("Node 無法讀取 Go 產生的金鑰、照片或備份：%v", err)
	}
}
