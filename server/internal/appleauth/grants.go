package appleauth

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/keyring"
)

// EncryptGrant 使用獨立的部署密鑰，與 Apple 簽章憑證和應用程式金鑰環分離。
func (s *Service) EncryptGrant(refreshToken string) (string, error) {
	return keyring.EncryptSecret(refreshToken, config.AppleLogin(s.d.Env).GrantEncryptionKey)
}

func SaveGrant(ctx context.Context, tx pgx.Tx, userID, clientID, subject, payload string) error {
	key := subjectHash(subject)
	q := dbq.New(tx)
	if err := q.AppleSaveGrant(ctx, dbq.AppleSaveGrantParams{
		ID: ids.New(), UserID: userID, ClientID: clientID, SubjectHash: key, RefreshSecret: payload,
	}); err != nil {
		return err
	}
	// 本人已再次授權；同一主體尚未呼叫 Apple 的舊撤銷取消，避免撤回新授權。
	return q.AppleClearSubjectRevocations(ctx, key)
}

func subjectHash(subject string) string {
	sum := sha256.Sum256([]byte(subject))
	return hex.EncodeToString(sum[:])
}

var ErrSubjectBusy = errors.New("正在處理前一次 Apple 授權，請稍後再試")

// HoldSubject 防止授權碼交換與同一 Apple 主體的撤銷交錯。租約透過 DB 協調，不持有交易或連線。
func (s *Service) HoldSubject(ctx context.Context, subject string) (func(), error) {
	return s.holdSubject(ctx, subjectHash(subject))
}

func (s *Service) holdSubject(ctx context.Context, key string) (func(), error) {
	now, holder := s.d.NowMS(), ids.New()
	q := dbq.New(s.d.Store.Pool)
	got, err := q.AppleHoldSubject(ctx, dbq.AppleHoldSubjectParams{
		SubjectHash: key, Holder: holder, NowMs: now, ExpiresAt: now + time.Minute.Milliseconds(),
	})
	if err != nil {
		return nil, err
	}
	if got == 0 {
		return nil, ErrSubjectBusy
	}
	return func() {
		release, cancel := context.WithTimeout(context.WithoutCancel(ctx), 2*time.Second)
		defer cancel()
		if err := q.AppleReleaseSubject(release, dbq.AppleReleaseSubjectParams{SubjectHash: key, Holder: holder}); err != nil {
			s.d.Log.Warn("無法釋放 Apple 授權租約，租約到期後可以重試")
		}
	}, nil
}

// QueueRevocation 保留撤銷所需的密文，移除與本地使用者的連結。在解除綁定或刪除帳號的交易內呼叫。
func QueueRevocation(ctx context.Context, tx dbq.DBTX, userID string, nowMS int64) error {
	return dbq.New(tx).AppleQueueRevocation(ctx, dbq.AppleQueueRevocationParams{
		UserID: userID, RevokeDeadline: nowMS + (30 * 24 * time.Hour).Milliseconds(),
	})
}

// RetryRevocations 每次處理最多十個，讓多程序以資料庫租約協調。Apple 暫時故障時密文會保留並重試。
func (s *Service) RetryRevocations(ctx context.Context) error {
	q := dbq.New(s.d.Store.Pool)
	if err := q.AppleExpireFlights(ctx, s.d.NowMS()); err != nil {
		return err
	}
	if err := q.AppleExpireRevocations(ctx, s.d.NowMS()); err != nil {
		return err
	}
	cfg := config.AppleLogin(s.d.Env)
	if !cfg.NativeEnabled() && !cfg.WebEnabled() {
		return nil
	}
	due, err := q.AppleDueRevocations(ctx, s.d.NowMS())
	if err != nil {
		return err
	}
	var failure error
	for _, entry := range due {
		if err := s.revokeDue(ctx, q, entry, cfg); err != nil {
			failure = errors.Join(failure, err)
		}
	}
	return failure
}

func (s *Service) revokeDue(ctx context.Context, q *dbq.Queries, entry dbq.AppleDueRevocationsRow, cfg config.AppleSignIn) error {
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	release, err := s.holdSubject(ctx, entry.SubjectHash)
	if errors.Is(err, ErrSubjectBusy) {
		return nil
	}
	if err != nil {
		return err
	}
	failedRevoke := false
	defer func() {
		// 網路失敗時 Apple 仍可能在處理。讓租約自然到期，再允許下一次授權。
		if !failedRevoke {
			release()
		}
	}()
	next, err := q.ApplePendingRevocation(ctx, dbq.ApplePendingRevocationParams{ID: entry.ID, NowMs: s.d.NowMS()})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	token, err := keyring.DecryptSecret(next.RefreshSecret, cfg.GrantEncryptionKey)
	if err == nil {
		err = s.Revoke(ctx, next.ClientID, token)
		failedRevoke = err != nil
	}
	if err == nil {
		return q.AppleRemoveRevocation(ctx, next.ID)
	}
	retry, cancelRetry := context.WithTimeout(context.WithoutCancel(ctx), 2*time.Second)
	defer cancelRetry()
	return errors.Join(err, q.AppleDeferRevocation(retry, dbq.AppleDeferRevocationParams{
		ID: next.ID, RevokeAfter: s.d.NowMS() + (15 * time.Minute).Milliseconds(),
	}))
}
