package ledger

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
)

const (
	// ReminderInterval 是多久檢查一次有沒有該提醒的邀請。
	ReminderInterval = time.Hour
	reminderAfter    = 5 * 24 * time.Hour // 邀請滿五天還沒回覆
	reminderLatest   = 12 * time.Hour     // 離到期不到半天就不寄，信看到時可能已經過期
	reminderGiveUp   = 3                  // 連續幾封寄不出去就當成郵件服務有問題，下次再試
	reminderRetry    = 6 * time.Hour      // 寄失敗的隔多久再試。一直寄到不存在的信箱會影響寄件信譽
	reminderQuiet    = 24 * time.Hour     // 同一個信箱一天最多一封，好幾個人邀請他也一樣
	reminderSend     = 2 * time.Minute    // 一封信最多寄多久
)

// ForgetDeletedInvitations 刪掉帳本已經刪除、滿一天的邀請。留著只為了計算寄信次數，之後不能再留別人的信箱。
// 和寄信無關，沒有設定郵件服務時也要執行。
func (s *Service) ForgetDeletedInvitations(ctx context.Context) error {
	return s.queries().LedgerForgetDeletedInvitations(ctx, s.now().Add(-24*time.Hour).UnixMilli())
}

// RemindInvitees 替滿五天還沒回覆的邀請各寄一封提醒信，由 scheduler 每小時執行。
//
// 先把 reminded_at 寫進資料庫再寄，所以每個邀請最多一封，幾個執行個體同時執行也一樣；寄到一半程式中斷時，那一封不會補寄。
// 郵件服務明確回報失敗的會取消登記，隔 reminderRetry 再試，直到離到期不到半天。
//
// 關機時先把手上這一封寄完再停。中途取消的話，郵件服務可能已經收下，之後又會再寄一次。
func (s *Service) RemindInvitees(ctx context.Context, mail SendMail) error {
	q := s.queries()
	origin := config.MailLinkOrigin(s.env)
	if origin == "" {
		return nil // 沒有網址可以放進信裡，邀請信也寄不出去
	}
	var unsent []string
	var last error
	defer func() {
		if len(unsent) > 0 { // 關機時也要放回去，否則再也不會寄
			ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), auditTimeout)
			defer cancel()
			if err := q.LedgerReleaseReminders(ctx, dbq.LedgerReleaseRemindersParams{NowMs: s.now().UnixMilli(), Ids: unsent}); err != nil {
				s.log.Error("沒寄出的邀請提醒信無法放回，不會再寄", "count", len(unsent), "err", err)
			}
		}
	}()
	for failed := 0; failed < reminderGiveUp; {
		if err := ctx.Err(); err != nil {
			return errors.Join(last, err)
		}
		now := s.now()
		inv, err := q.LedgerClaimReminder(ctx, dbq.LedgerClaimReminderParams{
			NowMs: now.UnixMilli(), Due: now.Add(-reminderAfter).UnixMilli(), Latest: now.Add(reminderLatest).UnixMilli(), Retry: now.Add(-reminderRetry).UnixMilli(),
			QuietSince: now.Add(-reminderQuiet).UnixMilli(),
		})
		if errors.Is(err, pgx.ErrNoRows) {
			break
		}
		if err != nil {
			return errors.Join(last, err)
		}
		if err := s.remind(ctx, mail, origin, inv); err != nil {
			unsent, last, failed = append(unsent, inv.ID), err, failed+1
			continue
		}
		failed = 0
	}
	return last
}

// remind 寄出一封提醒信。資料庫沒有權杖的原文，所以連結不帶權杖，用受邀的信箱登入就看得到邀請。第一封信的連結仍然有效。
func (s *Service) remind(ctx context.Context, mail SendMail, origin string, inv dbq.LedgerInvitation) error {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), reminderSend)
	defer cancel()
	parties, err := s.queries().LedgerInvitationParties(ctx, inv.ID)
	if err != nil {
		return err
	}
	text, err := offer{
		from: person{parties.InviterName, parties.InviterEmail}, confirmed: parties.InviterConfirmed, ledger: parties.LedgerName, to: inv.Email, role: auth.Role(inv.Role),
		expiresAt: time.UnixMilli(inv.ExpiresAt), timezone: parties.InviterTimezone, origin: origin,
	}.reminder()
	if err != nil {
		return err
	}
	return mail(ctx, inv.Email, text)
}
