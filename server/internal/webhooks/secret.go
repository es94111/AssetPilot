package webhooks

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// EncryptSecret 對應 encryptWebhookSecret：金鑰環啟用時用 api-token 的使用中金鑰，
// 否則用 API_TOKEN_ENCRYPTION_KEY。主密鑰沒有設定或格式不對時，錯誤的型別是 *apitoken.Error。
//
// 會讀取金鑰環，要在資料庫交易「之前」呼叫。
func EncryptSecret(ctx context.Context, d *core.Deps, plain string) (string, error) {
	return "", errPending
}

// DecryptSecret 對應 decryptWebhookSecret，讀得懂新舊兩種格式。同樣要在交易之前呼叫。
func DecryptSecret(ctx context.Context, d *core.Deps, payload string) (string, error) {
	return "", errPending
}
