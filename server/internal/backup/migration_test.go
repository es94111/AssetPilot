package backup

import (
	"bytes"
	"compress/gzip"
	"crypto/aes"
	"crypto/cipher"
	"encoding/base64"
	"encoding/json/v2"
	"errors"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var migrationSecrets = MigrationSecrets{
	PhotoDEKs:      []MigrationPhotoDEK{{UserID: "u<1>&\u2028", DEK: base64.StdEncoding.EncodeToString(bytes.Repeat([]byte{7}, 32)), CreatedAt: 1766460000000}},
	WebhookSecrets: []MigrationWebhookSecret{{ID: "w1", Secret: "whsec \"引號\" \\ \x01\x7f\n🙂"}},
}

func migrationKey(t testing.TB) (raw string, key []byte) {
	t.Helper()
	raw = GenerateMigrationKey()
	key, err := ParseMigrationKey(" " + raw + "\n")
	if err != nil {
		t.Fatal(err)
	}
	return raw, key
}

func pack(t testing.TB, key []byte, secrets MigrationSecrets, sql string) []byte {
	t.Helper()
	f := tempFile(t)
	manifest, size, err := PackMigrationArchive(f, key, secrets, fixedNow, func(w io.Writer) error { _, err := io.WriteString(w, sql); return err })
	if err != nil || size != int64(len(sql)) || manifest.CreatedAt != "2026-12-23T04:00:00.000Z" || manifest.Counts.PhotoDEKs != len(secrets.PhotoDEKs) {
		t.Fatal(manifest, size, err)
	}
	b, err := os.ReadFile(f.Name())
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func unpack(b, key []byte) (*MigrationPayload, error) {
	return UnpackMigrationArchive(bytes.NewReader(b), int64(len(b)), key)
}

// 兩個方向都要讀得回來。SQL 含有所有需要跳脫的字元，長度也跨過好幾個緩衝區。
func TestMigrationWithNode(t *testing.T) {
	t.Parallel()
	var controls strings.Builder
	for c := range rune(0x100) {
		controls.WriteRune(c)
	}
	sql := strings.Repeat(awkward+controls.String()+"\u2028🙂\ufeff/", 500)
	raw, key := migrationKey(t)
	dir := t.TempDir()
	run := func(action, archive, content string) {
		t.Helper()
		cmd := exec.CommandContext(t.Context(), "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/migration-roundtrip.mjs", action, archive, content)
		cmd.Dir = "../../.."
		cmd.Env = append(os.Environ(), "MIGRATION_KEY="+raw)
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("Node 無法執行 %s：%v\n%s", action, err, out)
		}
	}
	type content struct {
		SQL      string            `json:"sql"`
		Secrets  MigrationSecrets  `json:"secrets"`
		Manifest MigrationManifest `json:"manifest,omitzero"`
	}
	fromGo, nodeRead := filepath.Join(dir, "go.apm"), filepath.Join(dir, "read.json")
	if err := os.WriteFile(fromGo, pack(t, key, migrationSecrets, sql), 0o600); err != nil {
		t.Fatal(err)
	}
	run("unpack", fromGo, nodeRead)
	b, err := os.ReadFile(nodeRead)
	if err != nil {
		t.Fatal(err)
	}
	var got content
	if err := json.Unmarshal(b, &got); err != nil || got.SQL != sql || !reflect.DeepEqual(got.Secrets, migrationSecrets) || got.Manifest.FormatVersion != 1 {
		t.Fatal("Node 讀到的內容不同：", err)
	}

	fromNode, input := filepath.Join(dir, "node.apm"), filepath.Join(dir, "input.json")
	b, err = json.Marshal(content{SQL: sql, Secrets: migrationSecrets})
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(input, b, 0o600); err != nil {
		t.Fatal(err)
	}
	run("pack", fromNode, input)
	if b, err = os.ReadFile(fromNode); err != nil {
		t.Fatal(err)
	}
	payload, err := unpack(b, key)
	if err != nil {
		t.Fatal(err)
	}
	for range 2 { // 檢查和執行各讀一次
		if readAll(t, payload.SQL) != sql {
			t.Error("Go 讀到的 SQL 不同")
		}
	}
	if payload.SQLBytes != int64(len(sql)) || !reflect.DeepEqual(payload.Secrets, migrationSecrets) {
		t.Error("Go 讀到的內容不同")
	}
	r, err := payload.SQL()
	if err != nil {
		t.Fatal(err)
	}
	if err := r.Close(); err != nil { // 沒讀完就關閉也不能卡住
		t.Fatal(err)
	}
}

func TestMigrationRejects(t *testing.T) {
	t.Parallel()
	_, key := migrationKey(t)
	_, other := migrationKey(t)
	good := pack(t, key, migrationSecrets, "sentinel-sql-text")
	if bytes.Contains(good, []byte("sentinel")) || bytes.Contains(good, []byte("whsec")) {
		t.Error("搬遷包沒有加密")
	}
	// custom 直接加密一份指定的 JSON。
	custom := func(plain string) []byte {
		t.Helper()
		var zipped bytes.Buffer
		zw := gzip.NewWriter(&zipped)
		_, err := io.WriteString(zw, plain)
		if err = errors.Join(err, zw.Close()); err != nil {
			t.Fatal(err)
		}
		block, err := aes.NewCipher(key)
		if err != nil {
			t.Fatal(err)
		}
		gcm, err := cipher.NewGCM(block)
		if err != nil {
			t.Fatal(err)
		}
		nonce := make([]byte, 12)
		sealed := gcm.Seal(nil, nonce, zipped.Bytes(), []byte(migrationMagic))
		n := zipped.Len()
		return bytes.Join([][]byte{[]byte(migrationMagic), nonce, sealed[n:], sealed[:n]}, nil)
	}
	empty := `"secrets":{"photoDeks":[],"webhookSecrets":[]}`
	const sum = "0a5b0b3bd1d1d2b4a2c0a1d8c8d0a9d3f1f3c2b1a0e9d8c7b6a5f4e3d2c1b0a9"
	manifest := func(version, count string) string {
		return `"manifest":{"formatVersion":` + version + `,"createdAt":"","counts":{"photoDeks":` + count + `,"webhookSecrets":0},"includesPhotoFiles":false,"checksum":"` + sum + `"}`
	}
	tampered, magic := bytes.Clone(good), bytes.Clone(good)
	tampered[len(tampered)-1] ^= 0xff
	magic[0] = 0
	for name, c := range map[string]struct {
		file, key []byte
		want      string
	}{
		"金鑰錯誤":        {good, other, "解密失敗"},
		"金鑰太短":        {good, key[:16], "長度錯誤"},
		"被竄改":         {tampered, key, "解密失敗"},
		"截斷":          {good[:len(good)-3], key, "解密失敗"},
		"檔頭錯誤":        {magic, key, "有效的"},
		"太短":          {good[:32], key, "有效的"},
		"版本不符":        {custom(`{"sql":"",` + empty + `,` + manifest("99", "0") + `}`), key, "版本：99"},
		"檢查碼不符":       {custom(`{"sql":"x",` + empty + `,` + manifest("1", "0") + `}`), key, "checksum"},
		"沒有 sql":      {custom(`{"nested":{"sql":"x"},` + empty + `,` + manifest("1", "0") + `}`), key, "格式錯誤"},
		"sql 不是文字":    {custom(`{"sql":null,` + empty + `,` + manifest("1", "0") + `}`), key, "格式錯誤"},
		"兩個 sql":      {custom(`{"sql":"x","sql":"y",` + empty + `,` + manifest("1", "0") + `}`), key, "格式錯誤"},
		"沒有 manifest": {custom(`{"sql":"x",` + empty + `}`), key, "格式錯誤"},
		"JSON 不完整":    {custom(`{"sql":"x`), key, "格式錯誤"},
	} {
		if payload, err := unpack(c.file, c.key); err == nil || payload != nil || !strings.Contains(err.Error(), c.want) {
			t.Errorf("%s：得到 %v，應含有「%s」", name, err, c.want)
		}
	}
	for raw, want := range map[string]string{"": "缺少", " \n": "缺少", "c2hvcnQ=": "32 bytes", "不是 base64": "32 bytes"} {
		if _, err := ParseMigrationKey(raw); err == nil || !strings.Contains(err.Error(), want) {
			t.Errorf("%q：%v", raw, err)
		}
	}
}

// 搬遷包的 SQL 可以直接還原。
func TestMigrationRestores(t *testing.T) {
	t.Parallel()
	source, target := testdb.New(t), testdb.New(t)
	fill(t, source, goBigint)
	_, key := migrationKey(t)
	f := tempFile(t)
	from := newService(t, source, nil)
	if _, _, err := PackMigrationArchive(f, key, migrationSecrets, fixedNow, func(w io.Writer) error {
		_, err := from.CreateSQL(t.Context(), w, SQLOptions{})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	info, err := f.Stat()
	if err != nil {
		t.Fatal(err)
	}
	payload, err := UnpackMigrationArchive(f, info.Size(), key)
	if err != nil {
		t.Fatal(err)
	}
	if err := newService(t, target, nil).RestoreSQL(t.Context(), payload.SQL, RestoreOptions{}); err != nil {
		t.Fatal(err)
	}
	diff(t, "搬遷", contents(t, target), contents(t, source))
}
