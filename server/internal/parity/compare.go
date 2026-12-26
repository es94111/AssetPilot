package parity

import (
	"bytes"
	"cmp"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"fmt"
	"maps"
	"reflect"
	"slices"
	"strconv"
	"strings"

	"github.com/cockroachdb/apd/v3"

	"github.com/es94111/AssetPilot/server/internal/station"
)

// Run 回傳所有差異；空的代表完全相同。訊息只有操作、欄位與型別，可以直接印出。
func Run(node, goSide *Side, cases []Case) ([]string, error) {
	var diffs []string
	overhead, err := strconv.Atoi(cmp.Or(node.Inputs["duplicateNotNullBytes"], "0"))
	if err != nil || overhead < 0 {
		return nil, fmt.Errorf("invalid duplicate NOT NULL size")
	}
	archives := archiveLengths{duplicateSQL: overhead}
	leftName, rightName := cmp.Or(node.Name, "Node"), cmp.Or(goSide.Name, "Go")
	for i, c := range cases {
		a, err := node.step(i, c)
		if err != nil {
			return diffs, fmt.Errorf("%s：%w", leftName, err)
		}
		b, err := goSide.step(i, c)
		if err != nil {
			return diffs, fmt.Errorf("%s：%w", rightName, err)
		}
		if c.Issued != "" && a.issued == b.issued {
			return diffs, fmt.Errorf("%s：兩個測試站產生了相同憑證", c.Name)
		}
		report := func(text string) {
			diffs = append(diffs, fmt.Sprintf("[%s] %s %s%s %s", c.Name, c.Method, c.Path, handler(b.route), text))
		}
		if a.status != b.status {
			report(fmt.Sprintf("狀態碼：%s=%d %s=%d", leftName, a.status, rightName, b.status))
		}
		for _, h := range compared {
			if x, y := a.header.Values(h), b.header.Values(h); !slices.Equal(x, y) {
				report(contrastHeader(h, leftName, x, rightName, y))
			}
		}
		left, leftOK := cookies(a.header)
		right, rightOK := cookies(b.header)
		if !leftOK || !rightOK {
			return diffs, fmt.Errorf("%s：Set-Cookie 格式錯誤", c.Name)
		}
		if !slices.Equal(left, right) {
			report(fmt.Sprintf("Set-Cookie（名稱、有沒有值、屬性）：%s=%v %s=%v", leftName, left, rightName, right))
		}
		x, y := reveal(a.body, node.vars), reveal(b.body, goSide.vars)
		if c.Method == "POST" && c.Path == "/api/mcp" && b.route == "mcp POST /api/mcp" {
			x = []byte(MCPVersion(MCPToolStream(string(x)), mcpVersionIn(string(y))))
		}
		if overhead > 0 && c.Issued == "apb" && b.route == "admin POST /api/database/export" {
			if !archives.export(string(x), string(y)) {
				report("備份的長度或傳輸格式和預期不同")
			}
			continue
		}
		var va, vb any
		leftErr, rightErr := json.Unmarshal(x, &va, ExactNumbers), json.Unmarshal(y, &vb, ExactNumbers)
		if leftErr != nil || rightErr != nil {
			if !bytes.Equal(x, y) {
				kind := func(err error, n int) string {
					if err == nil {
						return fmt.Sprintf("JSON（%d 位元組）", n)
					}
					return fmt.Sprintf("非 JSON 內容（%d 位元組）", n)
				}
				report(fmt.Sprintf("內容：%s=%s %s=%s", leftName, kind(leftErr, len(x)), rightName, kind(rightErr, len(y))))
			}
			continue
		}
		if overhead > 0 && a.status == 200 && b.route == "admin POST /api/database/mega-s4" {
			size := func(raw any) int {
				obj, _ := raw.(map[string]any)
				v, _ := obj["byteSize"].(jsontext.Value)
				n, _ := strconv.Atoi(string(v))
				return n
			}
			if archives.mega(size(va), size(vb)) {
				// 已逐位元組核對長度差，其他欄位仍照常比較。
				va.(map[string]any)["byteSize"] = vb.(map[string]any)["byteSize"]
			} else {
				report("上傳備份的長度和預期不同")
			}
		}
		var compare func(field string, x, y any)
		compare = func(field string, x, y any) {
			before, _ := x.(string)
			after, _ := y.(string)
			if slices.Contains(c.Messages, field) && before != "" && after != "" {
				return
			}
			if x == (missing{}) && slices.ContainsFunc(c.Added, func(p string) bool { return matches(p, field) }) {
				return
			}
			// 結尾是 /+ 的清單，Go 可以在最後多放幾筆，原本的幾筆照樣比對。
			if old, ok := x.([]any); ok && slices.Contains(c.Added, field+"/+") {
				if now, ok := y.([]any); ok && len(now) > len(old) {
					walk(field, old, now[:len(old)], compare)
					return
				}
			}
			_, wasNumber := x.(jsontext.Value)
			_, isNumber := y.(jsontext.Value)
			if wasNumber && isNumber && slices.ContainsFunc(c.Changed, func(p string) bool { return matches(p, field) }) {
				return
			}
			report(fmt.Sprintf("欄位 %s：%s", cmp.Or(field, "（整份內容）"), contrast(leftName, x, rightName, y)))
		}
		walk("", va, vb, compare)
	}
	return diffs, nil
}

func (s *Side) step(i int, c Case) (result, error) {
	if s.Mark != nil {
		if err := s.Mark(i); err != nil {
			return result{}, fmt.Errorf("%s：無法記錄請求順序: %w", c.Name, err)
		}
	}
	return s.send(c)
}

// handler 在訊息裡註明回應由誰產生，轉送的請求出現差異時才不會找錯地方。
func handler(route string) string {
	switch route {
	case "":
		return ""
	case station.Forwarded:
		return "（轉送給 Next.js）"
	}
	group, _, _ := strings.Cut(route, " ")
	return "（Go 的 " + group + " 群組處理）"
}

// reveal 把各自的 ID 換回變數名，兩邊才能比。
func reveal(b []byte, vars map[string]string) []byte {
	for k, v := range vars {
		if len(v) >= 8 {
			b = bytes.ReplaceAll(b, []byte(v), []byte("{{"+k+"}}"))
		}
	}
	return b
}

type missing struct{}

// matches 判斷欄位路徑符不符合 pattern，pattern 裡的 * 是清單的任何一個位置。
func matches(pattern, field string) bool {
	want, got := strings.Split(pattern, "/"), strings.Split(field, "/")
	return slices.EqualFunc(want, got, func(p, f string) bool {
		_, err := strconv.ParseUint(f, 10, 32)
		return p == f || p == "*" && err == nil
	})
}

// walk 逐欄比較，會分辨「null」與「沒有這個欄位」、"1" 與 1。
func walk(p string, a, b any, diff func(string, any, any)) {
	switch x := a.(type) {
	case jsontext.Value:
		if y, ok := b.(jsontext.Value); ok && !bytes.Equal(x, y) {
			// Different spellings such as 1.00 and 1e0 can represent the same amount.
			left, _, leftErr := apd.NewFromString(string(x))
			right, _, rightErr := apd.NewFromString(string(y))
			if leftErr == nil && rightErr == nil && left.Cmp(right) == 0 {
				return
			}
		}
	case map[string]any:
		if y, ok := b.(map[string]any); ok {
			keys := maps.Clone(x)
			maps.Copy(keys, y)
			for _, k := range slices.Sorted(maps.Keys(keys)) {
				xv, xok := x[k]
				yv, yok := y[k]
				if !xok {
					diff(p+"/"+escape(k), missing{}, yv)
				} else if !yok {
					diff(p+"/"+escape(k), xv, missing{})
				} else if !feeDelay(x, y, k) && !laterVersion(x, y, k) {
					walk(p+"/"+escape(k), xv, yv, diff)
				}
			}
			return
		}
	case []any:
		if y, ok := b.([]any); ok {
			if len(x) != len(y) {
				diff(p, x, y)
				return
			}
			for i := range x {
				walk(fmt.Sprintf("%s/%d", p, i), x[i], y[i], diff)
			}
			return
		}
	}
	if !reflect.DeepEqual(a, b) {
		diff(p, a, b)
	}
}

// 比對時的時鐘固定不動，所以只放行下面兩種時間差，其他都算差異。

// feeDelay 放行 Go 的手續費比主交易晚一毫秒，清單的順序才不會隨機（見 transactions.InsertIncomeExpense）。
// Node 的兩筆會相同。資料庫的部分在 go-station.mjs 的 settleFees。
func feeDelay(node, goSide map[string]any, field string) bool {
	return slices.Contains([]string{"createdAt", "updatedAt", "created_at", "updated_at"}, field) &&
		node["isFxFee"] == true && goSide["isFxFee"] == true && delay(node, goSide, field) == 1
}

// maxVersions 是一份劇本裡同一列最多修改幾次。
const maxVersions = 50

// laterVersion 放行 Go 的版本比 Node 多前進幾毫秒。同一毫秒內再改一次，Go 的版本會加 1，Node 有些地方不變
// （見 httpapi.NextVersion）。資料庫的部分在 go-station.mjs 的 settleVersions。
func laterVersion(node, goSide map[string]any, field string) bool {
	ms := delay(node, goSide, field)
	return slices.Contains([]string{"updatedAt", "updated_at", "serverUpdatedAt"}, field) && ms > 0 && ms <= maxVersions
}

// delay 是 Go 比 Node 晚幾毫秒，不是整數時回傳 0。
func delay(node, goSide map[string]any, field string) int64 {
	x, _ := node[field].(jsontext.Value)
	y, _ := goSide[field].(jsontext.Value)
	before, err1 := strconv.ParseInt(string(x), 10, 64)
	after, err2 := strconv.ParseInt(string(y), 10, 64)
	if err1 != nil || err2 != nil {
		return 0
	}
	return after - before
}
