package imports

import (
	"encoding/json"
	"fmt"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// every_row_* 的判斷不看匯入怎麼配對，只比對匯入前後資料庫的每一列。

// storedRow 是資料庫的一列。content 是連結與更新時間以外的全部欄位。
type storedRow struct {
	ID      string `json:"id"`
	Kind    string `json:"kind"`
	Linked  string `json:"linked"`
	Content string `json:"content"`
}

func storedRows(v trip, user string) map[string]storedRow {
	v.t.Helper()
	raw := testdb.One[string](v.t, v.s, `SELECT COALESCE(json_agg(json_build_object('id', id, 'kind', CASE WHEN is_fx_fee = 1 THEN 'fee' ELSE type END,
		'linked', COALESCE(linked_id, ''), 'content', (to_jsonb(t) - 'linked_id' - 'updated_at')::text)), '[]')::text FROM transactions t WHERE user_id = $1`, user)
	var list []storedRow
	if err := json.Unmarshal([]byte(raw), &list); err != nil {
		v.t.Fatal(err)
	}
	out := map[string]storedRow{}
	for _, r := range list {
		out[r.ID] = r
	}
	return out
}

// brokenRules 列出不合規定的地方：原有的交易被改或不見、已有的連結被換掉、連結不是雙向，或種類不對。
func brokenRules(before, after map[string]storedRow) (bad []string) {
	for id, old := range before {
		now, ok := after[id]
		switch {
		case !ok:
			bad = append(bad, "不見了 "+old.Content)
		case now.Content != old.Content:
			bad = append(bad, "被改了 "+old.Content+" → "+now.Content)
		case old.Linked != "" && now.Linked != old.Linked:
			bad = append(bad, "連結被換掉 "+old.Content)
		}
	}
	partner := map[string]string{"transfer_out": "transfer_in", "transfer_in": "transfer_out", "fee": "expense", "expense": "fee"}
	for id, now := range after {
		if now.Linked == "" {
			continue
		}
		other, ok := after[now.Linked]
		if !ok || other.Linked != id || partner[now.Kind] != other.Kind {
			bad = append(bad, fmt.Sprintf("連結不是雙向，或種類不對：%s（%s）→ %s（%s）→ %s", id, now.Kind, now.Linked, other.Kind, other.Linked))
		}
	}
	slices.Sort(bad)
	return bad
}

func (v trip) balances(user string) string {
	v.t.Helper()
	return testdb.One[string](v.t, v.s, `SELECT COALESCE(string_agg(x, ', ' ORDER BY x), '') FROM (SELECT a.name || ' ' || trim_scale(sum(CASE WHEN t.type IN ('income', 'transfer_in') THEN t.amount ELSE -t.amount END)) AS x
		FROM transactions t JOIN accounts a ON a.id = t.account_id WHERE t.user_id = $1 GROUP BY a.name) y`, user)
}

// v6 直接用 API 修改轉帳時，只清掉那一筆的連結，另一筆仍指著它（lib/transactionMutationCore.ts 的 linked_id = ”）。
// 這種帳本匯出再匯入同一本，兩筆都已經存在，應該匯入 0 筆、餘額不變。
func TestEveryRowOneSidedTransferLink(t *testing.T) {
	for _, c := range []struct{ name, out, in string }{{"轉出沒有連結", "", "o"}, {"轉入沒有連結", "i", ""}, {"另一筆指向已刪除的交易", "", "gone"}, {"兩筆都指向已刪除的交易", "x", "y"}} {
		t.Run(c.name, func(t *testing.T) {
			v := newTrip(t, testdb.New(t))
			fill(t, v, `INSERT INTO accounts (id, user_id, name) VALUES ('a', 'from', '銀行'), ('b', 'from', '現金')`,
				fmt.Sprintf(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id) VALUES
				('o', 'from', 'transfer_out', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a', 'b', '%s'),
				('i', 'from', 'transfer_in', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'b', 'a', '%s')`, c.out, c.in))
			before := v.balances("from")
			got := v.move("from", "from", "transactions")[0]
			if after := v.balances("from"); got.Body["imported"] != 0.0 || after != before {
				t.Errorf("匯入自己的匯出檔多出 %v 筆，餘額從「%s」變成「%s」", got.Body["imported"], before, after)
			}
			for id, row := range storedRows(v, "from") {
				if n := testdb.One[int](t, v.s, "SELECT count(*) FROM transactions WHERE linked_id = $1", id); n > 1 {
					t.Errorf("%s 有 %d 筆指向它", strings.TrimSpace(row.ID), n)
				}
			}
		})
	}
}

// 同樣的單向連結，檔案只有其中一半時也一樣。帳本已經有，不能再寫一筆。
func TestEveryRowOneSidedLinkHalfFile(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO accounts (id, user_id, name) VALUES ('a', 'to', '銀行'), ('b', 'to', '現金')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id, note) VALUES
				('o', 'to', 'transfer_out', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a', 'b', '', '改過的備註'),
				('i', 'to', 'transfer_in', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'b', 'a', 'o', '')`)
	// 帳本的轉出改過備註，檔案是改之前的轉入，加上另一筆備註不同的轉入。
	send(t, newDeps(v.s), "transactions", "to", fileBody(t, map[string]string{
		"日期": "2026-01-01", "類型": "轉入", "金額": "100", "台幣金額": "100", "帳戶": "現金", "轉入帳戶": "銀行", "備註": "新的"}))
	got := testdb.One[string](t, v.s, "SELECT string_agg(CASE id WHEN 'o' THEN 'o' WHEN 'i' THEN 'i' ELSE '新的' END || '→' || linked_id, ' ' ORDER BY id IN ('o', 'i') DESC, id) FROM transactions WHERE user_id = 'to'")
	if got != "i→o o→i 新的→" {
		t.Errorf("連結是 %s，帳本原本的兩筆要接回來", got)
	}
}

// 對方在別的日期、檔案裡卻有它的另一半時，接好之後只能有一個對象，舊的單向連結要清掉。
func TestEveryRowStaleLinkOnAnotherDay(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO accounts (id, user_id, name) VALUES ('a', 'to', '銀行'), ('b', 'to', '現金')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id) VALUES
				('o', 'to', 'transfer_out', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a', 'b', ''),
				('i', 'to', 'transfer_in', 100, 100, 100, 'TWD', '1', '2026-01-05', '', 'b', 'a', 'o')`)
	send(t, newDeps(v.s), "transactions", "to", fileBody(t, map[string]string{
		"日期": "2026-01-01", "類型": "轉入", "金額": "100", "台幣金額": "100", "帳戶": "現金", "轉入帳戶": "銀行"}))
	if bad := brokenRules(nil, storedRows(v, "to")); len(bad) > 0 {
		t.Error(strings.Join(bad, "\n"))
	}
}

// 帳本裡有同一次轉帳的兩筆，但沒有互相連結。檔案兩筆都有，寫明了帳戶。
// 匯入 0 筆，並把這兩筆連起來；至少要提醒，否則之後刪除其中一筆，另一筆會留下來。
func TestEveryRowBothHalvesUnlinked(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	fill(t, v, `INSERT INTO accounts (id, user_id, name) VALUES ('a', 'from', '銀行'), ('b', 'from', '現金')`,
		`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id) VALUES
				('o', 'from', 'transfer_out', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'a', 'b', ''),
				('i', 'from', 'transfer_in', 100, 100, 100, 'TWD', '1', '2026-01-01', '', 'b', 'a', '')`)
	got := v.move("from", "from", "transactions")[0]
	linked := testdb.One[int](t, v.s, "SELECT count(*) FROM transactions o JOIN transactions i ON i.id = o.linked_id AND i.linked_id = o.id WHERE o.user_id = 'from'")
	if got.Body["imported"] != 0.0 || linked == 0 && len(got.Body["warnings"].([]any)) == 0 {
		t.Errorf("匯入 %v 筆，連結 %d 筆，警告 %v", got.Body["imported"], linked, got.Body["warnings"])
	}
}
