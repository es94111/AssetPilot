package transactions

import "net/http"

const (
	// NoteMaxLength 對應 TRANSACTION_NOTE_MAX_LENGTH，以 textx.Len 計算。
	// 只有 MCP 改備註時檢查，網頁的新增與修改端點和 Node 一樣不檢查。
	NoteMaxLength = 200
	// BatchLimit 對應 TRANSACTION_BATCH_LIMIT。
	BatchLimit = 500
	// FXFeeNote 對應 FX_FEE_NOTE，是手續費交易的預設備註。
	FXFeeNote = "國外刷卡手續費"
)

// EditBlock 是交易不能修改的理由，對應 TransactionEditBlock。
type EditBlock struct {
	Code    string
	Message string
	Status  int
}

// FindEditBlock 對應 findTransactionEditBlock，nil 代表可以修改。isFXFee 是 is_fx_fee 欄位的值。
func FindEditBlock(isFXFee *int64) *EditBlock {
	if isFXFee == nil || *isFXFee != 1 {
		return nil
	}
	return &EditBlock{
		Code:    "FxFeeImmutable",
		Message: "此為自動產生的國外刷卡手續費交易，請改編輯對應的國外交易（修改後手續費會自動同步）",
		Status:  http.StatusUnprocessableEntity,
	}
}
