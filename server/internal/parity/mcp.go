package parity

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"strings"
)

// NodeMCPVersion 是 Node 寫死的版號。Go 改成和 AssetPilot 相同。
const NodeMCPVersion = "1.0.0"

const mcpServerInfo = `"serverInfo":{"name":"assetpilot-mcp","version":`

// MCPVersion 把 Node 的 initialize 回應換成 version。
func MCPVersion(node, version string) string {
	return strings.ReplaceAll(node, mcpServerInfo+`"`+NodeMCPVersion+`"`, mcpServerInfo+`"`+version+`"`)
}

// mcpVersionIn 取出 Go 回應裡的版號，沒有時是空字串。數值對不對由 mcpserver 的 TestVersionFollowsRelease 確認。
func mcpVersionIn(stream string) string {
	_, rest, _ := strings.Cut(stream, mcpServerInfo+`"`)
	version, _, _ := strings.Cut(rest, `"`)
	return version
}

// MCPToolStream 只替 Node 的 tools/list 補上 PARITY.md 記載的差異。
// 只改預期值，Go 的回應仍然要逐位元組相同，包括批次裡其他事件、權限與欄位順序。
func MCPToolStream(node string) string {
	const prefix = `data: {"result":{"tools":`
	if !strings.Contains(node, prefix) {
		return node
	}
	lines := strings.Split(node, "\n")
	for i, line := range lines {
		body, ok := strings.CutPrefix(line, prefix)
		if !ok {
			continue
		}
		const end = `},"jsonrpc":`
		raw, tail, found := strings.Cut(body, end)
		var tools []jsontext.Value
		if !found || json.Unmarshal([]byte(raw), &tools) != nil {
			continue
		}
		var extra []string
		for _, value := range tools {
			old := string(value)
			switch {
			case strings.HasPrefix(old, `{"name":"list_accounts",`):
				const description = "查詢帳戶清單（含餘額、幣別）"
				raw = strings.Replace(raw, description, "查詢帳戶清單，含幣別和初始餘額 initialBalance，不含目前餘額。", 1)
				// 新工具與舊版 list_accounts 的權限、分頁、參數及執行方式完全相同。
				for _, tool := range []struct{ name, title, desc, invoking, invoked string }{
					{"list_tags", "查詢標籤", "查詢帳本的交易標籤，含 id、名稱、顏色、啟用狀態及使用筆數 usageCount。", "正在查詢標籤…", "標籤清單已載入"},
					{"list_goals", "查詢儲蓄目標", "查詢儲蓄目標與進度，含目標日期、已存金額、尚缺金額及預計達成日。金額以新台幣計。", "正在查詢儲蓄目標…", "儲蓄目標已載入"},
					{"list_repayment_plans", "查詢還款計畫", "依還款計畫試算每月應繳、剩餘本金、期數及下次到期日。這是排程估算，實際信用卡還款請用 list_credit_card_repayments。", "正在查詢還款計畫…", "還款計畫已載入"},
				} {
					extra = append(extra, strings.NewReplacer("list_accounts", tool.name, description, tool.desc,
						"查詢帳戶", tool.title, "正在查詢帳戶…", tool.invoking, "帳戶清單已載入", tool.invoked).Replace(old))
				}
			case strings.HasPrefix(old, `{"name":"create_transaction",`):
				next := strings.Replace(old, "新增一筆一般交易紀錄（收入、支出或轉帳），視同使用者本人手動建立；僅能新增，無法修改或刪除既有資料。",
					"新增一筆交易，必填 type 和 amount。收入或支出有多個帳戶時須指定 accountId。轉帳須指定不同且同幣別的 fromAccountId 和 toAccountId。不能修改或刪除既有交易。", 1)
				next = strings.Replace(next, `}},"annotations":`, `},"required":["type","amount"]},"annotations":`, 1)
				raw = strings.Replace(raw, old, next, 1)
			}
		}
		if len(extra) == 3 {
			lines[i] = prefix + strings.TrimSuffix(raw, "]") + "," + strings.Join(extra, ",") + "]" + end + tail
		}
	}
	return strings.Join(lines, "\n")
}
