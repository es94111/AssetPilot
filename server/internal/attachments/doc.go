// Package attachments 管理交易附件與照片加密，對應 lib/transactionAttachments.ts 與 lib/photoCrypto.ts。
//
// 刪除一定是資料庫先成功，才刪實體檔。刪除交易時在同一個資料庫交易裡刪附件：
//
//	var removed []attachments.Row
//	err := d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
//		... LockOwner(ctx, tx, "transactions", ownerID)
//		removed, err = attachments.DeleteForTransactions(ctx, tx, ownerID, txIDs)
//		... 刪除交易
//	})
//	if err == nil {
//		attachments.From(d).RemoveFiles(ctx, removed)
//	}
//
// 新增附件時會在 "transactions" 鎖內確認交易還在。刪除交易的程式要拿同一把鎖，才不會留下孤兒附件。
package attachments
