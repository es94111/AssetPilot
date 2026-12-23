package imports

import (
	"context"
	"errors"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tags"
)

type created struct {
	Categories []string `json:"categories"`
	Accounts   []string `json:"accounts"`
}

// transactionsBody 對應 TransactionImportResult。
type transactionsBody struct {
	Imported       int             `json:"imported"`
	Skipped        int             `json:"skipped"`
	Errors         []rowError      `json:"errors"`
	Warnings       []importWarning `json:"warnings"`
	Created        created         `json:"created"`
	UnknownColumns []string        `json:"unknownColumns"`
}

// importTransactions 對應 POST /api/transactions/import。
func importTransactions(ctx context.Context, tx pgx.Tx, j *job) (result, error) {
	unknown := unknownColumns(j.columns)
	if len(unknown) > 0 {
		j.d.Log.Info("匯入檔有不認得的欄位", "event", "csv_unknown_columns",
			"userId", j.ownerID, "action", "import_transactions", "columns", unknown)
	}
	j.run.Update(0, PhaseValidating)
	// 帳戶與分類也要鎖住，讀到的 ID 才不會在寫入前被刪除，自動建立時也不會重複。
	for _, domain := range []string{"accounts", "categories", "transactions"} {
		if err := store.LockOwner(ctx, tx, domain, j.ownerID); err != nil {
			return result{}, err
		}
	}
	q := dbq.New(tx)
	categories, err := q.ImportsCategories(ctx, j.ownerID)
	if err != nil {
		return result{}, err
	}
	accounts, err := q.ImportsAccounts(ctx, j.ownerID)
	if err != nil {
		return result{}, err
	}
	known := newLookup(categories, accounts)
	ledger, err := loadLedger(ctx, q, j, categories, accounts, known)
	if err != nil {
		return result{}, err
	}

	j.stage = PhaseAutoCreate
	made := created{}
	if j.autoCreate {
		if made, err = autoCreate(ctx, q, j, known, ledger); err != nil {
			return result{}, err
		}
	}

	j.stage = PhaseWriting
	j.run.Update(0, PhaseWriting)
	var bad rejected
	rows, err := parseTransactions(j.rows, known, &bad)
	if err != nil {
		return result{}, err
	}
	j.run.Update(0, PhasePairing)
	file := make([]*half, len(rows))
	for i := range rows {
		rows[i].id = ids.New()
		file[i] = rows[i].half()
		file[i].id = rows[i].id
	}
	matcher{file, ledger}.run()
	fresh := rows[:0]
	warnings := []importWarning{}
	for i, h := range file {
		if h.done {
			bad.skipped++
			continue
		}
		t := rows[i]
		if t.linkedID, t.isFee = h.linkedID, h.isFee; h.isFee {
			t.tagNames = nil // 手續費不能加標籤
		}
		if h.transfer() && h.linkedID == "" {
			reason := map[string]string{"transfer_out": "未找到對應轉入", "transfer_in": "未找到對應轉出"}[h.kind]
			warnings = append(warnings, importWarning{t.idx + 2, "unpaired_transfer", reason})
		}
		fresh = append(fresh, t)
	}
	rows = fresh
	j.run.Update(0, PhaseWriting)
	if err := writeTransactions(ctx, tx, j, rows); err != nil {
		return result{}, err
	}
	ledger = slices.DeleteFunc(ledger, func(h *half) bool { return !h.changed })
	if len(ledger) > 0 {
		if err := q.ImportsLink(ctx, dbq.ImportsLinkParams{
			UserID: j.ownerID, NowMs: j.now.UnixMilli(),
			Ids:       column(ledger, func(h *half) string { return h.id }),
			LinkedIds: column(ledger, func(h *half) string { return h.linkedID }),
		}); err != nil {
			return result{}, err
		}
	}
	j.run.Update(len(rows), PhaseFinalizing)
	return result{
		body: transactionsBody{len(rows), bad.skipped, bad.shown(), warnings, made, unknown},
		audit: successAudit{
			Rows: len(j.rows), Imported: len(rows), Skipped: bad.skipped, Errors: len(bad.errors),
			Warnings: len(warnings), UnknownColumns: unknown,
		},
		processed: len(rows),
	}, nil
}

func bit(b bool) int64 {
	if b {
		return 1
	}
	return 0
}

var autoColors = []string{"#6366f1", "#f59e0b", "#10b981", "#ef4444", "#3b82f6", "#8b5cf6", "#ec4899", "#14b8a6"}

// autoCreate 建立檔案裡提到、帳本裡還沒有的分類與帳戶，並加進 known。
// 不會匯入的列不建立，否則會留下空的分類與帳戶。轉帳不建立分類。
//
// 收支類型不同的同名分類不能共用。例外是帳本裡已經有這筆交易、而且就掛在那個分類，這時不需要新的分類。
func autoCreate(ctx context.Context, q *dbq.Queries, j *job, known lookup, ledger []*half) (created, error) {
	order, err := q.ImportsCategoryMaxOrder(ctx, j.ownerID)
	if err != nil {
		return created{}, err
	}
	existing := map[string]bool{}
	for _, h := range ledger {
		existing[h.contents[0]] = true
	}
	var made created
	categories := newCategories{order: order}
	var accountIDs []string
	addAccount := func(v any) {
		name := jsin.Trim(jsin.Text(v))
		if !jsin.Truthy(v) || name == "" || known.accounts[name] != "" {
			return
		}
		id := ids.New()
		known.accounts[name] = id
		accountIDs, made.Accounts = append(accountIDs, id), append(made.Accounts, name)
	}
	for _, row := range j.rows {
		if row == nil {
			return created{}, nullRowError{"date"}
		}
		t, problem := parseTransaction(row, known)
		if problem != "" {
			continue
		}
		category := cell(row, "category", "分類")
		if name := jsin.Trim(jsin.Text(category)); tags.Taggable(t.kind) && jsin.Truthy(category) && name != "" {
			same, other := known.category(t.kind, name)
			if same == "" && (other == "" || !existing[contentKey(t.date, t.kind, other, t.amount, t.accountID, t.note)]) {
				categories.create(known, t.kind, name)
			}
		}
		addAccount(cell(row, "account", "帳戶"))
		addAccount(cell(row, "transferToAccount", "transfer_to_account", "轉入帳戶"))
	}
	made.Categories = categories.names
	for part := range slices.Chunk(categories.rows, batchSize) {
		if err := insertCategories(ctx, q, j.ownerID, part); err != nil {
			return created{}, err
		}
	}
	if len(accountIDs) == 0 {
		return made, nil
	}
	return made, q.ImportsAutoCreateAccounts(ctx, dbq.ImportsAutoCreateAccountsParams{
		UserID: j.ownerID, Ids: accountIDs, Names: made.Accounts,
	})
}

func writeTransactions(ctx context.Context, tx pgx.Tx, j *job, rows []transactionRow) error {
	tagIDs, err := resolveTags(ctx, tx, j, rows)
	if err != nil {
		return err
	}
	// 發票的鎖最後才拿。提交時的配對觸發器也用這一把。
	if err := store.LockOwner(ctx, tx, "expense-invoices", j.ownerID); err != nil {
		return err
	}
	q, nowMS := dbq.New(tx), j.now.UnixMilli()
	err = j.inBatches(len(rows), func(lo, hi int) error {
		part := rows[lo:hi]
		if err := q.ImportsInsertTransactions(ctx, dbq.ImportsInsertTransactionsParams{
			UserID: j.ownerID, NowMs: nowMS,
			Ids:                  column(part, func(t transactionRow) string { return t.id }),
			Types:                column(part, func(t transactionRow) string { return t.kind }),
			Amounts:              column(part, func(t transactionRow) string { return numeric(t.amount) }),
			Currencies:           column(part, func(t transactionRow) string { return t.currency }),
			OriginalAmounts:      column(part, func(t transactionRow) string { return numeric(t.original) }),
			FxRates:              column(part, func(t transactionRow) string { return t.fxRate }),
			FxFees:               column(part, func(t transactionRow) string { return numeric(t.fee) }),
			TwdAmounts:           column(part, func(t transactionRow) string { return numeric(t.twd) }),
			Dates:                column(part, func(t transactionRow) string { return t.date }),
			CategoryIds:          column(part, func(t transactionRow) string { return t.categoryID }),
			AccountIds:           column(part, func(t transactionRow) string { return t.accountID }),
			Notes:                column(part, func(t transactionRow) string { return t.note }),
			LinkedIds:            column(part, func(t transactionRow) string { return t.linkedID }),
			TransferToAccountIds: column(part, func(t transactionRow) string { return t.toAccount }),
			Tags:                 column(part, func(t transactionRow) string { return t.tags }),
			Excluded:             column(part, func(t transactionRow) int64 { return t.excluded }),
			IsFee:                column(part, func(t transactionRow) int64 { return bit(t.isFee) }),
		}); err != nil {
			return err
		}
		links := dbq.ImportsInsertTagLinksParams{UserID: j.ownerID, NowMs: nowMS}
		for _, t := range part {
			for _, name := range t.tagNames {
				if id := tagIDs[tags.NameKey(name)]; id != "" {
					links.TransactionIds, links.TagIds = append(links.TransactionIds, t.id), append(links.TagIds, id)
				}
			}
		}
		if len(links.TagIds) == 0 {
			return nil
		}
		return q.ImportsInsertTagLinks(ctx, links)
	})
	if err != nil {
		return err
	}
	return store.BeforeBulkCommit(ctx, tx)
}

// resolveTags 找出或建立檔案裡的標籤，回傳 NameKey 對應的 ID。已停用的標籤不會加到交易上，也不在結果裡。
//
// Node 每筆交易呼叫一次 setTransactionTags。這裡的交易都是剛新增的收入或支出，
// 只需要逐個名稱查一次標籤，關聯再整批寫入。
func resolveTags(ctx context.Context, tx pgx.Tx, j *job, rows []transactionRow) (map[string]string, error) {
	found, seen := map[string]string{}, map[string]bool{}
	for _, t := range rows {
		for _, name := range t.tagNames {
			key := tags.NameKey(name)
			if seen[key] {
				continue
			}
			seen[key] = true
			tag, err := findOrCreateTag(ctx, tx, j, name)
			if err != nil {
				return nil, err
			}
			if tag.IsActive {
				found[key] = tag.ID
			}
		}
	}
	if len(found) == 0 {
		return found, nil
	}
	// 鎖住標籤列，擋住同時進行的刪除與停用，直到關聯寫完。
	all := make([]string, 0, len(found))
	for _, id := range found {
		all = append(all, id)
	}
	locked, err := dbq.New(tx).TagsLockState(ctx, dbq.TagsLockStateParams{UserID: j.ownerID, Ids: all})
	if err != nil {
		return nil, err
	}
	usable := make(map[string]bool, len(locked))
	for _, t := range locked {
		usable[t.ID] = t.IsActive != 0
	}
	for key, id := range found {
		if !usable[id] {
			delete(found, key)
		}
	}
	return found, nil
}

func findOrCreateTag(ctx context.Context, tx pgx.Tx, j *job, name string) (tags.Tag, error) {
	for {
		found, err := tags.FindByName(ctx, tx, j.ownerID, name)
		if err != nil {
			return tags.Tag{}, err
		}
		if found != nil {
			return *found, nil
		}
		tag, err := tags.Create(ctx, tx, j.ownerID, name, tags.DefaultColor, j.now.UnixMilli())
		var refused *tags.Error
		if !errors.As(err, &refused) {
			return tag, err
		}
		// 剛好有人建立了同名標籤，再查一次就找得到。
	}
}
