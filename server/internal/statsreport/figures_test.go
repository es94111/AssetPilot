package statsreport_test

import (
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/statsreport"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 信裡新加的數字都從資料庫算：和前一期比的分類、最大的幾筆、最近幾個月、總預算與存錢目標。
// 不列入統計的、轉帳的、別人的都不能算進來。
func TestLetterFigures(t *testing.T) {
	db := testdb.New(t)
	for _, id := range []string{"u", "other"} {
		testdb.User(t, db, id)
	}
	testdb.Exec(t, db, `INSERT INTO accounts (id, user_id, name, initial_balance, currency) VALUES ('bank', 'u', '存款', 1000, 'TWD'), ('trip', 'u', '旅遊', 0, 'TWD'), ('safe', 'u', '預備金', 0, 'TWD')`)
	testdb.Exec(t, db, `INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES ('food', 'u', '飲食', 'expense', '#b86713', ''), ('lunch', 'u', '午餐', 'expense', '#b86713', 'food'), ('shop', 'u', '購物', 'expense', '#8b3368', '')`)
	testdb.Exec(t, db, `INSERT INTO transactions (id, user_id, type, amount, date, category_id, account_id, note, exclude_from_stats, created_at) VALUES
		('n1', 'u', 'expense', 500, '2026-12-16', 'lunch', 'bank', '合菜', 0, 1), ('n2', 'u', 'expense', 300, '2026-12-17', 'food', 'bank', '', 0, 2),
		('n3', 'u', 'expense', 900, '2026-12-18', 'shop', 'bank', '外套', 0, 3), ('n4', 'u', 'expense', 40, '2026-12-22', 'food', 'bank', '茶', 0, 4),
		('n5', 'u', 'income', 5000, '2026-12-20', NULL, 'bank', '獎金', 0, 5),
		('x1', 'u', 'expense', 77777, '2026-12-19', 'shop', 'bank', '不列入統計', 1, 6), ('x2', 'other', 'expense', 88888, '2026-12-19', NULL, NULL, '別人的', 0, 7),
		('m1', 'u', 'transfer_out', 2000, '2026-12-18', NULL, 'bank', '存旅費', 0, 8), ('m2', 'u', 'transfer_in', 2000, '2026-12-18', NULL, 'trip', '存旅費', 0, 9),
		('p1', 'u', 'expense', 2800, '2026-12-10', 'lunch', 'bank', '', 0, 10), ('p2', 'u', 'expense', 100, '2026-12-11', 'shop', 'bank', '', 0, 11),
		('p3', 'u', 'transfer_in', 1000, '2026-12-01', NULL, 'trip', '', 0, 12), ('p4', 'u', 'transfer_in', 500, '2026-12-02', NULL, 'safe', '', 0, 13),
		('y1', 'u', 'transfer_out', 700, '2026-12-22', NULL, 'bank', '挪錢', 0, 19), ('y2', 'u', 'transfer_in', 700, '2026-12-22', NULL, 'safe', '挪錢', 0, 20),
		('o1', 'u', 'income', 9000, '2026-11-05', NULL, 'bank', '', 0, 14), ('o2', 'u', 'expense', 4000, '2026-11-06', 'food', 'bank', '房間', 0, 15),
		('o3', 'u', 'expense', 7000, '2026-10-06', 'food', 'bank', '', 0, 16), ('o4', 'u', 'expense', 6000, '2026-06-30', 'food', 'bank', '', 0, 17), ('o5', 'u', 'expense', 6000, '2026-05-31', 'food', 'bank', '太早了', 0, 18)`)
	testdb.Exec(t, db, `INSERT INTO budgets (id, user_id, category_id, year_month, amount) VALUES ('b', 'u', NULL, '2026-12', 10000), ('c', 'u', 'food', '2026-12', 1), ('d', 'u', NULL, '2026-11', 5000), ('e', 'other', NULL, '2026-12', 3)`)
	testdb.Exec(t, db, `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, created_at, updated_at) VALUES
		('g1', 'u', '日本旅行', 10000, '2027-06-30', '2026-12-01', 'trip', 1, 1), ('g2', 'u', '早就達成', 500, '2027-06-30', '2026-12-01', 'safe', 2, 2),
		('g3', 'u', '還沒開始', 500, '2027-06-30', '2026-12-25', 'safe', 3, 3), ('g4', 'other', '別人的目標', 500, '2027-06-30', '2026-12-01', NULL, 4, 4)`)
	s := open(t, db, map[string]string{"APP_URL": origin})
	build := func(freq string) string {
		t.Helper()
		mail, err := s.service().Build(t.Context(), "u", freq, "Asia/Taipei", statsreport.Reader{Name: "小航", Address: "u@example.test"}, time.UnixMilli(start))
		if err != nil {
			t.Fatal(err)
		}
		return mail.Text
	}
	check := func(freq string, want, never []string) {
		t.Helper()
		text := build(freq)
		for _, w := range want {
			if !strings.Contains(text, w) {
				t.Errorf("%s 沒有「%s」", freq, w)
			}
		}
		for _, w := range append(never, "77,777", "88,888", "別人的", "早就達成", "還沒開始", "太早了") {
			if strings.Contains(text, w) {
				t.Errorf("%s 不該有「%s」", freq, w)
			}
		}
		if t.Failed() {
			t.Log(text)
		}
	}
	check("daily", []string{
		"昨天花了 NT$40", "・茶 −40（飲食）", "【12 月的收支】", "總預算 NT$10,000，支出佔 46%，還有 NT$5,360", // 40+300+500+900+2800+100 = 4640
		"花最多的是飲食 3,640、購物 1,000。", origin + "/finance/transactions",
	}, []string{"日本旅行", "合菜", "挪錢", "700"})
	check("weekly", []string{
		"這 7 天花了 NT$1,740", "↓ 比前 7 天少 NT$1,160（40%）", "結餘 3,260",
		"・飲食 840（佔 48% · 比前 7 天少 1,960）", "・購物 900（佔 52% · 比前 7 天多 800）", "・飲食：比前 7 天少花了 NT$1,960。",
		"・3 天：週六、週日、週一沒有任何支出。", "週五 18 日：900", "週六 19 日：0",
		"・外套 −900（購物 · 12/18（五））", "・合菜 −500（午餐 · 12/16（三））", "・飲食 −300（12/17（四））",
		"・日本旅行 30%：這 7 天前進了 NT$2,000，還差 NT$7,000。", "總預算 NT$10,000", origin + "/finance/reports", origin + "/settings/notifications",
	}, []string{"・茶"})
	check("monthly", []string{
		"11 月留下了 NT$5,000", "↓ 支出比 10 月少 NT$3,000（43%）", "・55%：的收入留了下來", "・第 1 名：最近有紀錄的 3 個月裡，11 月留下的錢最多。",
		"・沒超支：總預算 NT$5,000，最後還剩 NT$1,000。", "花最多的是 11 月 6 日（週五），NT$4,000。", "6月 −6,000", "10月 −7,000", "11月 +5,000", "・房間 −4,000（飲食 · 11/6（五））",
	}, []string{"5月 ", "12 月的收支", "日本旅行"})
}

// 寄出的信附上天空和純文字版，HTML 引用的就是附上的那一張。
func TestLetterCarriesImageAndText(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	schedule(t, db, "d", "u1", "daily")
	s.want("root", "POST", admins+"/d/run-now", "", 200, completed)
	letters := s.sent()
	if len(letters) != 1 || len(letters[0].Attachments) != 1 || letters[0].Text == "" ||
		!strings.Contains(letters[0].HTML, `src="cid:`+letters[0].Attachments[0].ContentID+`"`) {
		t.Errorf("寄出 %.400v", letters)
	}
}
