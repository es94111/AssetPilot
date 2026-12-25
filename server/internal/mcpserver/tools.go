package mcpserver

import (
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"slices"

	"github.com/es94111/AssetPilot/server/internal/mcpauth"
)

// permission 是使用工具需要的權限。唯讀工具不需要額外開啟。
type permission int

const (
	canRead       permission = iota
	canCreate                // 「允許新增資料」
	canUpdateNote            // 「允許更新備註」
)

// allows 每次執行工具前都要檢查，不能只靠清單沒有列出來。
func (p permission) allows(who *mcpauth.Credential) bool {
	switch p {
	case canRead:
		return true
	case canCreate:
		return who.AllowCreate
	case canUpdateNote:
		return who.AllowUpdateNote
	}
	return false
}

// tool 是一個工具。AI 工具靠這些文字決定何時使用、怎麼填參數，修改前先看套件註解。
type tool struct {
	name        string
	title       string
	description string
	invoking    string // 執行中與完成時，ChatGPT 顯示的文字
	invoked     string
	needs       permission
	params      []param
	run         func(*caller, context.Context, arguments) (outcome, error)
}

// resource 是寫入工具在帳本稽核裡的對象種類。
func (t *tool) resource() string {
	if t.name == "create_credit_card_repayment" {
		return "credit_card_repayments"
	}
	return "transactions"
}

// param 是工具的一個參數。
type param struct {
	name        string
	kind        kind
	description string
	required    bool
	enum        []string // 只用於 text
}

type kind int

const (
	text kind = iota
	integer
	number
	flag
	amount // 數字或文字
)

var (
	ledgerParam = param{name: "ledgerId", description: "帳本 id；省略時使用你的個人帳本。可用 list_ledgers 取得可存取的帳本清單"}
	paging      = []param{
		{name: "page", kind: integer, description: "頁碼，從 1 起算，預設 1"},
		{name: "pageSize", kind: integer, description: "單頁筆數，預設 20，上限 200"},
	}
	ledgerAndPaging = append([]param{ledgerParam}, paging...)
	idempotencyKey  = param{name: "idempotencyKey", description: "冪等鍵；同一憑證在同一帳本 24 小時內以相同值重複呼叫，回傳先前建立結果，不重複建立"}
)

func params(lists ...any) []param {
	var out []param
	for _, l := range lists {
		switch x := l.(type) {
		case param:
			out = append(out, x)
		case []param:
			out = append(out, x...)
		}
	}
	return out
}

// catalog 的順序就是 tools/list 的順序。
var catalog = []*tool{
	{
		name: "list_ledgers", title: "查詢可存取帳本", invoking: "正在查詢帳本…", invoked: "帳本清單已載入",
		description: "列出你目前仍是成員的帳本（個人帳本與已接受邀請的共享帳本），含你在各帳本的角色；其他工具可用回傳的 ledgerId 明確指定要操作的帳本。",
		run:         (*caller).listLedgers,
	},
	{
		name: "list_transactions", title: "查詢交易明細", invoking: "正在查詢交易…", invoked: "交易明細已載入",
		description: "查詢一般收支交易明細（分頁），對應既有交易列表頁",
		params: params(
			param{name: "dateFrom"}, param{name: "dateTo"},
			param{name: "type", enum: []string{"income", "expense", "transfer_in", "transfer_out"}},
			param{name: "categoryId"}, param{name: "accountId"}, param{name: "keyword"}, param{name: "excludeTransfer", kind: flag}, ledgerAndPaging,
		),
		run: (*caller).listTransactions,
	},
	{
		name: "get_transactions_summary", title: "彙整收支", invoking: "正在彙整收支…", invoked: "收支彙總已完成",
		description: "查詢指定期間的收支彙總（依分類彙總、每日/每月彙總、總計），不受筆數上限",
		params:      params(param{name: "type", enum: []string{"income", "expense"}}, param{name: "from"}, param{name: "to"}, ledgerParam),
		run:         (*caller).summarize,
	},
	{
		name: "list_accounts", title: "查詢帳戶", invoking: "正在查詢帳戶…", invoked: "帳戶清單已載入",
		description: "查詢帳戶清單，含幣別和初始餘額 initialBalance，不含目前餘額。", params: ledgerAndPaging, run: (*caller).listAccounts,
	},
	{
		name: "list_categories", title: "查詢收支分類", invoking: "正在查詢分類…", invoked: "分類清單已載入",
		description: "查詢收支分類清單（含階層 parentId）", params: ledgerAndPaging, run: (*caller).listCategories,
	},
	{
		name: "list_budgets", title: "查詢預算", invoking: "正在查詢預算…", invoked: "預算資料已載入",
		description: "查詢預算設定與期間內執行狀況", params: params(param{name: "yearMonth"}, ledgerAndPaging), run: (*caller).listBudgets,
	},
	{
		name: "list_recurring", title: "查詢固定收支", invoking: "正在查詢固定收支…", invoked: "固定收支已載入",
		description: "查詢固定收支排程清單", params: ledgerAndPaging, run: (*caller).listRecurring,
	},
	{
		name: "list_stock_holdings", title: "查詢股票持股", invoking: "正在查詢股票持股…", invoked: "股票持股已載入",
		description: "查詢目前股票持股（股數/均價/現價/未實現損益/幣別）", params: params(ledgerParam), run: (*caller).listHoldings,
	},
	{
		name: "list_stock_transactions", title: "查詢股票交易", invoking: "正在查詢股票交易…", invoked: "股票交易已載入",
		description: "查詢股票買賣交易明細（分頁）",
		params: params(param{name: "stockId"}, param{name: "dateFrom"}, param{name: "dateTo"},
			param{name: "type", enum: []string{"buy", "sell"}}, ledgerAndPaging),
		run: (*caller).listStockTransactions,
	},
	{
		name: "list_stock_dividends", title: "查詢股票股利", invoking: "正在查詢股票股利…", invoked: "股票股利已載入",
		description: "查詢股利發放紀錄（分頁）",
		params:      params(param{name: "stockId"}, param{name: "dateFrom"}, param{name: "dateTo"}, ledgerAndPaging), run: (*caller).listDividends,
	},
	{
		name: "list_stock_recurring", title: "查詢股票定期定額", invoking: "正在查詢定期定額…", invoked: "定期定額已載入",
		description: "查詢股票定期定額排程清單", params: ledgerAndPaging, run: (*caller).listStockRecurring,
	},
	{
		name: "get_stock_realized_pl", title: "查詢股票已實現損益", invoking: "正在計算已實現損益…", invoked: "已實現損益已載入",
		description: "查詢已實現損益（逐筆明細分頁，彙總總計不受限）",
		params:      params(param{name: "dateFrom"}, param{name: "dateTo"}, param{name: "stockId"}, ledgerAndPaging), run: (*caller).realized,
	},
	{
		name: "get_credit_card_repayment_preview", title: "信用卡還款分配試算", invoking: "正在試算還款分配…", invoked: "試算結果已完成",
		description: "在送出信用卡還款前，依指定付款帳戶與總金額試算各卡的分配結果與還款後預估餘額；本工具不建立任何紀錄。",
		params: params(
			param{name: "fromAccountId", required: true, description: "付款帳戶 id（須為本人所有，且不可為信用卡帳戶）"},
			param{name: "totalAmount", kind: amount, required: true, description: "欲試算的總金額，須為大於 0 的整數（以付款帳戶幣別計）"},
			ledgerParam,
		),
		run: (*caller).previewRepayment,
	},
	{
		name: "list_credit_card_repayments", title: "查詢信用卡還款紀錄", invoking: "正在查詢還款紀錄…", invoked: "還款紀錄已載入",
		description: "查詢過去已建立的信用卡總金額還款紀錄（分頁、可依日期篩選），包含每筆的付款帳戶、日期、總金額與各卡實際分配明細；若該筆還款事後被刪除或修改，會明確標示「已與現況不符」。",
		params: params(
			param{name: "dateFrom", description: "起始日期 YYYY-MM-DD（含當日），依還款日期篩選"},
			param{name: "dateTo", description: "結束日期 YYYY-MM-DD（含當日），依還款日期篩選"}, ledgerAndPaging,
		),
		run: (*caller).listRepayments,
	},
	{
		name: "create_transaction", title: "新增交易", invoking: "正在新增交易…", invoked: "交易已新增", needs: canCreate,
		description: "新增一筆交易，必填 type 和 amount。收入或支出有多個帳戶時須指定 accountId。轉帳須指定不同且同幣別的 fromAccountId 和 toAccountId。不能修改或刪除既有交易。",
		params: params(
			param{name: "type", description: "交易類型：'income'（收入）｜'expense'（支出）｜'transfer'（轉帳）"},
			param{name: "amount", kind: amount, description: "交易金額，必須大於 0（以 currency 欄位所指定的幣別計）"},
			param{name: "currency", description: "ISO 4217 幣別碼，預設 'TWD'"},
			param{name: "fxRate", kind: number, description: "手動指定匯率；未提供時自動查匯率；type=transfer 時忽略"},
			param{name: "date", description: "交易日期 YYYY-MM-DD；未提供時為使用者所屬時區的今天"},
			param{name: "categoryId", description: "分類 id，要用子分類，不能用父分類（僅 income/expense 有意義；找不到本人所屬分類時視為未分類，不拒絕建立）"},
			param{name: "accountId", description: "帳戶 id（income/expense 用；使用者僅一個帳戶時可省略，自動代入）"},
			param{name: "fromAccountId", description: "轉出帳戶 id（type=transfer 時必填，須為本人所有）"},
			param{name: "toAccountId", description: "轉入帳戶 id（type=transfer 時必填，須為本人所有，不可與 fromAccountId 相同）"},
			param{name: "note", description: "備註全文；會存入交易本身，但不會寫入稽核日誌"},
			idempotencyKey, ledgerParam,
		),
		run: (*caller).createTransaction,
	},
	{
		name: "create_credit_card_repayment", title: "信用卡總金額還款", invoking: "正在送出信用卡還款…", invoked: "信用卡還款已完成", needs: canCreate,
		description: "以一個總金額代使用者送出信用卡還款，視同使用者本人在網頁版或行動 App 操作；系統會依各卡目前欠款自動等比例分配，無需逐張提供金額。",
		params: params(
			param{name: "fromAccountId", required: true, description: "付款帳戶 id（須為本人所有，且不可為信用卡帳戶，可由 list_accounts 取得）"},
			param{name: "totalAmount", kind: amount, required: true, description: "本次還款總金額，須為大於 0 的整數（以付款帳戶幣別計）"},
			param{name: "date", description: "還款日期 YYYY-MM-DD；未提供時為使用者所屬時區的今天"},
			idempotencyKey, ledgerParam,
		),
		run: (*caller).repay,
	},
	{
		name: "update_transaction_note", title: "更新交易備註", invoking: "正在更新備註…", invoked: "備註已更新", needs: canUpdateNote,
		description: "更新一筆既有交易紀錄的備註文字，視同使用者本人手動編輯備註；僅能修改備註，無法變更日期、類型、分類、金額、帳戶，也無法刪除任何資料。",
		params: params(
			param{name: "transactionId", required: true, description: "要更新備註的交易 id（須為本人名下既有交易，可由 list_transactions 取得）"},
			param{name: "note", required: true, description: "新的備註全文；空字串代表清空備註；長度上限 200 字"}, ledgerParam,
		),
		run: (*caller).updateNote,
	},
	{
		name: "list_tags", title: "查詢標籤", invoking: "正在查詢標籤…", invoked: "標籤清單已載入",
		description: "查詢帳本的交易標籤，含 id、名稱、顏色、啟用狀態及使用筆數 usageCount。", params: ledgerAndPaging, run: (*caller).listTags,
	},
	{
		name: "list_goals", title: "查詢儲蓄目標", invoking: "正在查詢儲蓄目標…", invoked: "儲蓄目標已載入",
		description: "查詢儲蓄目標與進度，含目標日期、已存金額、尚缺金額及預計達成日。金額以新台幣計。", params: ledgerAndPaging, run: (*caller).listGoals,
	},
	{
		name: "list_repayment_plans", title: "查詢還款計畫", invoking: "正在查詢還款計畫…", invoked: "還款計畫已載入",
		description: "依還款計畫試算每月應繳、剩餘本金、期數及下次到期日。這是排程估算，實際信用卡還款請用 list_credit_card_repayments。", params: ledgerAndPaging, run: (*caller).listRepaymentPlans,
	},
}

// check 檢查參數，回傳只留下已知參數的結果。多送的參數不算錯，直接忽略。
func (t *tool) check(raw any) (arguments, []issue) {
	given, _ := raw.(map[string]any) // 沒有 arguments 時當成空物件
	out := arguments{}
	var issues []issue
	for _, p := range t.params {
		v := at(given, p.name)
		if v == (undefined{}) && !p.required {
			continue
		}
		issues = append(issues, p.rule()(v, []any{p.name})...)
		out[p.name] = v
	}
	return out, issues
}

func (p param) rule() check {
	switch {
	case p.enum != nil:
		return oneOf(p.enum...)
	case p.kind == integer:
		return positiveInteger
	case p.kind == number:
		return aNumber
	case p.kind == flag:
		return aBoolean
	case p.kind == amount:
		return numberOrString
	}
	return aString
}

// property 是一個參數的 JSON Schema。Zod 對可以省略的參數把說明放在最前面，
// 其餘放在型別後面。順序沒有意義，但有些 AI 工具會比對整份內容有沒有變動。
type property struct {
	Before  string   `json:"description,omitzero"`
	Type    any      `json:"type"`
	Enum    []string `json:"enum,omitzero"`
	Minimum int      `json:"minimum,omitzero"`
	Maximum int64    `json:"maximum,omitzero"`
}

type describedLast struct {
	Type  any    `json:"type"`
	After string `json:"description"`
}

func (p param) schema() any {
	switch {
	case p.kind == amount:
		return property{Before: p.description, Type: []string{"number", "string"}}
	case p.required:
		return describedLast{"string", p.description}
	case p.kind == integer:
		return property{Before: p.description, Type: "integer", Minimum: 1, Maximum: maxSafeInteger}
	case p.kind == number:
		return property{Before: p.description, Type: "number"}
	case p.kind == flag:
		return property{Before: p.description, Type: "boolean"}
	}
	return property{Before: p.description, Type: "string", Enum: p.enum}
}

// properties 依宣告的順序輸出。
type properties []param

func (list properties) MarshalJSONTo(enc *jsontext.Encoder) error {
	if err := enc.WriteToken(jsontext.BeginObject); err != nil {
		return err
	}
	for _, p := range list {
		if err := enc.WriteToken(jsontext.String(p.name)); err != nil {
			return err
		}
		if err := json.MarshalEncode(enc, p.schema()); err != nil {
			return err
		}
	}
	return enc.WriteToken(jsontext.EndObject)
}

type inputSchema struct {
	Schema     string     `json:"$schema"`
	Type       string     `json:"type"`
	Properties properties `json:"properties"`
	Required   []string   `json:"required,omitempty"`
}

func (t *tool) inputSchema() inputSchema {
	s := inputSchema{Schema: "http://json-schema.org/draft-07/schema#", Type: "object", Properties: t.params}
	// 新交易確實必填這兩欄。執行時仍由 parseEntry 檢查，讓舊版用戶端
	// 只帶冪等鍵重送時能在檢查前讀回先前的結果。
	if t.name == "create_transaction" {
		s.Required = []string{"type", "amount"}
	}
	for _, p := range t.params {
		if p.required {
			s.Required = append(s.Required, p.name)
		}
	}
	return s
}

// annotations 說明工具會不會改動資料。更新備註會蓋掉舊的內容，所以標成 destructive。
type annotations struct {
	ReadOnly    bool  `json:"readOnlyHint"`
	Destructive bool  `json:"destructiveHint"`
	Idempotent  *bool `json:"idempotentHint,omitzero"`
	OpenWorld   bool  `json:"openWorldHint"`
}

type securityScheme struct {
	Type   string   `json:"type"`
	Scopes []string `json:"scopes"`
}

type execution struct {
	TaskSupport string `json:"taskSupport"`
}

type toolMeta struct {
	Security []securityScheme `json:"securitySchemes"`
	Invoking string           `json:"openai/toolInvocation/invoking"`
	Invoked  string           `json:"openai/toolInvocation/invoked"`
}

// descriptor 是 tools/list 裡的一個工具。
//
// securitySchemes 是 OpenAI 的擴充欄位，不在 MCP 規格裡，要同時放在最外層與 _meta，
// 對應 addOpenAiToolSecuritySchemes。
type descriptor struct {
	Name        string           `json:"name"`
	Title       string           `json:"title"`
	Description string           `json:"description"`
	InputSchema inputSchema      `json:"inputSchema"`
	Annotations annotations      `json:"annotations"`
	Execution   execution        `json:"execution"`
	Meta        toolMeta         `json:"_meta"`
	Security    []securityScheme `json:"securitySchemes"`
}

func (t *tool) descriptor() descriptor {
	security := []securityScheme{{"oauth2", []string{mcpauth.OAuthScope}}}
	d := descriptor{
		t.name, t.title, t.description, t.inputSchema(), annotations{ReadOnly: t.needs == canRead}, execution{"forbidden"},
		toolMeta{security, t.invoking, t.invoked}, security,
	}
	if t.needs == canUpdateNote {
		d.Annotations.Destructive, d.Annotations.Idempotent = true, new(true)
	}
	return d
}

// 清單與直接呼叫工具共用同一個檢查。
func (t *tool) permitted(who *mcpauth.Credential) bool {
	return t.needs.allows(who) && (t.needs != canRead || who.ReadTools == nil || slices.Contains(*who.ReadTools, t.name))
}

func visible(who *mcpauth.Credential) []*tool {
	var out []*tool
	for _, t := range catalog {
		if t.permitted(who) {
			out = append(out, t)
		}
	}
	return out
}
