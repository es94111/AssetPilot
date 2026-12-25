package ledger

import (
	"cmp"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	invitationTTL     = 7 * 24 * time.Hour
	invitationsWindow = time.Hour
	invitationsLimit  = 20 // 每人每小時，所有帳本合計
)

// validEmail 對應 isValidLedgerEmail：/^[^\s@]+@[^\s@]+\.[^\s@]+$/。
// 比 auth.IsValidEmail 寬鬆，例如接受連續的句點。
func validEmail(email string) bool {
	local, domain, ok := strings.Cut(email, "@")
	return ok && local != "" && len(domain) > 2 && strings.Contains(domain[1:len(domain)-1], ".") &&
		!strings.Contains(domain, "@") && !strings.ContainsFunc(email, jsin.IsSpace)
}

type invitationItem struct {
	ID        string `json:"id"`
	Email     string `json:"email"`
	Role      string `json:"role"`
	CreatedAt int64  `json:"createdAt"`
	ExpiresAt int64  `json:"expiresAt"`
}

func (a api) invitations(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	if _, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner); err != nil {
		return nil, err
	}
	rows, err := a.queries().LedgerPendingInvitations(r.Context(), dbq.LedgerPendingInvitationsParams{LedgerID: ledgerID, NowMs: a.now().UnixMilli()})
	if err != nil {
		return nil, err
	}
	out := make([]invitationItem, len(rows))
	for i, row := range rows {
		out[i] = invitationItem(row)
	}
	return httpapi.JSON(http.StatusOK, out)
}

type invitation struct {
	id, ledgerID, email string
	role                auth.Role
	tokenHash           string
}

type invitationMetadata struct {
	Email string    `json:"email"`
	Role  auth.Role `json:"role"`
}

type invited struct {
	ID    string    `json:"id"`
	Email string    `json:"email"`
	Role  auth.Role `json:"role"`
}

// invite 對應 POST members：先存邀請並提交，再寄信。寄不出去就撤銷邀請並回 503。
func (a api) invite(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	row, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner)
	if err != nil {
		return nil, err
	}
	body := jsin.Read(r.Body, maxBody)
	email := auth.NormalizeEmail(jsin.String(body["email"]))
	role, ok := invitedRole(body["role"])
	switch {
	case textx.Len(email) > 254 || !validEmail(email):
		return nil, httpapi.Reject(http.StatusBadRequest, "請輸入有效的電子郵件")
	case !ok:
		return nil, httpapi.Reject(http.StatusBadRequest, "邀請角色只能是 editor 或 viewer")
	case email == auth.NormalizeEmail(id.Email):
		return nil, httpapi.Reject(http.StatusConflict, "你已是此帳本的成員")
	}
	token := newToken()
	inv := invitation{id: ids.New(), ledgerID: ledgerID, email: email, role: role, tokenHash: hashToken(token)}
	if err := a.store.InTx(r.Context(), func(tx pgx.Tx) error { return a.addInvitation(r.Context(), tx, id, inv) }); err != nil {
		return nil, err
	}

	// 邀請已經存好。使用者中途離開也要寄完，並留下正確的結果。
	ctx := context.WithoutCancel(r.Context())
	entry := a.entry(id, ledgerID, auth.RoleOwner, "member.invited", "invitations", inv.id)
	entry.Metadata = invitationMetadata{email, role}
	if err := a.sendInvitation(ctx, id, row.Name, inv, token); err != nil {
		a.log.Warn("帳本邀請信寄送失敗", "ledgerId", ledgerID, "err", err)
		entry.Result = "failed"
		if err := a.withdraw(ctx, inv.id, entry); err != nil {
			return nil, err
		}
		return nil, httpapi.Reject(http.StatusServiceUnavailable, "無法寄送邀請信，請檢查郵件服務設定")
	}
	entry.IPAddress, entry.UserAgent = forwardedFor(r), httpapi.Header(r.Header, "User-Agent")
	ctx, cancel := context.WithTimeout(ctx, auditTimeout)
	defer cancel()
	if err := WriteAudit(ctx, a.store.Pool, a.now().UnixMilli(), entry); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, invited{inv.id, email, role})
}

func (s *Service) addInvitation(ctx context.Context, tx pgx.Tx, id auth.Identity, inv invitation) error {
	// 次數限制以人計算，跨帳本同時邀請也要排隊。這把鎖一定在帳本那一列之前拿。
	if err := store.LockOwner(ctx, tx, "ledger-invitations", id.ActorID); err != nil {
		return err
	}
	if _, err := lock(ctx, tx, id, inv.ledgerID, auth.RoleOwner); err != nil {
		return err
	}
	q, now := dbq.New(tx), s.now()
	joined, err := q.LedgerHasMemberEmail(ctx, dbq.LedgerHasMemberEmailParams{LedgerID: inv.ledgerID, Email: inv.email})
	if err != nil {
		return err
	}
	if joined {
		return httpapi.Reject(http.StatusConflict, "此電子郵件已是帳本成員")
	}
	sent, err := q.LedgerInvitationsSentSince(ctx, dbq.LedgerInvitationsSentSinceParams{UserID: id.ActorID, Since: now.Add(-invitationsWindow).UnixMilli()})
	if err != nil {
		return err
	}
	if sent >= invitationsLimit {
		return httpapi.Reject(http.StatusTooManyRequests, "邀請寄送次數過多，請稍後再試")
	}
	// 同一個信箱只有最新的連結有效。
	if err := q.LedgerRevokeInvitationsTo(ctx, dbq.LedgerRevokeInvitationsToParams{NowMs: now.UnixMilli(), LedgerID: inv.ledgerID, Email: inv.email}); err != nil {
		return err
	}
	return q.LedgerInvite(ctx, dbq.LedgerInviteParams{
		ID: inv.id, LedgerID: inv.ledgerID, Email: inv.email, Role: string(inv.role), TokenHash: inv.tokenHash, InvitedBy: id.ActorID,
		CreatedAt: now.UnixMilli(), ExpiresAt: now.Add(invitationTTL).UnixMilli(),
	})
}

// withdraw 撤銷沒有寄出的邀請並留下失敗的稽核。對方已經接受的不受影響。
func (s *Service) withdraw(ctx context.Context, invitationID string, entry AuditEntry) error {
	ctx, cancel := context.WithTimeout(ctx, auditTimeout)
	defer cancel()
	now := s.now().UnixMilli()
	return s.store.InTx(ctx, func(tx pgx.Tx) error {
		if err := dbq.New(tx).LedgerRevokeUndelivered(ctx, dbq.LedgerRevokeUndeliveredParams{NowMs: now, ID: invitationID}); err != nil {
			return err
		}
		return WriteAudit(ctx, tx, now, entry)
	})
}

// escapeHTML 對應 members/route.ts 的 escapeHtml。
var escapeHTML = strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;", `"`, "&quot;", "'", "&#39;")

func (a api) sendInvitation(ctx context.Context, id auth.Identity, ledgerName string, inv invitation, token string) error {
	origin := config.MailLinkOrigin(a.env)
	if origin == "" {
		return errors.New("APP_URL 沒有設定，或不是可以放進信件的網址")
	}
	access := "唯讀"
	if inv.role == auth.RoleEditor {
		access = "可編輯"
	}
	return a.mail(ctx, inv.email, "AssetPilot 帳本邀請："+ledgerName,
		"<p>您好，"+escapeHTML.Replace(cmp.Or(id.DisplayName, id.Email))+" 邀請你加入「"+escapeHTML.Replace(ledgerName)+"」帳本（"+access+"）。</p>"+
			`<p><a href="`+escapeHTML.Replace(origin+"/settings/ledgers?invite="+token)+`">接受帳本邀請</a></p>`+
			"<p>邀請將於 7 天後失效；你必須使用此邀請信的電子郵件登入 AssetPilot 才能接受。</p>")
}

// newToken 產生邀請連結的權杖。資料庫只存 hashToken 的結果，原文只出現在信件裡。
func newToken() string {
	var b [32]byte
	rand.Read(b[:])
	return hex.EncodeToString(b[:])
}

func hashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

func (a api) revokeInvitation(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	if _, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner); err != nil {
		return nil, err
	}
	invitationID := jsin.String(jsin.Read(r.Body, maxBody)["invitationId"])
	if invitationID == "" {
		return nil, httpapi.Reject(http.StatusBadRequest, "缺少邀請識別碼")
	}
	return a.change(r, func(tx pgx.Tx) error { return a.revoke(r.Context(), tx, id, ledgerID, invitationID) })
}

func (s *Service) revoke(ctx context.Context, tx pgx.Tx, id auth.Identity, ledgerID, invitationID string) error {
	if _, err := lock(ctx, tx, id, ledgerID, auth.RoleOwner); err != nil {
		return err
	}
	now := s.now().UnixMilli()
	revoked, err := dbq.New(tx).LedgerRevokeInvitation(ctx, dbq.LedgerRevokeInvitationParams{NowMs: now, ID: invitationID, LedgerID: ledgerID})
	if err != nil {
		return err
	}
	if revoked == 0 {
		return httpapi.Reject(http.StatusNotFound, "找不到待處理邀請")
	}
	return WriteAudit(ctx, tx, now, s.entry(id, ledgerID, auth.RoleOwner, "invitation.revoked", "invitations", invitationID))
}

var tokenFormat = regexp.MustCompile(`^[a-f0-9]{64}$`)

func errInvitation() error {
	return httpapi.Reject(http.StatusNotFound, "邀請連結無效或已失效")
}

type accepted struct {
	LedgerID string `json:"ledgerId"`
	Role     string `json:"role"`
	Accepted bool   `json:"accepted"`
}

func (a api) accept(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	// 只需要轉小寫：格式檢查會擋下其他字元。
	token := strings.ToLower(jsin.Trim(jsin.String(jsin.Read(r.Body, maxBody)["token"])))
	if !tokenFormat.MatchString(token) {
		return nil, errInvitation()
	}
	inv, err := a.queries().LedgerInvitationByToken(r.Context(), dbq.LedgerInvitationByTokenParams{TokenHash: hashToken(token), NowMs: a.now().UnixMilli()})
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return nil, errInvitation()
	case err != nil:
		return nil, err
	case auth.NormalizeEmail(id.Email) != auth.NormalizeEmail(inv.Email):
		return nil, httpapi.Reject(http.StatusForbidden, "請使用收到邀請的電子郵件帳號登入")
	}
	if err := a.store.InTx(r.Context(), func(tx pgx.Tx) error { return a.join(r.Context(), tx, id, inv) }); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, accepted{inv.LedgerID, inv.Role, true})
}

func (s *Service) join(ctx context.Context, tx pgx.Tx, id auth.Identity, inv dbq.LedgerInvitationByTokenRow) error {
	q := dbq.New(tx)
	shared, err := q.LedgerLockShared(ctx, inv.LedgerID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return err
	}
	if shared != 1 {
		return errInvitation()
	}
	_, err = q.LedgerMemberRole(ctx, dbq.LedgerMemberRoleParams{LedgerID: inv.LedgerID, UserID: id.ActorID})
	switch {
	case err == nil:
		return httpapi.Reject(http.StatusConflict, "你已是此帳本的成員")
	case !errors.Is(err, pgx.ErrNoRows):
		return err
	}
	// 等帳本鎖時邀請可能已到期，用實際接受時的時間檢查期限。
	now := s.now().UnixMilli()
	used, err := q.LedgerAcceptInvitation(ctx, dbq.LedgerAcceptInvitationParams{NowMs: now, ID: inv.ID})
	if err != nil {
		return err
	}
	if used != 1 {
		return errInvitation()
	}
	if err := q.LedgerAddMember(ctx, dbq.LedgerAddMemberParams{LedgerID: inv.LedgerID, UserID: id.ActorID, Role: inv.Role, JoinedAt: now}); err != nil {
		return err
	}
	return WriteAudit(ctx, tx, now, s.entry(id, inv.LedgerID, auth.Role(inv.Role), "invitation.accepted", "members", id.ActorID))
}
