package ledger

import (
	"context"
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
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// recentJoins 是有人加入之後，擁有者的首頁多久以內還會提到。
const recentJoins = 7 * 24 * time.Hour

// 邀請的狀態。擁有者只看得到前三種。
const (
	statePending  = "pending"
	stateExpired  = "expired"
	stateDeclined = "declined"
	stateRevoked  = "revoked"
	stateAccepted = "accepted"
)

func invitationState(expiresAt, acceptedAt, revokedAt, declinedAt int64, now time.Time) string {
	switch {
	case acceptedAt > 0:
		return stateAccepted
	case declinedAt > 0:
		return stateDeclined
	case revokedAt > 0:
		return stateRevoked
	case expiresAt <= now.UnixMilli():
		return stateExpired
	}
	return statePending
}

var tokenFormat = regexp.MustCompile(`^[a-f0-9]{64}$`)

func errInvitation() error {
	return httpapi.Reject(http.StatusNotFound, "邀請連結無效或已失效")
}

// foundInvitation 把查不到改成「連結無效」。帳本刪除時邀請跟著不見，讀到一半也會遇到。
func foundInvitation(inv dbq.LedgerInvitation, err error) (dbq.LedgerInvitation, error) {
	if errors.Is(err, pgx.ErrNoRows) {
		err = errInvitation()
	}
	return inv, err
}

type receivedList struct {
	Invitations []receivedItem `json:"invitations"`
	// Unverified 是寄到這個信箱、但還不能給看內容的份數，因為信箱還沒有證明是這個人的。
	// 用同一個信箱的 Google 或 Apple 登入一次，或點信裡的連結加入，之後就看得到。
	Unverified int `json:"unverified"`
	// Joined 是最近加入我的共用帳本的人，裝置自己記得哪些看過了。
	Joined []joinedItem `json:"joined"`
}

// receivedItem 只有決定要不要加入時用得到的內容。帳本識別碼、成員與金額，加入之後才看得到。
type receivedItem struct {
	ID           string `json:"id"`
	LedgerName   string `json:"ledgerName"`
	InviterName  string `json:"inviterName"`
	InviterEmail string `json:"inviterEmail"`
	Role         string `json:"role"`
	CreatedAt    int64  `json:"createdAt"`
	ExpiresAt    int64  `json:"expiresAt"`
}

type joinedItem struct {
	LedgerID   string `json:"ledgerId"`
	LedgerName string `json:"ledgerName"`
	Name       string `json:"name"`
	Email      string `json:"email"`
	JoinedAt   int64  `json:"joinedAt"`
}

// received 列出別人寄給我、還沒有回覆的邀請，以及最近加入我的帳本的人。首頁只要讀這一次。
func (a api) received(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, q, now := r.Context(), a.queries(), a.now()
	rows, err := q.LedgerInvitationsFor(ctx, dbq.LedgerInvitationsForParams{UserID: id.ActorID, Mailbox: auth.Mailbox(id.Email), NowMs: now.UnixMilli()})
	if err != nil {
		return nil, err
	}
	confirmed, err := q.AuthEmailConfirmed(ctx, id.ActorID)
	if err != nil {
		return nil, err
	}
	joins, err := q.LedgerRecentJoins(ctx, dbq.LedgerRecentJoinsParams{UserID: id.ActorID, Since: now.Add(-recentJoins).UnixMilli()})
	if err != nil {
		return nil, err
	}
	out := receivedList{Invitations: []receivedItem{}, Joined: make([]joinedItem, len(joins))}
	if confirmed {
		for _, row := range rows {
			out.Invitations = append(out.Invitations, receivedItem{
				ID: row.ID, LedgerName: row.LedgerName, InviterName: row.InviterName, InviterEmail: row.InviterEmail,
				Role: row.Role, CreatedAt: row.CreatedAt, ExpiresAt: row.ExpiresAt,
			})
		}
	} else {
		out.Unverified = len(rows)
	}
	for i, row := range joins {
		out.Joined[i] = joinedItem(row)
	}
	return httpapi.JSON(http.StatusOK, out)
}

// previewed 是打開連結時看得到的內容。
type previewed struct {
	State string `json:"state"`
	// Mine 代表現在登入的信箱就是受邀的信箱，後半段的欄位只有這時才有。
	Mine        bool   `json:"mine"`
	EmailHint   string `json:"emailHint"`
	CanRegister bool   `json:"canRegister"`
	ExpiresAt   int64  `json:"expiresAt"`

	ID           string `json:"id,omitzero"`
	LedgerID     string `json:"ledgerId,omitzero"` // 已經是成員才有
	LedgerName   string `json:"ledgerName,omitzero"`
	InviterName  string `json:"inviterName,omitzero"`
	InviterEmail string `json:"inviterEmail,omitzero"`
	Role         string `json:"role,omitzero"`
}

// preview 讓登入頁說得出要用哪個信箱登入。權杖從本文送來，不會留在網址紀錄裡。
//
// 連結可能被轉傳，所以沒有用受邀的信箱登入時，只給遮住一部分的信箱，不給邀請的人與帳本名稱：名稱是別人自己取的，
// 不能出現在還沒登入的頁面上。不能用的連結一律 404，過期、收回與已加入的差別只告訴受邀的人。
func (a api) preview(r *http.Request) (*httpapi.Response, error) {
	if ready := a.guard.Ready; ready != nil { // 沒有經過 guard.User，要自己檢查是不是正在還原資料庫
		if err := ready(); err != nil {
			return nil, err
		}
	}
	ctx, q, now := r.Context(), a.queries(), a.now()
	inv, err := a.byToken(ctx, jsin.Read(r.Body, maxBody))
	if err != nil {
		return nil, err
	}
	id, err := a.guard.Auth.Authenticate(r)
	if rejected := (*httpapi.RejectError)(nil); err != nil && !errors.As(err, &rejected) { // 沒有登入不算錯誤
		return nil, err
	}
	mine := err == nil && auth.Mailbox(id.Email) == auth.Mailbox(inv.Email)
	if mine {
		if inv, err = latest(ctx, q, inv); err != nil {
			return nil, err
		}
	}
	state := invitationState(inv.ExpiresAt, inv.AcceptedAt, inv.RevokedAt, inv.DeclinedAt, now)
	if !mine && state != statePending {
		return nil, errInvitation()
	}
	out := previewed{State: state, Mine: mine, EmailHint: maskEmail(inv.Email), ExpiresAt: inv.ExpiresAt}
	if out.CanRegister, err = a.links.CanRegister(ctx, inv.Email); err != nil || !mine {
		if err != nil {
			return nil, err
		}
		return httpapi.JSON(http.StatusOK, out)
	}
	parties, err := q.LedgerInvitationParties(ctx, inv.ID)
	if errors.Is(err, pgx.ErrNoRows) { // 帳本剛被刪除
		return nil, errInvitation()
	}
	if err != nil {
		return nil, err
	}
	out.ID, out.Role = inv.ID, inv.Role
	out.LedgerName, out.InviterName, out.InviterEmail = parties.LedgerName, parties.InviterName, parties.InviterEmail
	switch _, err := q.LedgerMemberRole(ctx, dbq.LedgerMemberRoleParams{LedgerID: inv.LedgerID, UserID: id.ActorID}); {
	case err == nil:
		out.State, out.LedgerID = stateAccepted, inv.LedgerID
	case !errors.Is(err, pgx.ErrNoRows):
		return nil, err
	case state == stateAccepted: // 加入過又離開，或是被移除
		out.State = stateRevoked
	}
	return httpapi.JSON(http.StatusOK, out)
}

// maskEmail 留下前兩個字與網域，讓本人認得出是哪一個信箱。遮住的部分固定三個點，看不出長度。
func maskEmail(email string) string {
	local, domain, _ := strings.Cut(email, "@")
	shown := []rune(local)
	return string(shown[:min(2, max(0, len(shown)-1))]) + "•••@" + domain
}

// latest 把重寄前的那一份換成最新的，兩封信的連結都能用；看著清單時對方剛好重寄，按下去也有效。
// 收回以後沒有再邀請時，最新的就是它自己。只能在確認登入的信箱就是受邀的信箱之後呼叫。
func latest(ctx context.Context, q *dbq.Queries, inv dbq.LedgerInvitation) (dbq.LedgerInvitation, error) {
	if inv.RevokedAt == 0 {
		return inv, nil
	}
	return foundInvitation(q.LedgerInvitationNewest(ctx, dbq.LedgerInvitationNewestParams{LedgerID: inv.LedgerID, Mailbox: auth.Mailbox(inv.Email)}))
}

// reread 在鎖住帳本以後再讀一次：等鎖的時候擁有者可能剛好重寄，手上這一份已經被換掉。自己拒絕過的不換。
func reread(ctx context.Context, q *dbq.Queries, inv dbq.LedgerInvitation) (dbq.LedgerInvitation, error) {
	inv, err := foundInvitation(q.LedgerInvitationByID(ctx, inv.ID))
	if err != nil || inv.DeclinedAt > 0 {
		return inv, err
	}
	return latest(ctx, q, inv)
}

func (a api) byToken(ctx context.Context, body jsin.Body) (dbq.LedgerInvitation, error) {
	// 只需要轉小寫：格式檢查會擋下其他字元。
	token := strings.ToLower(jsin.Trim(jsin.String(body["token"])))
	if !tokenFormat.MatchString(token) {
		return dbq.LedgerInvitation{}, errInvitation()
	}
	return foundInvitation(a.queries().LedgerInvitationByToken(ctx, hashToken(token)))
}

// invitationOf 找出請求指的是哪一份邀請。清單送 invitationId，信裡的連結送 token。能不能用由後面的條件更新決定。
//
// 用識別碼時，不存在、寄給別人、信箱沒有證明過的回應完全相同，不能拿來試探。
//
// 自己拒絕過的不換成最新的，網路重送時才不會拒絕到後來的那一份。只有從舊信的連結按加入時要換，因為他看到的是後來的那一份。
func (a api) invitationOf(r *http.Request, id auth.Identity, joining bool) (inv dbq.LedgerInvitation, err error) {
	ctx, body := r.Context(), jsin.Read(r.Body, maxBody)
	if invitationID := jsin.String(body["invitationId"]); invitationID != "" {
		confirmed, err := a.queries().AuthEmailConfirmed(ctx, id.ActorID)
		if err != nil {
			return inv, err
		}
		inv, err = foundInvitation(a.queries().LedgerInvitationByID(ctx, invitationID))
		if err == nil && (!confirmed || auth.Mailbox(id.Email) != auth.Mailbox(inv.Email)) {
			err = errInvitation()
		}
		if err != nil || inv.DeclinedAt > 0 {
			return inv, err
		}
		return latest(ctx, a.queries(), inv)
	}
	if inv, err = a.byToken(ctx, body); err != nil {
		return inv, err
	}
	mine := auth.Mailbox(id.Email) == auth.Mailbox(inv.Email)
	if mine && (joining || inv.DeclinedAt == 0) {
		if inv, err = latest(ctx, a.queries(), inv); err != nil {
			return inv, err
		}
	}
	switch pending := invitationState(inv.ExpiresAt, inv.AcceptedAt, inv.RevokedAt, inv.DeclinedAt, a.now()) == statePending; {
	case mine && pending: // 權杖只寄到這個信箱，拿得出來就證明信箱是他的
		return inv, auth.ConfirmEmail(ctx, a.store.Pool, id.ActorID, id.Email, a.now().UnixMilli())
	case mine: // 已經加入或拒絕過的再按一次，由後面決定
		return inv, nil
	case pending:
		return inv, httpapi.Reject(http.StatusForbidden, "請使用收到邀請的電子郵件帳號登入")
	}
	return inv, errInvitation()
}

type accepted struct {
	LedgerID   string `json:"ledgerId"`
	LedgerName string `json:"ledgerName"`
	Role       string `json:"role"`
	Accepted   bool   `json:"accepted"`
}

// accept 加入帳本。已經是成員時回傳相同的內容與現在的角色，網路不穩再按一次不會變成錯誤。
func (a api) accept(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx := r.Context()
	inv, err := a.invitationOf(r, id, true)
	if err != nil {
		return nil, err
	}
	out := accepted{LedgerID: inv.LedgerID, Accepted: true}
	joined := false
	if err := a.store.InTx(ctx, func(tx pgx.Tx) (err error) {
		if inv, out.Role, joined, err = a.join(ctx, tx, id, inv); err != nil {
			return err
		}
		out.LedgerName, err = dbq.New(tx).LedgerName(ctx, inv.LedgerID)
		return err
	}); err != nil {
		return nil, err
	}
	if joined {
		a.tasks.Go("ledger-joined", func(ctx context.Context) error { return a.tellOwner(ctx, inv, personOf(id)) })
	}
	return httpapi.JSON(http.StatusOK, out)
}

// tellOwner 告訴現在的擁有者有人加入了，有推播就推播，沒有才寄信。信箱萬一打錯，這是他最早知道的機會。
func (a api) tellOwner(ctx context.Context, inv dbq.LedgerInvitation, member person) error {
	owner, err := a.queries().LedgerOwner(ctx, inv.LedgerID)
	if err != nil {
		return err
	}
	told, err := a.links.Joined(ctx, owner.ID, inv.ID)
	if told {
		return err
	}
	if err != nil {
		a.log.Warn("有人加入帳本的推播沒有送出，改用寄信", "ledgerId", inv.LedgerID, "err", err)
	}
	mail, err := joinedLetter(member, owner.LedgerName, auth.Role(inv.Role), a.now(), owner.Timezone, config.MailLinkOrigin(a.env))
	if err != nil {
		return err
	}
	return a.links.Mail(ctx, owner.Email, mail)
}

// join 加入帳本，回傳真的用掉的邀請與現在的角色。joined 是 false 代表本來就是成員。
func (s *Service) join(ctx context.Context, tx pgx.Tx, id auth.Identity, inv dbq.LedgerInvitation) (used dbq.LedgerInvitation, role string, joined bool, err error) {
	q := dbq.New(tx)
	shared, err := q.LedgerLockShared(ctx, inv.LedgerID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return inv, "", false, err
	}
	if shared != 1 {
		return inv, "", false, errInvitation()
	}
	if role, err = q.LedgerMemberRole(ctx, dbq.LedgerMemberRoleParams{LedgerID: inv.LedgerID, UserID: id.ActorID}); !errors.Is(err, pgx.ErrNoRows) {
		return inv, role, false, err
	}
	if inv, err = reread(ctx, q, inv); err != nil {
		return inv, "", false, err
	}
	// 等帳本鎖時邀請可能已到期，用實際接受時的時間檢查期限。
	now := s.now().UnixMilli()
	taken, err := q.LedgerAcceptInvitation(ctx, dbq.LedgerAcceptInvitationParams{NowMs: now, ID: inv.ID})
	if err != nil {
		return inv, "", false, err
	}
	if taken != 1 {
		return inv, "", false, errInvitation()
	}
	if err := q.LedgerAddMember(ctx, dbq.LedgerAddMemberParams{LedgerID: inv.LedgerID, UserID: id.ActorID, Role: inv.Role, JoinedAt: now}); err != nil {
		return inv, "", false, err
	}
	return inv, inv.Role, true, WriteAudit(ctx, tx, now, s.entry(id, inv.LedgerID, auth.Role(inv.Role), "invitation.accepted", "members", id.ActorID))
}

func (a api) decline(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	inv, err := a.invitationOf(r, id, false)
	if err != nil {
		return nil, err
	}
	return a.change(r, func(tx pgx.Tx) error { return a.refuse(r.Context(), tx, id, inv) })
}

// refuse 拒絕邀請。擁有者會看到「對方選擇不加入」，不另外通知。再按一次也算成功。
func (s *Service) refuse(ctx context.Context, tx pgx.Tx, id auth.Identity, inv dbq.LedgerInvitation) error {
	q := dbq.New(tx)
	if _, err := q.LedgerLockShared(ctx, inv.LedgerID); errors.Is(err, pgx.ErrNoRows) { // 帳本剛被刪除
		return errInvitation()
	} else if err != nil {
		return err
	}
	inv, err := reread(ctx, q, inv)
	if err != nil {
		return err
	}
	now := s.now().UnixMilli()
	declined, err := q.LedgerDeclineInvitation(ctx, dbq.LedgerDeclineInvitationParams{NowMs: now, ID: inv.ID})
	if err != nil {
		return err
	}
	if declined != 1 {
		if inv.DeclinedAt > 0 {
			return nil
		}
		return errInvitation()
	}
	entry := s.entry(id, inv.LedgerID, auth.Role(inv.Role), "invitation.declined", "invitations", inv.ID)
	entry.Metadata = invitationMetadata{Email: inv.Email, Role: auth.Role(inv.Role)}
	return WriteAudit(ctx, tx, now, entry)
}
