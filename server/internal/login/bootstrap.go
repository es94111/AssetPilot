package login

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"math"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const minSetupToken = 32

// SetupToken 是首次設定憑證。明文不對外公開欄位，只能經由 Print 顯示一次。
type SetupToken struct {
	token     string // 由 SETUP_BOOTSTRAP_TOKEN 指定時是空字串
	ExpiresAt int64  // 毫秒
}

// Print 對應 instrumentation.ts 的啟動訊息。w 要用 os.Stderr：
// 經過 d.Log 會被遮蔽，部署的人就看不到憑證；也不能放進會送到 Sentry 的錯誤。
func (t *SetupToken) Print(w io.Writer) error {
	lines := []string{"[setup] 尚未初始化：請開啟 /setup 並輸入環境變數 SETUP_BOOTSTRAP_TOKEN 設定的憑證"}
	if t.token != "" {
		lines = []string{"[setup] 尚未初始化：請開啟 /setup 並輸入下列一次性初始化憑證（僅顯示一次，請妥善保存）", "[setup] token: " + t.token}
	}
	lines = append(lines, "[setup] 到期時間: "+usertime.ISO(time.UnixMilli(t.ExpiresAt)))
	_, err := fmt.Fprintln(w, strings.Join(lines, "\n"))
	return err
}

// String 讓 %v 與紀錄不會印出明文。
func (t *SetupToken) String() string { return "首次設定憑證（內容不顯示）" }

// EnsureSetupBootstrapToken 對應 ensureSetupBootstrapToken，啟動檢查通過後呼叫一次。
// 已經初始化時回傳 nil。每次呼叫都會換新憑證，先前印出的立即失效。
//
// 過渡期由 Node 啟動時建立並印出，Go 這時不能呼叫，否則 Node 印出的憑證會失效。
func (s *Service) EnsureSetupBootstrapToken(ctx context.Context) (*SetupToken, error) {
	required, err := s.d.Auth.SetupRequired(ctx, s.d.Store.Pool)
	if err != nil || !required {
		return nil, err
	}
	given := jsin.Trim(s.d.Env.Get("SETUP_BOOTSTRAP_TOKEN"))
	if given != "" && textx.Len(given) < minSetupToken {
		return nil, fmt.Errorf("SETUP_BOOTSTRAP_TOKEN 長度至少需 %d 字元", minSetupToken)
	}
	out := &SetupToken{ExpiresAt: s.d.NowMS() + s.setupTTL()}
	value := given
	if given == "" {
		out.token = generateSetupToken()
		value = out.token
	}
	n, err := dbq.New(s.d.Store.Pool).LoginSaveSetupToken(ctx, dbq.LoginSaveSetupTokenParams{
		TokenHash: hashSetupToken(value), Now: s.d.NowMS(), ExpiresAt: out.ExpiresAt,
	})
	if err != nil || n == 0 { // 0 筆代表另一個程式剛完成初始化
		return nil, err
	}
	return out, nil
}

// setupTTL 對應 ttlMs，單位是毫秒。
func (s *Service) setupTTL() int64 {
	minutes := jsin.Number(s.d.Env.Get("SETUP_BOOTSTRAP_TTL_MINUTES"))
	if !(minutes > 0) || math.IsInf(minutes, 0) {
		minutes = 24 * 60
	}
	return int64(min(minutes, 1e9) * 60 * 1000) // 上限約 1,900 年，避免超出整數範圍
}

func generateSetupToken() string {
	var b [24]byte
	rand.Read(b[:])
	return "ap-setup-" + base64.RawURLEncoding.EncodeToString(b[:])
}

func hashSetupToken(token string) string { return sha256Hex("assetpilot:setup-bootstrap:v2:" + token) }

// verifySetupToken 對應同名函式。通過時回傳資料庫裡的雜湊，給挑戰碼綁定；不通過是空字串，不說明原因。
func (s *Service) verifySetupToken(ctx context.Context, token any) (string, error) {
	value := jsin.Trim(jsin.String(token))
	if value == "" || textx.Len(value) > 256 {
		return "", nil
	}
	state, err := dbq.New(s.d.Store.Pool).LoginSetupState(ctx)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	} else if err != nil {
		return "", err
	}
	if !usableSetup(state, s.d.NowMS()) || !sameHash(state.TokenHash, hashSetupToken(value)) {
		return "", nil
	}
	return state.TokenHash, nil
}

func usableSetup(state dbq.LoginSetupStateRow, now int64) bool {
	return state.CompletedAt <= 0 && state.ConsumedAt <= 0 && state.ExpiresAt > now
}

// setupIdentity 是第一位管理員的信箱與名稱。
type setupIdentity struct{ email, displayName string }

// checkSetupIdentity 對應 validateSetupIdentity，problem 是要顯示的錯誤。
func checkSetupIdentity(email, displayName any) (id setupIdentity, problem string) {
	id = setupIdentity{auth.NormalizeEmail(jsin.String(email)), textx.Slice(jsin.Trim(jsin.String(displayName)), 60)}
	switch {
	case !auth.IsValidEmail(id.email):
		return setupIdentity{}, "請輸入有效的電子郵件"
	case id.displayName == "":
		return setupIdentity{}, "請輸入顯示名稱"
	}
	return id, ""
}
