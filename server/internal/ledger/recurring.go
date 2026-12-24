package ledger

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// PersonalRecurringFunc 對應 processRecurringForUser(userId)，由固定收支套件提供。
// 自己開交易與上鎖，超過 30 筆的部分交給背景繼續。
type PersonalRecurringFunc func(ctx context.Context, userID, timezone string) error

// LedgerRecurringFunc 對應 processRecurringForUser(ownerID, { userTimezone, maxSync: Infinity })，
// 由固定收支套件提供，回傳新增筆數。
//
// tx 是外層已經鎖住帳本的交易，和稽核一起成功或一起還原。遇到死結時整段會重跑。
// 單筆失敗要略過繼續時，請用 savepoint（tx.Begin）包住那一筆，否則整個交易都會作廢。
type LedgerRecurringFunc func(ctx context.Context, tx pgx.Tx, ownerID, timezone string) (int, error)

// Recurring 是固定收支的外層：每人每天一次、同時只跑一次、重新確認成員資格、寫稽核。
//
//	jobs := ledgers.Recurring(recurring.ForUser, recurring.InTx)
//	guard.Hooks.PersonalRecurring = jobs.Personal
//	guard.Hooks.LedgerRecurring = jobs.Ledger
type Recurring struct {
	s        *Service
	forUser  PersonalRecurringFunc
	inTx     LedgerRecurringFunc
	personal *once
	shared   *once
}

func (s *Service) Recurring(forUser PersonalRecurringFunc, inTx LedgerRecurringFunc) *Recurring {
	return &Recurring{s: s, forUser: forUser, inTx: inTx, personal: newOnce(), shared: newOnce()}
}

// state 變了才需要重跑：換了一天，或固定收支有修改。
func (j *Recurring) state(ownerID, timezone string) func(context.Context) (string, error) {
	return func(ctx context.Context) (string, error) {
		today, err := usertime.Today(j.s.now(), timezone)
		if err != nil {
			return "", err
		}
		version, err := j.s.queries().LedgerRecurringVersion(ctx, ownerID)
		return fmt.Sprintf("%s:%d:%d", today, version.Plans, version.UpdatedAt), err
	}
}

// Personal 對應 processDueRecurringOncePerDay，做完才回傳，請求才讀得到新交易。
// 帳本正在匯入或還原時不等，之後的請求再補記。
func (j *Recurring) Personal(ctx context.Context, userID, timezone string) {
	if !config.GoRuns(j.s.env, config.JobRecurring) {
		return
	}
	err := j.personal.run(ctx, userID, j.state(userID, timezone), func(ctx context.Context) error {
		return j.forUser(ctx, userID, timezone)
	})
	if err != nil && ctx.Err() == nil && !errors.Is(err, store.ErrBusy) {
		j.s.log.Error("個人帳本的固定收支處理失敗", "userId", userID, "err", err)
	}
}

// Ledger 對應 processDueRecurringForLedger，做完才回傳。
func (j *Recurring) Ledger(ctx context.Context, ownerID, timezone string, by access.LedgerActor) {
	if !config.GoRuns(j.s.env, config.JobRecurring) {
		return
	}
	err := j.shared.run(ctx, ownerID, j.state(ownerID, timezone), func(ctx context.Context) error {
		return j.s.store.InTx(ctx, func(tx pgx.Tx) error { return j.generate(ctx, tx, ownerID, timezone, by) })
	})
	if err != nil && ctx.Err() == nil && !errors.Is(err, store.ErrBusy) {
		j.s.log.Error("共用帳本的固定收支處理失敗", "ledgerId", by.LedgerID, "err", err)
	}
}

func (j *Recurring) generate(ctx context.Context, tx pgx.Tx, ownerID, timezone string, by access.LedgerActor) error {
	q := dbq.New(tx)
	if err := store.LockBriefly(ctx, tx, func() error { return q.LedgerLock(ctx, by.LedgerID) }); err != nil {
		return err
	}
	// 等鎖的時候可能剛被移除或降為唯讀，要以上鎖後的角色為準。
	name, err := q.LedgerMemberRole(ctx, dbq.LedgerMemberRoleParams{LedgerID: by.LedgerID, UserID: by.ActorID})
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return err
	}
	role := auth.Role(name)
	if !CanWrite(role) {
		return nil
	}
	generated, err := j.inTx(ctx, tx, ownerID, timezone)
	if err != nil || generated <= 0 {
		return err
	}
	return WriteAudit(ctx, tx, j.s.now().UnixMilli(), AuditEntry{
		LedgerID: by.LedgerID, ActorID: by.ActorID, ActorEmail: by.Email, ActorRole: role,
		Action: "recurring.generated", ResourceType: "transactions", Result: "success",
		Metadata: struct {
			Generated int `json:"generated"`
		}{generated},
	})
}
