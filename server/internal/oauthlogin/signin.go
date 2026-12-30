package oauthlogin

import (
	"context"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/userdefaults"
)

// refusal 是在交易裡決定拒絕登入。reason 不是空字串時，交易結束後要留下失敗紀錄。
// 它不是 error，交易仍會提交：註冊檢查可能順便永久關閉首次設定的入口，不能被還原。
type refusal struct {
	email, reason string
	err           error
}

// conflict 表示這個信箱的帳號不能用這次的身分登入。code 同時寫進失敗紀錄。
func conflict(email, code, message string) *refusal {
	return &refusal{email, code, coded(http.StatusConflict, code, message)}
}

// coded 是帶有代碼的錯誤回應。
func coded(status int, code, message string) error {
	return httpapi.RejectBody(status, struct {
		Error string `json:"error"`
		Code  string `json:"code"`
	}{message, code})
}

// fail 留下登入失敗紀錄，再回傳 reply。
func (s *Service) fail(r *http.Request, method, email, reason string, reply error) error {
	if err := s.d.Auth.RecordLoginAttempt(r.Context(), r, auth.LoginAttempt{Email: email, Method: method, FailureReason: reason}); err != nil {
		return err
	}
	return reply
}

// signIn 是身分驗證通過之後的共同流程。find 在交易裡找出或建立使用者。
//
// 使用者、預設資料與工作階段在同一個交易寫入，不會留下沒有分類的帳號。
// 登入紀錄要等交易提交後才寫，見 auth.RecordLogin。
func (s *Service) signIn(r *http.Request, method string, find func(context.Context, pgx.Tx) (dbq.User, *refusal, error)) (*httpapi.Response, error) {
	ctx := r.Context()
	signer, err := s.d.Auth.Signer(ctx) // 可能要查金鑰，放在交易外
	if err != nil {
		return nil, err
	}
	var (
		user    dbq.User
		refused *refusal
		session auth.Session
	)
	// 信箱撞到唯一索引，代表別的程式（例如管理員新增使用者）剛建立同一個人。
	// 整段重做就會找到那個帳號，不能讓使用者看到錯誤。
	for attempt := 1; ; attempt++ {
		err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
			var err error
			user, refused, err = find(ctx, tx)
			if err != nil || refused != nil || !auth.IsActive(user.IsActive) {
				return err
			}
			session, err = signer.CreateSession(ctx, tx, r, user.ID, value(user.TokenVersion))
			return err
		})
		if !store.IsUnique(err) || attempt == 3 {
			break
		}
	}
	switch {
	case err != nil:
		return nil, err
	case refused != nil && refused.reason == "":
		return nil, refused.err
	case refused != nil:
		return nil, s.fail(r, method, refused.email, refused.reason, refused.err)
	case !auth.IsActive(user.IsActive):
		return nil, s.fail(r, method, user.Email, "account_disabled", httpapi.Reject(http.StatusForbidden, "帳號已停用，請聯繫管理員"))
	}

	person := auth.LoginUser{ID: user.ID, Email: user.Email, IsAdmin: value(user.IsAdmin) != 0}
	record, err := s.d.Auth.RecordLogin(ctx, r, person, method)
	if err != nil {
		return nil, err
	}
	if err := s.d.Auth.RecordLoginAttempt(ctx, r, auth.LoginAttempt{User: &person, Method: method, Success: true}); err != nil {
		return nil, err
	}
	// 補不回預設分類不影響登入。
	if err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		_, err := userdefaults.Backfill(ctx, tx, user.ID)
		return err
	}); err != nil {
		s.d.Log.Warn("登入時無法補回預設分類", "err", err)
	}
	resp, err := httpapi.JSON(http.StatusOK, struct {
		User         auth.PublicUser   `json:"user"`
		CurrentLogin *auth.LoginRecord `json:"currentLogin"`
	}{auth.FormatUser(user), record})
	if err != nil {
		return nil, err
	}
	s.d.Auth.SetCookie(resp, session.Token)
	return resp, nil
}

// lockRegistration 讓第三方註冊逐一進行。系統沒有使用者時，第一個註冊的人會成為管理員，
// 同時註冊的兩個人不能都看到「還沒有人」。拿到鎖之後要重新確認帳號不存在。
func lockRegistration(ctx context.Context, tx pgx.Tx) error {
	return store.LockOwner(ctx, tx, "registration", "oauth")
}

type newUser struct{ email, name, googleID, avatar string }

// create 建立帳號與預設資料，不允許註冊時回傳 refusal。先呼叫 lockRegistration。
func (s *Service) create(ctx context.Context, tx pgx.Tx, u newUser) (dbq.User, *refusal, error) {
	denied, err := s.d.Auth.RegistrationDenied(ctx, tx, u.email)
	if err != nil {
		return dbq.User{}, nil, err
	}
	if denied != "" {
		return dbq.User{}, &refusal{err: httpapi.Reject(http.StatusForbidden, denied)}, nil
	}
	count, err := auth.UserCount(ctx, tx)
	if err != nil {
		return dbq.User{}, nil, err
	}
	var admin int64
	role := "" // 一般使用者不能留下 super，否則日後設成管理員會直接是超級管理員
	if count == 0 {
		admin, role = 1, "super"
	}
	if u.name == "" {
		u.name = localPart(u.email)
	}
	now := s.d.Now()
	user, err := dbq.New(tx).OauthloginInsertUser(ctx, dbq.OauthloginInsertUserParams{
		ID: ids.New(), Email: u.email, PasswordHash: "disabled:" + ids.New(), DisplayName: u.name,
		CreatedAt: new(userdefaults.Today(now)), IsAdmin: &admin, AdminRole: &role,
		GoogleID: u.googleID, AvatarUrl: u.avatar, EmailVerifiedAt: now.UnixMilli(), // 沒有驗證的信箱走不到這裡
	})
	if err != nil {
		return dbq.User{}, nil, err
	}
	return user, nil, userdefaults.Create(ctx, tx, user.ID, now)
}

// defaultName 表示使用者還沒有自己取名，可以改用供應商提供的姓名。
func defaultName(u dbq.User) bool { return u.DisplayName == "" || u.DisplayName == localPart(u.Email) }

// value 讀取可能是 NULL 的欄位，NULL 當成零值。
func value[T any](v *T) (out T) {
	if v != nil {
		out = *v
	}
	return out
}
