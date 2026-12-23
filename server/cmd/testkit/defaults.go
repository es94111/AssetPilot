package main

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/ids"
)

// 這個檔案是 lib/userDefaults.ts 的 createDefaultsForUser 測試替身。
// 正式版由 03 號負責，合併後改成呼叫那一份並刪除這個檔案。
// TestMatchesTestUser 會核對寫入的資料和 Node 相同。

type namedColor struct{ name, color string }

type parentCategory struct {
	namedColor
	children []namedColor
}

var defaultCategories = []struct {
	kind    string
	parents []parentCategory
}{
	{"expense", []parentCategory{
		{namedColor{"餐飲", "#ef4444"}, []namedColor{{"早餐", "#fca5a5"}, {"午餐", "#f87171"}, {"晚餐", "#dc2626"}, {"飲料", "#fb923c"}, {"點心", "#fdba74"}}},
		{namedColor{"交通", "#f97316"}, []namedColor{{"大眾運輸", "#fdba74"}, {"計程車", "#fb923c"}, {"加油", "#f97316"}, {"停車費", "#ea580c"}, {"高鐵/火車", "#c2410c"}}},
		{namedColor{"購物", "#eab308"}, []namedColor{{"日用品", "#fde047"}, {"服飾", "#facc15"}, {"3C用品", "#eab308"}, {"家電", "#ca8a04"}, {"美妝保養", "#a16207"}}},
		{namedColor{"娛樂", "#8b5cf6"}, []namedColor{{"電影/影音", "#a78bfa"}, {"遊戲", "#8b5cf6"}, {"旅遊", "#7c3aed"}, {"運動健身", "#6d28d9"}, {"訂閱服務", "#5b21b6"}}},
		{namedColor{"居住", "#06b6d4"}, []namedColor{{"房租/房貸", "#22d3ee"}, {"水電費", "#06b6d4"}, {"瓦斯費", "#0891b2"}, {"網路費", "#0e7490"}, {"管理費", "#155e75"}}},
		{namedColor{"醫療", "#ec4899"}, []namedColor{{"掛號費", "#f9a8d4"}, {"藥品", "#f472b6"}, {"保健食品", "#ec4899"}, {"牙科", "#db2777"}, {"健檢", "#be185d"}}},
		{namedColor{"教育", "#3b82f6"}, []namedColor{{"學費", "#93c5fd"}, {"書籍", "#60a5fa"}, {"線上課程", "#3b82f6"}, {"補習費", "#2563eb"}}},
		{namedColor{"其他", "#64748b"}, []namedColor{{"雜支", "#94a3b8"}, {"禮金/紅包", "#64748b"}, {"捐款", "#475569"}, {"罰款", "#334155"}}},
	}},
	{"income", []parentCategory{
		{namedColor{"薪資", "#10b981"}, []namedColor{{"月薪", "#34d399"}, {"加班費", "#10b981"}}},
		{namedColor{"獎金", "#14b8a6"}, []namedColor{{"年終獎金", "#5eead4"}, {"績效獎金", "#2dd4bf"}, {"節日禮金", "#14b8a6"}}},
		{namedColor{"投資", "#6366f1"}, []namedColor{{"股利", "#a5b4fc"}, {"利息", "#818cf8"}, {"資本利得", "#6366f1"}}},
		{namedColor{"兼職", "#f59e0b"}, []namedColor{{"接案", "#fbbf24"}, {"家教", "#f59e0b"}, {"打工", "#d97706"}}},
		{namedColor{"其他", "#71717a"}, []namedColor{{"退稅", "#a1a1aa"}, {"贈與/紅包", "#71717a"}, {"雜項", "#52525b"}}},
	}},
}

func createDefaults(ctx context.Context, tx pgx.Tx, user string, now time.Time) error {
	batch := &pgx.Batch{}
	for _, group := range defaultCategories {
		for _, parent := range group.parents {
			insert := func(c namedColor, parentID string) string {
				id := ids.New()
				batch.Queue(`INSERT INTO categories (id, user_id, name, type, color, is_default, sort_order, parent_id) VALUES ($1,$2,$3,$4,$5,1,$6,$7)`,
					id, user, c.name, group.kind, c.color, batch.Len()+1, parentID)
				return id
			}
			id := insert(parent.namedColor, "")
			for _, child := range parent.children {
				insert(child, id)
			}
		}
	}
	ms := now.UnixMilli()
	batch.Queue(`INSERT INTO accounts (id, user_id, name, category, initial_balance, currency, icon, exclude_from_total, linked_bank_id, overseas_fee_rate, account_type, created_at, updated_at)
		VALUES ($1,$2,'現金','cash',0,'TWD','fa-wallet',0,NULL,NULL,'現金',$3,$4)`, ids.New(), user, now.Local().Format(time.DateOnly), ms)
	batch.Queue(`INSERT INTO user_settings (user_id, pinned_currencies, default_currency, updated_at) VALUES ($1,'["TWD"]','TWD',$2) ON CONFLICT DO NOTHING`, user, ms)
	batch.Queue(`INSERT INTO exchange_rate_settings (user_id, auto_update, last_synced_at, updated_at) VALUES ($1,0,0,$2) ON CONFLICT DO NOTHING`, user, ms)
	batch.Queue(`INSERT INTO stock_settings (user_id, fee_rate, fee_discount, fee_min_lot, fee_min_odd, sell_tax_rate_stock, sell_tax_rate_etf, sell_tax_rate_warrant, sell_tax_min, updated_at)
		VALUES ($1,0.001425,1,20,1,0.003,0.001,0.001,1,$2) ON CONFLICT DO NOTHING`, user, ms)
	return tx.SendBatch(ctx, batch).Close()
}
