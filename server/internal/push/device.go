package push

import (
	"cmp"
	"context"
	"errors"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 手機 App 的登記。一次登入就是一支手機，App 每次打開都會重新登記，所以可以用更新時間判斷還有沒有在用。

const (
	maxDevices   = 20
	deviceMaxAge = 90 * 24 * time.Hour // 這麼久沒打開 App 就不再送
)

func (s *Service) staleBefore() int64 { return s.d.Now().Add(-deviceMaxAge).UnixMilli() }

// installation 是 Firebase 安裝識別碼（FID）。官方要求當成不透明的文字，只檢查能不能安全放進請求。
var installation = regexp.MustCompile(`^[A-Za-z0-9_:-]{10,512}$`)

// register 登記這次登入的手機。同一支手機換人登入時，原本的人就不會再收到。
func (s *Service) register(ctx context.Context, id auth.Identity, platform, token string) error {
	return s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		// 諮詢鎖要在鎖住使用者之前取得，見 auth.HoldUser。同一次登入的登記一個一個來。
		if err := store.LockOwner(ctx, tx, "push-devices", id.ActorID); err != nil {
			return err
		}
		if err := auth.HoldLogin(ctx, tx, id); err != nil {
			return err
		}
		q := dbq.New(tx)
		if err := q.PushDeviceSave(ctx, dbq.PushDeviceSaveParams{
			ID: ids.New(), UserID: id.ActorID, SessionID: id.SessionID, Platform: platform, Token: token, Now: s.d.NowMS(),
		}); err != nil {
			return err
		}
		return q.PushDeviceTrim(ctx, dbq.PushDeviceTrimParams{
			UserID: id.ActorID, SessionID: id.SessionID, Platform: platform, Token: token, Most: maxDevices,
		})
	})
}

// phone 是 App 打開通知設定時要知道的事。
type phone struct {
	Android    bool      `json:"android"`    // 這個網站能不能通知 Android App
	IOS        bool      `json:"ios"`        // 這個網站能不能通知 iPhone App
	Firebase   *firebase `json:"firebase"`   // Android App 初始化要用的設定，沒有開放時是 null
	Registered bool      `json:"registered"` // 這次登入的手機有沒有登記
}

func (h handlers) device(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	out := phone{Android: h.s.fcm != nil, IOS: h.s.apns != nil}
	if h.s.fcm != nil {
		out.Firebase = &h.s.fcm.client
	}
	_, err := h.s.deviceOf(r.Context(), id)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	out.Registered = err == nil
	return noStore(out)
}

func (s *Service) deviceOf(ctx context.Context, id auth.Identity) (dbq.PushDevice, error) {
	return dbq.New(s.d.Store.Pool).PushDeviceOfSession(ctx, dbq.PushDeviceOfSessionParams{UserID: id.ActorID, SessionID: id.SessionID})
}

func (h handlers) registerDevice(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, 8<<10)
	platform, _ := body["platform"].(string)
	token, _ := body["token"].(string)
	token = textx.Trim(token)
	bad := func(message, field string) error {
		return httpapi.RejectBody(http.StatusBadRequest, coded{message, "ValidationError", field})
	}
	valid := installation
	switch platform {
	case android:
	case ios:
		token, valid = strings.ToLower(token), deviceToken
	default:
		return nil, bad("platform 必須是 android 或 ios", "platform")
	}
	if !valid.MatchString(token) {
		return nil, bad("裝置權杖格式不正確", "token")
	}
	if h.s.phones()[platform] == nil {
		return nil, httpapi.RejectBody(http.StatusConflict, coded{Error: "這個網站沒有開放手機通知", Code: "PushUnavailable"})
	}
	if err := h.s.register(r.Context(), id, platform, token); err != nil {
		return nil, err
	}
	return done()
}

func done() (*httpapi.Response, error) {
	return httpapi.JSON(http.StatusOK, struct {
		OK bool `json:"ok"`
	}{true})
}

func (h handlers) removeDevice(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return removed(dbq.New(h.d.Store.Pool).PushDeviceRemove(r.Context(), dbq.PushDeviceRemoveParams{UserID: id.ActorID, SessionID: id.SessionID}))
}

// testDevice 只送到按下按鈕的這支手機，不檢查種類開關，也不留發送紀錄。
func (h handlers) testDevice(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	d, err := h.s.deviceOf(r.Context(), id)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	to := h.s.phones()[d.Platform]
	if err != nil || to == nil {
		return nil, httpapi.RejectBody(http.StatusConflict, coded{Error: "這支手機還沒有打開通知", Code: "NoSubscription"})
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), nativeTimeout)
	defer cancel()
	var out result
	sandbox, sent := to.send(ctx, d, testAlert()) // 使用者可以再按一次
	saving := context.WithoutCancel(r.Context())
	if err := errors.Join(h.s.recordNative(saving, &out, d, sandbox, sent), h.s.countRefused(saving, out.refused)); err != nil {
		return nil, err
	}
	if sent != nil {
		return nil, httpapi.RejectBody(http.StatusBadGateway, coded{Error: cmp.Or(out.reason(), sent.Error()), Code: "PushFailed"})
	}
	return done()
}
