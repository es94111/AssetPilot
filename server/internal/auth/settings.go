package auth

import (
	"cmp"
	"context"
	"errors"
	"regexp"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"
	"golang.org/x/text/cases"
	"golang.org/x/text/language"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// SystemSettings 對應 getSystemSettings 的結果。
type SystemSettings struct {
	PublicRegistration        bool
	AllowedRegistrationEmails []string
	AdminIPAllowlist          []string // 環境變數加上資料庫設定
	RouteAuditMode            string   // security、extended 或 minimal
	TransactionPhotoStorage   string   // local、s3，空字串代表沒有設定（Node 是 null）
	TransactionPhotoMaxBytes  int64    // 0 代表沒有設定（Node 是 null）

	StockAutoUpdateEnabled     bool
	StockAutoUpdateIntervalMin int64
	StockAutoUpdateLastRun     int64
	StockAutoUpdateLastSummary string
}

// SystemSettings 對應 getSystemSettings，還沒有設定列時使用預設值。
func (s *Service) SystemSettings(ctx context.Context, db dbq.DBTX) (SystemSettings, error) {
	row, err := dbq.New(db).SystemSettings(ctx)
	if errors.Is(err, pgx.ErrNoRows) {
		on := int64(1)
		row = dbq.SystemSetting{PublicRegistration: &on}
	} else if err != nil {
		return SystemSettings{}, err
	}
	out := SystemSettings{
		PublicRegistration:         truthy(row.PublicRegistration),
		AllowedRegistrationEmails:  ParseRegistrationEmails(text(row.AllowedRegistrationEmails)),
		AdminIPAllowlist:           unique(slices.Concat(s.adminIPs, ParseIPAllowlist(text(row.AdminIpAllowlist)))),
		RouteAuditMode:             "security",
		TransactionPhotoMaxBytes:   max(0, number(row.TransactionPhotoMaxBytes)),
		StockAutoUpdateEnabled:     row.StockAutoUpdateEnabled == nil || *row.StockAutoUpdateEnabled != 0,
		StockAutoUpdateIntervalMin: 10,
		StockAutoUpdateLastRun:     number(row.StockAutoUpdateLastRun),
		StockAutoUpdateLastSummary: text(row.StockAutoUpdateLastSummary),
	}
	if mode := text(row.RouteAuditMode); mode == "extended" || mode == "minimal" {
		out.RouteAuditMode = mode
	}
	if storage := jsin.Trim(text(row.TransactionPhotoStorage)); storage == "local" || storage == "s3" {
		out.TransactionPhotoStorage = storage
	}
	if n := number(row.StockAutoUpdateIntervalMin); n >= 1 {
		out.StockAutoUpdateIntervalMin = min(1440, n)
	}
	return out, nil
}

// NormalizeIP 對應 normalizeIp。
func NormalizeIP(ip string) string {
	return strings.TrimPrefix(strings.ToLower(jsin.Trim(ip)), "::ffff:")
}

// NormalizeEmail 對應 normalizeEmail。
//
// 不用 strings.ToLower：它把土耳其文的 İ 變成 i，JavaScript 則保留多出來的點。
// 兩個不同的信箱變成同一個，會讓人登入別人的帳號。
func NormalizeEmail(email string) string {
	return cases.Lower(language.Und).String(jsin.Trim(email))
}

// IsValidEmail 對應 isValidEmail。
func IsValidEmail(email string) bool {
	v := NormalizeEmail(email)
	if v == "" || textx.Len(v) > 254 || strings.Contains(v, "..") || strings.Count(v, "@") != 1 {
		return false
	}
	local, domain, _ := strings.Cut(v, "@")
	return local != "" && strings.Contains(domain, ".")
}

// ParseIPAllowlist 對應 parseIpAllowlist，接受換行、逗號、分號和空白分隔。
func ParseIPAllowlist(list string) []string {
	return parseList(list, NormalizeIP, func(string) bool { return true })
}

var wildcardEmail = regexp.MustCompile(`^\*@[a-z0-9.-]+\.[a-z]{2,}$`)

// ParseRegistrationEmails 對應 parseAllowedRegistrationEmails。格式錯誤的項目會略過，*@網域 代表整個網域。
func ParseRegistrationEmails(list string) []string {
	return parseList(list, NormalizeEmail, func(v string) bool { return IsValidEmail(v) || wildcardEmail.MatchString(v) })
}

func parseList(list string, normalize func(string) string, keep func(string) bool) []string {
	out := []string{}
	for _, v := range strings.FieldsFunc(list, func(r rune) bool { return r == ',' || r == ';' || jsin.IsSpace(r) }) {
		if v = normalize(v); v != "" && keep(v) {
			out = append(out, v)
		}
	}
	return unique(out)
}

// unique 對應 Array.from(new Set(list))，保留第一次出現的順序。
func unique(list []string) []string {
	seen := make(map[string]bool, len(list))
	return slices.DeleteFunc(list, func(v string) bool {
		dup := seen[v]
		seen[v] = true
		return dup
	})
}

// MatchAllowlist 對應 matchAllowlist，list 是 ParseRegistrationEmails 的結果。
func MatchAllowlist(email string, list []string) bool {
	email = NormalizeEmail(email)
	return email != "" && slices.ContainsFunc(list, func(item string) bool {
		if domain, ok := strings.CutPrefix(item, "*"); ok && strings.HasPrefix(domain, "@") {
			return strings.HasSuffix(email, domain)
		}
		return item != "" && item == email
	})
}

// UserCount 對應 getUserCount。
func UserCount(ctx context.Context, db dbq.DBTX) (int64, error) {
	return dbq.New(db).AuthUserCount(ctx)
}

// SetupRequired 對應 lib/setupBootstrap.ts 的 isSetupRequired：還沒有人使用過，必須先完成部署初始化。
// 已經有使用者時順便永久關閉初始化入口，之後刪光使用者也不會再打開。
func (s *Service) SetupRequired(ctx context.Context, db dbq.DBTX) (bool, error) {
	q := dbq.New(db)
	completed, err := q.AuthSetupCompletedAt(ctx)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return false, err
	}
	if completed > 0 {
		return false, nil
	}
	users, err := q.AuthUserCount(ctx)
	if err != nil || users == 0 {
		return err == nil, err
	}
	return false, q.AuthCloseSetup(ctx, s.nowMS())
}

const (
	invitedByAdmin  = "admin"  // 只算超級管理員寄出的邀請
	invitedByMember = "member" // 任何成員寄出的都算，被邀的人可以再邀別人，名單等於失效
	invitedByNobody = "none"
)

// InvitedRegistration 是 INVITED_REGISTRATION：收到帳本邀請、但照名單或公開註冊的設定不能註冊的人，誰寄的邀請可以讓他
// 建立帳號。沒有設定時是 admin，因為超級管理員本來就能決定誰可以註冊。寫錯時當成 none，不會不小心開放。
func (s *Service) InvitedRegistration() string {
	switch from := cmp.Or(s.Env.Get("INVITED_REGISTRATION"), invitedByAdmin); from {
	case invitedByAdmin, invitedByMember:
		return from
	default:
		return invitedByNobody
	}
}

// invited 表示這個信箱有還能用的帳本邀請，而且設定允許它代替註冊名單。
func (s *Service) invited(ctx context.Context, db dbq.DBTX, email string) (bool, error) {
	from := s.InvitedRegistration()
	if from == invitedByNobody {
		return false, nil
	}
	return dbq.New(db).AuthInvited(ctx, dbq.AuthInvitedParams{NowMs: s.nowMS(), Mailbox: Mailbox(email), AdminOnly: from == invitedByAdmin})
}

// RegistrationDenied 對應 canOAuthRegister。可以註冊時回傳空字串，否則是要顯示的原因。
//
// 使用者數是 0 不代表可以註冊。沒有先完成初始化就放行，搶先註冊的人會成為管理員。
func (s *Service) RegistrationDenied(ctx context.Context, db dbq.DBTX, email string) (string, error) {
	email = NormalizeEmail(email)
	if email == "" {
		return "電子郵件格式不正確", nil
	}
	required, err := s.SetupRequired(ctx, db)
	if err != nil {
		return "", err
	}
	if required {
		return "系統初始化尚未完成，請先由管理員完成部署初始化後再註冊", nil
	}
	users, err := UserCount(ctx, db)
	if err != nil || users == 0 {
		return "", err
	}
	settings, err := s.SystemSettings(ctx, db)
	denied := ""
	switch {
	case err != nil:
		return "", err
	case len(settings.AllowedRegistrationEmails) > 0:
		if !MatchAllowlist(email, settings.AllowedRegistrationEmails) {
			denied = "此 Email 未被管理員允許註冊"
		}
	case !settings.PublicRegistration:
		denied = "目前已關閉第三方服務註冊，請聯絡管理員開放第三方登入"
	}
	if denied == "" {
		return "", nil
	}
	if ok, err := s.invited(ctx, db, email); ok || err != nil {
		return "", err
	}
	return denied, nil
}
