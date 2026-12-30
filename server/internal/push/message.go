package push

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json/v2"
	"errors"
)

// recordSize 是 RFC 8188 的分段大小。推播服務的上限也是 4096，內容一定放得進一段。
const recordSize = 4096

// notification 是送到裝置的內容，欄位和 public/sw.js 讀取的相同。
//
// 不放金額、帳戶、分類或股票代號：通知會顯示在鎖定畫面，裝置也可能剛換人登入。
type notification struct {
	Title string `json:"title"`
	Body  string `json:"body"`
	Tag   string `json:"tag"`
	URL   string `json:"url"`
}

func (n notification) encode() ([]byte, error) { return json.Marshal(n) }

// notification 對應 buildPushPayload。每種事件的文字完全相同，識別碼只留下雜湊。
func (e Event) notification() notification {
	sum := sha256.Sum256([]byte(e.Key))
	url := "/dashboard"
	if e.Category == ledgerNews {
		url = "/settings/ledgers"
	}
	return notification{
		Title: "AssetPilot 通知", Body: "有一則通知，開啟 AssetPilot 查看詳情。",
		Tag: "assetpilot:" + hex.EncodeToString(sum[:16]), URL: url,
	}
}

// keyError 是訂閱金鑰的問題。文字與 web-push 套件相同，會存進發送紀錄並顯示在測試通知的結果。
type keyError string

func (e keyError) Error() string { return string(e) }

const (
	errPublicKey keyError = "The subscription p256dh value should be 65 bytes long."
	errAuthKey   keyError = "The subscription auth key should be at least 16 bytes long"
	errCurve     keyError = "Public key is not valid for specified curve"
)

// encrypt 依 RFC 8291 加密，只有訂閱的瀏覽器解得開。
func encrypt(p256dh, auth string, payload []byte) ([]byte, error) {
	public, secret := decodeKey(p256dh), decodeKey(auth)
	if len(public) != 65 {
		return nil, errPublicKey
	}
	if len(secret) < 16 {
		return nil, errAuthKey
	}
	receiver, err := ecdh.P256().NewPublicKey(public)
	if err != nil {
		return nil, errCurve
	}
	if len(payload)+1+16 > recordSize {
		return nil, errors.New("推播內容過大")
	}
	sender, err := ecdh.P256().GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	shared, err := sender.ECDH(receiver)
	if err != nil {
		return nil, err
	}
	salt := make([]byte, 16)
	rand.Read(salt)
	local := sender.PublicKey().Bytes()
	input, err := hkdf.Key(sha256.New, shared, secret, "WebPush: info\x00"+string(public)+string(local), 32)
	if err != nil {
		return nil, err
	}
	key, err := hkdf.Key(sha256.New, input, salt, "Content-Encoding: aes128gcm\x00", 16)
	if err != nil {
		return nil, err
	}
	nonce, err := hkdf.Key(sha256.New, input, salt, "Content-Encoding: nonce\x00", 12)
	if err != nil {
		return nil, err
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	out := binary.BigEndian.AppendUint32(salt, recordSize)
	out = append(append(out, byte(len(local))), local...)
	plain := append(append([]byte{}, payload...), 2) // 2 表示這是最後一段
	return gcm.Seal(out, nonce, plain, nil), nil
}
