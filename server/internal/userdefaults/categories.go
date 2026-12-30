package userdefaults

type category struct{ name, color string }

type parentCategory struct {
	category
	children []category
}

type categoryGroup struct {
	kind    string
	parents []parentCategory
}

// defaultCategories 對應 DEFAULT_EXPENSE_PARENTS、DEFAULT_INCOME_PARENTS 與
// DEFAULT_SUBCATEGORIES。排列順序決定 sort_order，不能調換。
var defaultCategories = []categoryGroup{
	{"expense", []parentCategory{
		{category{"餐飲", "#ef4444"}, []category{{"早餐", "#fca5a5"}, {"午餐", "#f87171"}, {"晚餐", "#dc2626"}, {"飲料", "#fb923c"}, {"點心", "#fdba74"}}},
		{category{"交通", "#f97316"}, []category{{"大眾運輸", "#fdba74"}, {"計程車", "#fb923c"}, {"加油", "#f97316"}, {"停車費", "#ea580c"}, {"高鐵/火車", "#c2410c"}}},
		{category{"購物", "#eab308"}, []category{{"日用品", "#fde047"}, {"服飾", "#facc15"}, {"3C用品", "#eab308"}, {"家電", "#ca8a04"}, {"美妝保養", "#a16207"}}},
		{category{"娛樂", "#8b5cf6"}, []category{{"電影/影音", "#a78bfa"}, {"遊戲", "#8b5cf6"}, {"旅遊", "#7c3aed"}, {"運動健身", "#6d28d9"}, {"訂閱服務", "#5b21b6"}}},
		{category{"居住", "#06b6d4"}, []category{{"房租/房貸", "#22d3ee"}, {"水電費", "#06b6d4"}, {"瓦斯費", "#0891b2"}, {"網路費", "#0e7490"}, {"管理費", "#155e75"}}},
		{category{"醫療", "#ec4899"}, []category{{"掛號費", "#f9a8d4"}, {"藥品", "#f472b6"}, {"保健食品", "#ec4899"}, {"牙科", "#db2777"}, {"健檢", "#be185d"}}},
		{category{"教育", "#3b82f6"}, []category{{"學費", "#93c5fd"}, {"書籍", "#60a5fa"}, {"線上課程", "#3b82f6"}, {"補習費", "#2563eb"}}},
		{category{"其他", "#64748b"}, []category{{"雜支", "#94a3b8"}, {"禮金/紅包", "#64748b"}, {"捐款", "#475569"}, {"罰款", "#334155"}}},
	}},
	{"income", []parentCategory{
		{category{"薪資", "#10b981"}, []category{{"月薪", "#34d399"}, {"加班費", "#10b981"}}},
		{category{"獎金", "#14b8a6"}, []category{{"年終獎金", "#5eead4"}, {"績效獎金", "#2dd4bf"}, {"節日禮金", "#14b8a6"}}},
		{category{"投資", "#6366f1"}, []category{{"股利", "#a5b4fc"}, {"利息", "#818cf8"}, {"資本利得", "#6366f1"}}},
		{category{"兼職", "#f59e0b"}, []category{{"接案", "#fbbf24"}, {"家教", "#f59e0b"}, {"打工", "#d97706"}}},
		{category{"其他", "#71717a"}, []category{{"退稅", "#a1a1aa"}, {"贈與/紅包", "#71717a"}, {"雜項", "#52525b"}}},
	}},
}

// sharedCategories 是共用帳本的預設分類，和個人的分開：每次登入都會替個人帳本補上缺少的預設分類，
// 改動 defaultCategories 會讓所有人突然多出新分類。
//
// 顏色是 shared/design/tokens.json 的分類色，子分類和父分類相同，畫面本來就只看父分類的顏色。
// 名稱要讓 shared/design/categories.json 找得到圖示，常記的幾個也要在 lib/quickCategories.ts 的 COMMON 裡。
var sharedCategories = []categoryGroup{
	{"expense", []parentCategory{
		under("餐飲", "#b86713", "早餐", "午餐", "晚餐", "食材雜貨", "飲料", "點心"),
		under("居住", "#6b7bd4", "房租/房貸", "水電費", "瓦斯費", "網路費", "管理費", "修繕家具"),
		under("購物", "#8b3368", "日用品", "家電", "服飾"),
		under("交通", "#279584", "大眾運輸", "計程車", "加油", "停車費", "高鐵/火車", "保養維修"),
		under("家人", "#885036", "孩子用品", "孩子托育", "學費才藝", "孝親費", "寵物"),
		under("醫療", "#ab73a7", "掛號費", "藥品", "保健食品", "牙科"),
		under("保險與稅", "#718a43", "保險費", "稅金"),
		under("娛樂", "#5e5307", "旅遊", "聚餐", "電影/影音", "訂閱服務"),
		under("其他", "#64748b", "雜支", "禮金/紅包", "捐款"),
	}},
	{"income", []parentCategory{
		under("家用金", "#6b7bd4", "每月家用", "臨時補貼"),
		under("薪資", "#718a43", "月薪", "獎金"),
		under("其他", "#64748b", "補助津貼", "利息", "退款"),
	}},
}

func under(name, color string, children ...string) parentCategory {
	out := parentCategory{category: category{name, color}}
	for _, child := range children {
		out.children = append(out.children, category{child, color})
	}
	return out
}
