package auth

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// Session 是剛建立的登入。
type Session struct {
	ID    string
	Token string
}

// CreateSession 對應 createLoginSession，寫入 db 指定的交易或連線池。
// 帶有裝置識別碼的 App 使用較長的效期。
func (g *Signer) CreateSession(ctx context.Context, db dbq.DBTX, r *http.Request, userID string, tokenVersion int64) (Session, error) {
	device := httpapi.AppDeviceID(r.Header)
	id := ids.New()
	token, err := g.sign(userID, tokenVersion, id, device != "")
	if err != nil {
		return Session{}, err
	}
	now, expires := g.s.nowMS(), tokenExpiresAt(token)
	ua := httpapi.UserAgent(r.Header)
	err = dbq.New(db).AuthInsertSession(ctx, dbq.AuthInsertSessionParams{
		ID: id, UserID: userID, TokenHash: HashToken(token),
		DeviceName: DescribeDevice(ua), IpAddress: g.s.ClientIP(r), UserAgent: &ua, DeviceID: &device,
		LoginAt: now, LastSeenAt: &now, ExpiresAt: &expires,
	})
	if err != nil {
		return Session{}, err
	}
	return Session{ID: id, Token: token}, nil
}

// CreateSession 取得金鑰並直接寫入，給不需要交易的呼叫端使用。
func (s *Service) CreateSession(ctx context.Context, r *http.Request, userID string, tokenVersion int64) (Session, error) {
	signer, err := s.Signer(ctx)
	if err != nil {
		return Session{}, err
	}
	return signer.CreateSession(ctx, s.Store.Pool, r, userID, tokenVersion)
}

const lastSeenThrottleMS = 5 * 60 * 1000

// SessionFresh 對應 isLoginSessionFresh：沒有到期，也沒有閒置太久。剛好閒置到期限仍可使用。
func (s *Service) SessionFresh(expiresAt, lastSeenAt *int64) bool {
	days := jsin.Number(s.Env.Get("SESSION_IDLE_TIMEOUT_DAYS"))
	if !jsin.Truthy(days) {
		days = 14
	}
	now, seen := s.nowMS(), number(lastSeenAt)
	if exp := number(expiresAt); exp != 0 && exp <= now {
		return false
	}
	return seen == 0 || float64(now-seen) <= days*24*60*60*1000
}

// verifySession 對應 verifyLoginSession。
func (s *Service) verifySession(ctx context.Context, userID, sessionID, token string) (bool, error) {
	if sessionID == "" {
		return false, nil
	}
	q := dbq.New(s.Store.Pool)
	row, err := q.AuthSession(ctx, dbq.AuthSessionParams{ID: sessionID, UserID: userID})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if !s.SessionFresh(row.ExpiresAt, row.LastSeenAt) || row.TokenHash != HashToken(token) {
		return false, nil
	}
	now := s.nowMS()
	if seen := number(row.LastSeenAt); seen == 0 || now-seen > lastSeenThrottleMS {
		err = q.AuthTouchSession(ctx, dbq.AuthTouchSessionParams{Now: now, ID: sessionID, StaleBefore: now - lastSeenThrottleMS})
	}
	return err == nil, err
}

// SessionActive 回答這個登入有沒有被撤銷或過期，給先發出、之後才兌換的票券檢查。
func (s *Service) SessionActive(ctx context.Context, userID, sessionID string) (bool, error) {
	row, err := dbq.New(s.Store.Pool).AuthSession(ctx, dbq.AuthSessionParams{ID: sessionID, UserID: userID})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return err == nil && s.SessionFresh(row.ExpiresAt, row.LastSeenAt), err
}

// SessionInfo 是登入裝置清單的一列。
type SessionInfo struct {
	ID         string `json:"id"`
	DeviceName string `json:"deviceName"`
	LoginAt    int64  `json:"loginAt"`
	IPAddress  string `json:"ipAddress"`
	DeviceID   string `json:"deviceId"`
	IsCurrent  bool   `json:"isCurrent"`
}

// ListSessions 對應 listLoginSessions。
func (s *Service) ListSessions(ctx context.Context, userID, currentID string) ([]SessionInfo, error) {
	rows, err := dbq.New(s.Store.Pool).AuthListSessions(ctx, dbq.AuthListSessionsParams{UserID: userID, Now: s.nowMS()})
	if err != nil {
		return nil, err
	}
	out := make([]SessionInfo, 0, len(rows))
	for _, row := range rows {
		out = append(out, SessionInfo{
			ID: row.ID, DeviceName: textOr(&row.DeviceName, unknownDevice), LoginAt: row.LoginAt,
			IPAddress: textOr(&row.IpAddress, "unknown"), DeviceID: text(row.DeviceID), IsCurrent: row.ID == currentID,
		})
	}
	return out, nil
}

// RevokeSession 對應 revokeLoginSession。找不到、不是自己的或已撤銷時回傳 false。
// 檢查和寫入是同一句 SQL，同時送出的請求只有一個得到 true。
func (s *Service) RevokeSession(ctx context.Context, db dbq.DBTX, userID, sessionID string) (bool, error) {
	n, err := dbq.New(db).AuthRevokeSession(ctx, dbq.AuthRevokeSessionParams{Now: s.nowMS(), ID: sessionID, UserID: userID})
	return n > 0, err
}

// RevokeAllSessions 對應 revokeAllLoginSessions。
func (s *Service) RevokeAllSessions(ctx context.Context, db dbq.DBTX, userID string) error {
	return dbq.New(db).AuthRevokeAllSessions(ctx, dbq.AuthRevokeAllSessionsParams{Now: s.nowMS(), UserID: userID})
}
