package login

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const recoveryCodeCount = 10

type recoveryCodeStatus struct {
	Codes     []string `json:"codes,omitzero"` // 明文只在產生時回傳一次
	Generated bool     `json:"generated"`
	Remaining int64    `json:"remaining"`
	Total     int64    `json:"total"`
	CreatedAt *int64   `json:"createdAt"`
}

// codeStatus 對應 getRecoveryCodeStatus。
func codeStatus(ctx context.Context, db dbq.DBTX, userID string) (recoveryCodeStatus, error) {
	row, err := dbq.New(db).LoginRecoveryStatus(ctx, userID)
	out := recoveryCodeStatus{Generated: row.Total > 0, Remaining: row.Remaining, Total: row.Total}
	if out.Generated {
		out.CreatedAt = &row.CreatedAt
	}
	return out, err
}

func (s *Service) recoveryStatus(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return noStore(func(r *http.Request) (*httpapi.Response, error) {
		status, err := codeStatus(r.Context(), s.d.Store.Pool, id.ActorID)
		if err != nil {
			return nil, err
		}
		return httpapi.JSON(http.StatusOK, status)
	})(r)
}

func (s *Service) recoveryRegenerate(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return noStore(func(r *http.Request) (*httpapi.Response, error) {
		check, err := s.VerifyStepUpReauth(r, id, jsin.Read(r.Body, maxBody))
		if err != nil {
			return nil, err
		}
		if !check.OK {
			return nil, httpapi.RejectBody(check.Status, struct {
				Error          string `json:"error"`
				ReauthRequired bool   `json:"reauthRequired"`
			}{check.Error, check.ReauthRequired})
		}
		status, again, err := s.regenerateCodes(r.Context(), id)
		if err != nil {
			return nil, err
		}
		action := "recovery_codes_generate"
		if again {
			action = "recovery_codes_regenerate"
		}
		s.auditRecovery(r, id.ActorID, action, "success", map[string]any{"recovery_code_count": len(status.Codes)})
		return httpapi.JSON(http.StatusOK, status)
	})(r)
}

// regenerateCodes 對應 regenerateRecoveryCodes：作廢舊的一組和進行中的復原，再產生新的。
// again 表示先前已經產生過。鎖住使用者，同時按兩次才不會留下兩組都有效的復原碼。
func (s *Service) regenerateCodes(ctx context.Context, id auth.Identity) (status recoveryCodeStatus, again bool, err error) {
	codes := make([]string, recoveryCodeCount)
	batch := dbq.LoginInsertRecoveryCodesParams{UserID: id.ActorID, Now: s.d.NowMS()}
	for i := range codes {
		codes[i] = generateRecoveryCode()
		batch.Ids = append(batch.Ids, ids.New())
		batch.CodeHashes = append(batch.CodeHashes, hashRecoveryCode(normalizeRecoveryCode(codes[i])))
	}
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if _, err := dbq.New(tx).LoginLockUser(ctx, id.ActorID); err != nil {
			return err
		}
		if err := auth.HoldLogin(ctx, tx, id); err != nil {
			return err
		}
		status, again, err = replaceCodes(ctx, tx, batch)
		return err
	})
	status.Codes = codes
	return status, again, err
}

// replaceCodes 要在鎖住使用者之後呼叫。
func replaceCodes(ctx context.Context, tx pgx.Tx, batch dbq.LoginInsertRecoveryCodesParams) (status recoveryCodeStatus, again bool, err error) {
	q := dbq.New(tx)
	before, err := codeStatus(ctx, tx, batch.UserID)
	if err != nil {
		return status, false, err
	}
	err = errors.Join(
		q.LoginRevokeRecoveryCodes(ctx, dbq.LoginRevokeRecoveryCodesParams{Now: batch.Now, UserID: batch.UserID}),
		q.LoginInsertRecoveryCodes(ctx, batch),
		q.LoginRevokeRecoverySessions(ctx, dbq.LoginRevokeRecoverySessionsParams{Now: batch.Now, UserID: batch.UserID}),
	)
	if err != nil {
		return status, false, err
	}
	status, err = codeStatus(ctx, tx, batch.UserID)
	return status, before.Generated, err
}

// auditRecovery 只記錄動作與筆數，不含復原碼或雜湊。要在交易結束後呼叫。
func (s *Service) auditRecovery(r *http.Request, userID, action, result string, metadata any) {
	ip, agent := s.d.Audit.Client(r)
	s.d.Audit.WriteOperation(r.Context(), audit.Entry{UserID: userID, Action: action, Result: result, IPAddress: ip, UserAgent: agent, Metadata: metadata})
}
