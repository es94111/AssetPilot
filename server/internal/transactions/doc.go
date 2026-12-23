// Package transactions 是收支與轉帳交易的讀寫核心，對應 lib/transactionWriteCore.ts、
// lib/transactionMutationCore.ts、lib/overseasFee.ts 與 lib/transactionEditRules.ts。
//
// 會寫入的函式都在呼叫端的交易裡執行，使用順序固定如下：
//
//	var deleted transactions.Deleted
//	err := d.Store.InTx(ctx, func(tx pgx.Tx) error {
//		if err := transactions.Lock(ctx, tx, ownerID); err != nil { // 先上鎖，再讀資料
//			return err
//		}
//		var err error
//		deleted, err = transactions.Delete(ctx, tx, d, in)
//		return err
//	})
//	if err != nil {
//		return nil, err
//	}
//	deleted.AfterCommit() // 刪除實體檔、送出 Webhook，只能在提交之後
//
// 這些函式最後才會拿到發票鎖（expense-invoices）。呼叫之後不要再去鎖其他帳戶、分類或
// 交易，否則會和資料庫觸發器互相等待。
package transactions
