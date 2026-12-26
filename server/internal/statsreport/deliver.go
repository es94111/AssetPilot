package statsreport

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/mailer"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	sendTimeout = 2 * time.Minute
	// claimLimit 過後，留著「寄送中」的紀錄就視為中斷，可以再手動執行。必須比 sendTimeout 長。
	claimLimit = 5 * time.Minute
	sending    = "：寄送中"
)

// Result 對應 runScheduledReportNow 的回傳值。真的嘗試寄信時 Channels 才有值。
type Result struct {
	Status   string   `json:"status"`
	Sent     int      `json:"sent"`
	Failed   int      `json:"failed"`
	Skipped  int      `json:"skipped"`
	Provider *string  `json:"provider,omitzero"`
	Channels []string `json:"channels,omitzero"`
	Reason   string   `json:"reason"`
}

var alreadyRunning = Result{Status: "already_running", Reason: "此排程已有任務進行中"}

// RunNow 對應 runScheduledReportNow：立刻執行一個排程，trigger 是寫進摘要的觸發來源。
// 不看今天是否已經寄過，但月報每個月只會寄一次。使用者中途離開也會寄完。
func (s *Service) RunNow(ctx context.Context, scheduleID, trigger string) (Result, error) {
	return s.run(context.WithoutCancel(ctx), scheduleID, trigger, nil)
}

// attempt 是一次執行的內容。
type attempt struct {
	id, trigger string
	at          time.Time
}

func (a attempt) summary(text string) string {
	return usertime.ISO(a.at) + " " + a.trigger + "：" + text
}

// inProgress 判斷另一個請求或另一個程式是否正在寄這份報表。
func inProgress(row dbq.ReportSchedule, now time.Time) bool {
	return strings.HasSuffix(row.LastSummary, sending) && now.Sub(time.UnixMilli(row.LastRun)) < claimLimit
}

// run 先在交易裡領取這一次的寄送，再到交易外寄信。
//
// Node 只在記憶體裡記住進行中的排程，寄完才寫 last_run，兩個程式同時執行或中途中斷都會重寄。
// 這裡在寄信前就寫好 last_run，所以每一份最多寄出一次；寄到一半中斷時，那一期不會補寄。
//
// due 不是 nil 時，上鎖後會再確認一次是否仍然到期。
func (s *Service) run(ctx context.Context, id, trigger string, due func(dbq.ReportSchedule) (bool, error)) (Result, error) {
	a := attempt{id, trigger, s.d.Now()}
	q := s.queries()
	row, err := q.StatsReportSchedule(ctx, id)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return Result{Status: "not_found", Reason: "排程不存在"}, nil
	case err != nil:
		return Result{}, err
	case inProgress(row, a.at):
		return alreadyRunning, nil
	case row.Enabled == 0 || row.NotifyEmail == 0:
		return Result{Status: "disabled", Reason: "排程已停用"}, nil
	}
	user, err := q.StatsReportUser(ctx, row.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		return s.skip(ctx, a, "使用者不存在", Result{Status: "user_not_found", Skipped: 1, Reason: "使用者不存在"})
	}
	if err != nil {
		return Result{}, err
	}
	if user.IsActive == 0 {
		return s.skip(ctx, a, "使用者帳號已停用，略過寄送", Result{Status: "skipped", Skipped: 1, Reason: "使用者帳號已停用"})
	}
	scope, denied, err := s.recipient(ctx, row)
	if err != nil {
		return Result{}, err
	}
	if denied != "" {
		return s.skip(ctx, a, denied, Result{Status: "unauthorized", Skipped: 1, Reason: denied})
	}
	if !validAddress(user.Email) {
		const reason = "Email 格式錯誤或未設定"
		err := q.StatsReportSetRun(ctx, dbq.StatsReportSetRunParams{ID: id, NowMs: a.at.UnixMilli(), Summary: a.summary(reason)})
		return Result{Status: "invalid_email", Failed: 1, Reason: reason}, err
	}
	if !s.mail.ActiveProviders().Any() {
		return s.skip(ctx, a, "寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）",
			Result{Status: "no_email_service", Failed: 1, Reason: "寄信服務未設定"})
	}
	// 日期、問候與天空和網頁用同一個時區：個人帳本是自己的，共用帳本是帳本的。
	zone := zoneOr(user.Timezone)
	if scope.Shared {
		wait, err := ledgerBehind(zone, scope.Timezone, a.at)
		if err != nil {
			return Result{}, err
		}
		if due != nil && wait {
			return Result{Status: "skipped", Skipped: 1, Reason: "帳本的時區還沒到這一天，晚一點再寄"}, nil
		}
		zone = scope.Timezone
	}
	// 內容在領取之前就寫好。計算失敗時還沒領取，下一次仍會再試。
	to := Reader{Name: user.DisplayName, Address: user.Email}
	if scope.Shared {
		to.Ledger = scope.Name
	}
	email, err := s.Build(ctx, scope.OwnerID, row.Freq, zone, to, a.at)
	if err != nil {
		return Result{}, err
	}
	monthID, stopped, err := s.claim(ctx, a, row, user, scope.LedgerID, due)
	if err != nil {
		return Result{}, err
	}
	if stopped != nil {
		return *stopped, nil
	}
	return s.deliver(ctx, a, row, user.Email, email, monthID)
}

// skip 只留下摘要，不更新 last_run，條件恢復後同一天仍會寄出。
func (s *Service) skip(ctx context.Context, a attempt, text string, r Result) (Result, error) {
	return r, s.queries().StatsReportSetSummary(ctx, dbq.StatsReportSetSummaryParams{ID: a.id, NowMs: a.at.UnixMilli(), Summary: a.summary(text)})
}

// recipient 對應 resolveScheduleDelivery：收件人現在是否仍可收到這本帳本的資料。
// 沒有指定帳本的舊排程使用個人帳本。denied 不是空字串時代表不能寄，內容是原因。
func (s *Service) recipient(ctx context.Context, row dbq.ReportSchedule) (scope ledger.Scope, denied string, err error) {
	id := textx.Trim(row.LedgerID)
	if id == "" {
		id = "personal:" + row.UserID
	}
	scope, err = s.d.Ledger.AuthorizeRecipient(ctx, row.UserID, id)
	switch {
	case errors.Is(err, ledger.ErrNotMember), errors.Is(err, ledger.ErrNotFound):
		return scope, "已失去此帳本權限，略過寄送（請重新選擇帳本或移除排程）", nil
	case err == nil && scope.Role == auth.RoleViewer:
		return scope, "此帳本為唯讀，檢視者不接收寄送", nil
	}
	return scope, "", err
}

// claim 領取這一次的寄送。stopped 不是 nil 時代表不用寄。月報另外回傳寄送紀錄的 ID。
func (s *Service) claim(ctx context.Context, a attempt, seen dbq.ReportSchedule, user dbq.StatsReportUserRow, ledgerID string,
	due func(dbq.ReportSchedule) (bool, error)) (monthID string, stopped *Result, err error) {
	month, err := usertime.Month(a.at, zoneOr(user.Timezone))
	if err != nil {
		return "", nil, err
	}
	logID := ids.New()
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		monthID, stopped = "", nil // 遇到死結會重跑
		if err := lockSchedule(ctx, tx, a.id); err != nil {
			return err
		}
		q := dbq.New(tx)
		row, err := q.StatsReportSchedule(ctx, a.id)
		switch {
		case errors.Is(err, pgx.ErrNoRows):
			stopped = &Result{Status: "not_found", Reason: "排程不存在"}
			return nil
		case err != nil:
			return err
		case row.Enabled == 0 || row.NotifyEmail == 0:
			stopped = &Result{Status: "disabled", Reason: "排程已停用"}
			return nil
		case row.LastRun != seen.LastRun: // 準備內容的期間，另一個請求已經領走
			stopped = &alreadyRunning
			return nil
		}
		if due != nil {
			if ok, err := due(row); err != nil || !ok {
				stopped = &alreadyRunning
				return err
			}
		}
		if err := store.HoldLedger(ctx, tx, ledgerID); errors.Is(err, store.ErrLedgerGone) { // 帳本剛被刪除，排程也一起刪了
			stopped = &Result{Status: "not_found", Reason: "排程不存在"}
			return nil
		} else if err != nil {
			return err
		}
		if row.Freq == monthly {
			n, err := claimMonth(ctx, tx, dbq.StatsReportClaimMonthParams{
				ID: logID, UserID: user.ID, LedgerID: ledgerID, YearMonth: month, ScheduleID: a.id, SentAt: usertime.ISO(a.at),
			})
			if err != nil {
				return err
			}
			if n == 0 {
				stopped = &Result{Status: "skipped", Skipped: 1, Reason: "本月份已寄送過"}
				return q.StatsReportSetSummary(ctx, dbq.StatsReportSetSummaryParams{
					ID: a.id, NowMs: a.at.UnixMilli(), Summary: a.summary("本月份已寄送過（dedup skip）"),
				})
			}
			monthID = logID
		}
		return q.StatsReportSetRun(ctx, dbq.StatsReportSetRunParams{
			ID: a.id, NowMs: a.at.UnixMilli(), Summary: usertime.ISO(a.at) + " " + a.trigger + sending,
		})
	})
	return monthID, stopped, err
}

// claimMonth 領取這個月的月報，回傳 0 代表已經寄過。同一個人在同一個帳本可能有兩個月報排程，所以另外鎖住這個月。
func claimMonth(ctx context.Context, tx pgx.Tx, p dbq.StatsReportClaimMonthParams) (int64, error) {
	if err := store.LockOwner(ctx, tx, "monthly-report", p.UserID+":"+p.LedgerID+":"+p.YearMonth); err != nil {
		return 0, err
	}
	q := dbq.New(tx)
	n, err := q.StatsReportRetryMonth(ctx, dbq.StatsReportRetryMonthParams{
		ID: p.ID, UserID: p.UserID, LedgerID: p.LedgerID, YearMonth: p.YearMonth, ScheduleID: p.ScheduleID, SentAt: p.SentAt,
	})
	if err != nil || n > 0 {
		return n, err
	}
	return q.StatsReportClaimMonth(ctx, p)
}

// lockSchedule 讓同一個排程的修改與領取排隊。
func lockSchedule(ctx context.Context, tx pgx.Tx, id string) error {
	return store.LockOwner(ctx, tx, "report-schedules", id)
}

func (s *Service) deliver(ctx context.Context, a attempt, row dbq.ReportSchedule, to string, email Email, monthID string) (Result, error) {
	provider, channel, problem := s.send(ctx, row, to, email)
	r := Result{Status: "completed", Sent: 1, Provider: &provider, Channels: []string{channel}, Reason: problem}
	if provider == "" {
		r = Result{Status: "failed", Failed: 1, Channels: r.Channels, Reason: problem}
	}
	summary := a.summary(channel) + "（完成於 " + usertime.ISO(s.d.Now()) + "）"
	if problem != "" {
		summary += " | 錯誤：" + problem
	}
	// 信已經寄出，關機或使用者離開都要把結果寫完。
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 10*time.Second)
	defer cancel()
	return r, s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		if monthID != "" && problem != "" {
			if err := q.StatsReportMonthFailed(ctx, dbq.StatsReportMonthFailedParams{ID: monthID, Message: textx.Storable(problem, 500)}); err != nil {
				return err
			}
		}
		return q.StatsReportSetRun(ctx, dbq.StatsReportSetRunParams{ID: a.id, NowMs: a.at.UnixMilli(), Summary: summary})
	})
}

// send 寄信前最後再確認一次成員資格。沒有寄出時 provider 是空字串，problem 是原因。
func (s *Service) send(ctx context.Context, row dbq.ReportSchedule, to string, email Email) (provider, channel, problem string) {
	ctx, cancel := context.WithTimeout(ctx, sendTimeout)
	defer cancel()
	_, denied, err := s.recipient(ctx, row)
	if denied != "" {
		return "", "Email 略過：" + denied, denied
	}
	var out mailer.Delivery
	if err == nil {
		out, err = s.mail.SendStatsEmail(ctx, mailer.Message{To: to, Subject: email.Subject, HTML: email.HTML, Text: email.Text, Images: email.Images})
	}
	switch {
	case errors.Is(err, mailer.ErrNotConfigured):
		return "", "Email 失敗", "寄信服務未設定"
	case err != nil:
		return "", "Email 失敗：" + err.Error(), err.Error()
	}
	return out.Provider, "Email 成功(" + out.Provider + ")", ""
}

// validAddress 對應 lib/scheduler.ts 的 isValidEmail：@ 前後都有文字，而且網域裡有點。
func validAddress(email string) bool {
	email = textx.Trim(email)
	local, domain, ok := strings.Cut(email, "@")
	if !ok || local == "" || strings.Contains(domain, "@") || strings.ContainsFunc(email, textx.IsSpace) {
		return false
	}
	return len(domain) > 2 && strings.Contains(domain[1:len(domain)-1], ".")
}
