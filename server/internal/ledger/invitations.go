package ledger

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"net/http"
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
	invitationsLimit  = 20                  // 每人每小時，所有帳本合計
	perInboxLimit     = 3                   // 同一個人一天內寄給同一個人，包含重寄
	receivedLimit     = 5                   // 同一個人一天內從所有人收到的邀請信，超過只在站內顯示
	invitationHistory = 30 * 24 * time.Hour // 過期與被拒絕的在擁有者那裡留多久
)

// validEmail 對應 isValidLedgerEmail：/^[^\s@]+@[^\s@]+\.[^\s@]+$/。
// 比 auth.IsValidEmail 寬鬆，例如接受連續的句點。
func validEmail(email string) bool {
	local, domain, ok := strings.Cut(email, "@")
	return ok && local != "" && len(domain) > 2 && strings.Contains(domain[1:len(domain)-1], ".") &&
		!strings.Contains(domain, "@") && !strings.ContainsFunc(email, jsin.IsSpace)
}

// onlyAddress 表示裡面只有信箱會用的字。「一段文字<信箱>」會被寄信服務當成名稱加信箱照樣寄到，信裡也會原樣寫出那段文字。
// Google 和 Apple 登入的信箱都是英文與數字，用其他文字的信箱本來就登入不了。
func onlyAddress(email string) bool {
	local, _, _ := strings.Cut(email, "@")
	return len(local) <= 64 && !strings.ContainsFunc(email, func(r rune) bool { return r <= ' ' || r > '~' || strings.ContainsRune(`<>()[]:;,\"`, r) })
}

// inbox 是計算寄信次數用的信箱，任何網域都不看加號後面的字。邀請是給誰的仍然看 auth.Mailbox。
func inbox(email string) string {
	local, domain, _ := strings.Cut(auth.Mailbox(email), "@")
	local, _, _ = strings.Cut(local, "+")
	return local + "@" + domain
}

type invitationItem struct {
	ID        string `json:"id"`
	Email     string `json:"email"`
	Role      string `json:"role"`
	CreatedAt int64  `json:"createdAt"`
	ExpiresAt int64  `json:"expiresAt"`
	Status    string `json:"status"` // pending、expired、declined。不能多給對方有沒有帳號、看過沒有
}

func (a api) invitations(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ledgerID := r.PathValue("ledgerId")
	if _, err := a.manage(r.Context(), id, ledgerID, auth.RoleOwner); err != nil {
		return nil, err
	}
	now := a.now()
	// 舊版 App 會把每一列都當成等待中，所以過期與被拒絕的要另外要求才給。
	history := queryParam(r.URL.RawQuery, "all") == "1"
	since := now
	if history {
		since = now.Add(-invitationHistory)
	}
	rows, err := a.queries().LedgerSentInvitations(r.Context(), dbq.LedgerSentInvitationsParams{LedgerID: ledgerID, NowMs: now.UnixMilli(), Since: since.UnixMilli()})
	if err != nil {
		return nil, err
	}
	out := make([]invitationItem, 0, len(rows))
	for _, row := range rows {
		status := invitationState(row.ExpiresAt, 0, row.DeclinedAt, row.DeclinedAt, now)
		if history || status == statePending {
			out = append(out, invitationItem{row.ID, row.Email, row.Role, row.CreatedAt, row.ExpiresAt, status})
		}
	}
	return httpapi.JSON(http.StatusOK, out)
}

type invitation struct {
	id, ledgerID, email string
	role                auth.Role
	tokenHash           string
	expiresAt           time.Time
}

type invitationMetadata struct {
	Email  string    `json:"email"`
	Role   auth.Role `json:"role"`
	Unsent bool      `json:"unsent,omitzero"` // 邀請建立了，信沒有寄出
}

type invited struct {
	ID        string    `json:"id"`
	Email     string    `json:"email"`
	Role      auth.Role `json:"role"`
	ExpiresAt int64     `json:"expiresAt"`
	Mailed    bool      `json:"mailed"`
}

// invite 對應 POST members：先存邀請並提交，再寄信。信寄不出去時邀請仍然有效，對方用這個信箱登入就看得到，回應的 mailed 是 false。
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
	case textx.Len(email) > 254 || !validEmail(email) || !onlyAddress(email):
		return nil, httpapi.Reject(http.StatusBadRequest, "請輸入有效的電子郵件")
	case !ok:
		return nil, httpapi.Reject(http.StatusBadRequest, "邀請角色只能是 editor 或 viewer")
	case auth.Mailbox(email) == auth.Mailbox(id.Email):
		return nil, httpapi.Reject(http.StatusConflict, "你已是此帳本的成員")
	}
	token := newToken()
	inv := invitation{id: ids.New(), ledgerID: ledgerID, email: email, role: role, tokenHash: hashToken(token), expiresAt: a.now().Add(invitationTTL)}
	mailed := false
	if err := a.store.InTx(r.Context(), func(tx pgx.Tx) (err error) {
		mailed, err = a.addInvitation(r.Context(), tx, id, inv)
		return err
	}); err != nil {
		return nil, err
	}

	// 邀請已經存好。使用者中途離開也要寄完，並留下正確的結果。
	ctx := context.WithoutCancel(r.Context())
	entry := a.entry(id, ledgerID, auth.RoleOwner, "member.invited", "invitations", inv.id)
	if mailed {
		if err := a.sendInvitation(ctx, id, row.Name, inv, token); err != nil {
			a.log.Warn("帳本邀請信寄送失敗", "ledgerId", ledgerID, "err", err)
			mailed = false
		}
	}
	entry.Metadata = invitationMetadata{email, role, !mailed}
	if a.links.Invited != nil { // 不等結果，也不寫進回應，邀請的人不會知道對方有沒有帳號
		a.links.Invited(email)
	}
	entry.IPAddress, entry.UserAgent = forwardedFor(r), httpapi.Header(r.Header, "User-Agent")
	ctx, cancel := context.WithTimeout(ctx, auditTimeout)
	defer cancel()
	if err := WriteAudit(ctx, a.store.Pool, a.now().UnixMilli(), entry); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, invited{inv.id, email, role, inv.expiresAt.UnixMilli(), mailed})
}

// addInvitation 存下邀請。mail 是 false 代表這個信箱今天已經收到太多邀請，不再寄信。
func (s *Service) addInvitation(ctx context.Context, tx pgx.Tx, id auth.Identity, inv invitation) (mail bool, err error) {
	// 次數限制以人計算，跨帳本同時邀請也要排隊。這把鎖一定在帳本那一列之前拿。
	if err := store.LockOwner(ctx, tx, "ledger-invitations", id.ActorID); err != nil {
		return false, err
	}
	if _, err := lock(ctx, tx, id, inv.ledgerID, auth.RoleOwner); err != nil {
		return false, err
	}
	q, now, mailbox := dbq.New(tx), s.now(), auth.Mailbox(inv.email)
	joined, err := q.LedgerHasMemberEmail(ctx, dbq.LedgerHasMemberEmailParams{LedgerID: inv.ledgerID, Mailbox: mailbox})
	if err != nil {
		return false, err
	}
	if joined {
		return false, httpapi.Reject(http.StatusConflict, "此電子郵件已是帳本成員")
	}
	sent, err := q.LedgerInvitationsSentSince(ctx, dbq.LedgerInvitationsSentSinceParams{
		UserID: id.ActorID, Mailbox: mailbox, Inbox: inbox(inv.email), Hour: now.Add(-invitationsWindow).UnixMilli(), Day: now.Add(-24 * time.Hour).UnixMilli(),
	})
	switch {
	case err != nil:
		return false, err
	case sent.Total >= invitationsLimit:
		return false, httpapi.Reject(http.StatusTooManyRequests, "邀請寄送次數過多，請稍後再試")
	case sent.ToInbox >= perInboxLimit:
		return false, httpapi.RejectBody(http.StatusTooManyRequests, struct {
			Error string `json:"error"`
			Code  string `json:"code"`
		}{"今天已經邀請這個信箱好幾次了，請明天再試", "invitation_too_soon"})
	}
	// 同一個信箱只有最新的連結有效。重寄算同一個邀請，推播和提醒過的不再來一次。
	// 今天已經因為別本帳通知過對方的，這一份也算通知過，不會明天、後天各再響一次；其餘仍列在 App 裡。
	replaced, err := q.LedgerRevokeInvitationsTo(ctx, dbq.LedgerRevokeInvitationsToParams{NowMs: now.UnixMilli(), LedgerID: inv.ledgerID, Mailbox: mailbox})
	if err != nil {
		return false, err
	}
	notified, reminded := sent.NotifiedAt, int64(0)
	for _, old := range replaced {
		notified, reminded = max(notified, old.NotifiedAt), max(reminded, old.RemindedAt)
	}
	return sent.Received < receivedLimit, q.LedgerInvite(ctx, dbq.LedgerInviteParams{
		ID: inv.id, LedgerID: inv.ledgerID, Email: inv.email, Role: string(inv.role), TokenHash: inv.tokenHash, InvitedBy: id.ActorID,
		CreatedAt: now.UnixMilli(), ExpiresAt: inv.expiresAt.UnixMilli(), NotifiedAt: notified, RemindedAt: reminded,
	})
}

func (a api) sendInvitation(ctx context.Context, id auth.Identity, ledgerName string, inv invitation, token string) error {
	origin := config.MailLinkOrigin(a.env)
	if origin == "" {
		return errors.New("APP_URL 沒有設定，或不是可以放進信件的網址")
	}
	confirmed, err := a.queries().AuthEmailConfirmed(ctx, id.ActorID)
	if err != nil {
		return err
	}
	mail, err := offer{
		from: personOf(id), confirmed: confirmed, ledger: ledgerName, to: inv.email, role: inv.role, expiresAt: inv.expiresAt, timezone: id.Timezone, origin: origin,
	}.invitation(token)
	if err != nil {
		return err
	}
	return a.links.Mail(ctx, inv.email, mail)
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
