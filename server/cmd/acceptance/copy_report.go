package main

import (
	"cmp"
	"fmt"
	"slices"
	"strings"
	"sync"
	"time"
)

// report 收集結果。寫進來的文字不能有信箱、名稱、備註或金鑰。
type report struct {
	mu       sync.Mutex
	hide     bool
	partial  bool // 只做到加密資料的檢查
	people   int
	duration time.Duration
	passed   []line
	problems []line
	notes    []string
	before   []string // 升級前要先處理的事
	findings []finding
	counts   map[string]*[2]int // 每個項目的讀取次數，以及完全相同的次數
	order    []string
	shaky    map[string]int
	refused  map[string]map[string]bool // 兩個版本都拒絕的讀取，依狀態碼與名稱
}

type line struct{ topic, text string }

// finding 是一位使用者看到的一個差異。known 有內容時代表是預期的差異。
type finding struct {
	user     int
	ledger   string
	question question
	delta    delta
	known    string
}

func newReport(hide bool) *report {
	return &report{hide: hide, counts: map[string]*[2]int{}, shaky: map[string]int{}, refused: map[string]map[string]bool{}}
}

func (r *report) pass(topic, text string) { r.add(&r.passed, line{topic, text}) }

func (r *report) problem(topic, text string) { r.add(&r.problems, line{topic, text}) }

func (r *report) add(to *[]line, l line) {
	r.mu.Lock()
	defer r.mu.Unlock()
	*to = append(*to, l)
}

// prepare 記下升級前要先處理的事。這不代表 v7 有錯，但沒有處理就升級會出事。
func (r *report) prepare(format string, args ...any) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.before = append(r.before, fmt.Sprintf(format, args...))
}

func (r *report) note(format string, args ...any) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if text := fmt.Sprintf(format, args...); !slices.Contains(r.notes, text) {
		r.notes = append(r.notes, text)
	}
}

func (r *report) count(q question, same bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	c := r.counts[q.section]
	if c == nil {
		c = new([2]int)
		r.counts[q.section] = c
		r.order = append(r.order, q.section)
	}
	c[0]++
	if same {
		c[1]++
	}
}

func (r *report) unstable(q question) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.shaky[q.section]++
}

func (r *report) refuse(q question, status int) {
	r.mu.Lock()
	defer r.mu.Unlock()
	key := fmt.Sprintf("%s：兩個版本都回 %d，沒有比到內容", q.section, status)
	if r.refused[key] == nil {
		r.refused[key] = map[string]bool{}
	}
	r.refused[key][q.label] = true
}

func (r *report) difference(f finding) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.findings = append(r.findings, f)
}

func (r *report) split() (real, known []finding) {
	for _, f := range r.findings {
		if f.known == "" {
			real = append(real, f)
		} else {
			known = append(known, f)
		}
	}
	return real, known
}

func (r *report) failed() bool {
	real, _ := r.split()
	return len(real) > 0 || len(r.problems) > 0
}

// text 產生白話的報告。err 是中途停止的原因。
func (r *report) text(err error) string {
	var b strings.Builder
	say := func(format string, args ...any) { fmt.Fprintf(&b, format+"\n", args...) }
	real, known := r.split()
	say("# 正式資料副本驗收報告\n")
	switch {
	case err != nil:
		say("**結果：沒有完成。** %v\n", err)
	case r.failed():
		say("**結果：不通過，先不要換版。** 有 %d 個問題、%d 個數字或內容和 v6 不同。\n", len(r.problems), len(real))
	case r.partial:
		say("**加密檢查都通過，沒有比較數字。**\n")
	default:
		extra := ""
		if len(known) > 0 {
			extra = fmt.Sprintf("另外有 %d 個預期的差異，列在下面。", len(known))
		}
		say("**結果：通過。** v7 和 v6 對 %d 位使用者的結果相同。%s\n", r.people, extra)
	}
	say("使用者用編號代替，依建立帳號的先後排列，和後台使用者清單依建立時間排序的順序相同。\n")
	if len(r.before) > 0 {
		say("## 升級前要先處理的事（%d 件）\n", len(r.before))
		for _, text := range r.before {
			say("- %s", text)
		}
		say("")
	}
	if len(r.problems) > 0 {
		say("## 要處理的問題\n")
		for _, l := range r.problems {
			say("- **%s**：%s", l.topic, l.text)
		}
		say("")
	}
	if len(real) > 0 {
		say("## 和 v6 不同的地方\n")
		r.list(say, real, false)
	}
	if len(known) > 0 {
		say("## 預期的差異（%d 個，不算錯誤）\n", len(known))
		r.list(say, known, true)
	}
	if len(r.order) > 0 {
		say("## 比較了哪些內容\n")
		say("| 項目 | 讀取次數 | 完全相同 |\n| --- | ---: | ---: |")
		for _, name := range r.order {
			say("| %s | %d | %d |", name, r.counts[name][0], r.counts[name][1])
		}
		say("")
	}
	say("## 通過的檢查\n")
	for _, l := range r.passed {
		say("- %s：%s", l.topic, l.text)
	}
	if len(r.notes) > 0 || len(r.shaky) > 0 || len(r.refused) > 0 {
		say("\n## 沒有檢查到，或需要知道的事\n")
		for _, text := range r.notes {
			say("- %s", text)
		}
		for _, key := range sortedKeys(r.refused, cmp.Compare[string]) {
			labels := sortedKeys(r.refused[key], cmp.Compare[string])
			say("- %s（%s 等 %d 種）", key, labels[0], len(labels))
		}
		for _, name := range r.order {
			if n := r.shaky[name]; n > 0 {
				say("- %s有 %d 個讀取第一次不同、第二次相同，原因是當下的時間不同", name, n)
			}
		}
	}
	if r.duration > 0 {
		say("\n花費 %.0f 秒。", r.duration.Seconds())
	}
	return b.String()
}

const listed = 5 // 同一位使用者的同一個項目最多列出幾個例子

// list 依使用者與項目分組。一筆錯誤的交易會影響很多地方，所以只列出例子與總數。
func (r *report) list(say func(string, ...any), all []finding, known bool) {
	type group struct{ ledger, section, why string }
	users := map[int]map[group][]finding{}
	for _, f := range all {
		g := group{f.ledger, f.question.section, f.known}
		if users[f.user] == nil {
			users[f.user] = map[group][]finding{}
		}
		users[f.user][g] = append(users[f.user][g], f)
	}
	for _, user := range sortedKeys(users, cmp.Compare[int]) {
		say("### 使用者 %d\n", user)
		for _, g := range sortedKeys(users[user], func(a, b group) int {
			return cmp.Or(cmp.Compare(a.ledger, b.ledger), cmp.Compare(a.section, b.section), cmp.Compare(a.why, b.why))
		}) {
			found := users[user][g]
			slices.SortStableFunc(found, func(a, b finding) int {
				return cmp.Or(cmp.Compare(a.question.label, b.question.label), cmp.Compare(a.delta.field, b.delta.field))
			})
			title := g.ledger + "的" + g.section
			if known {
				title += "（" + g.why + "）"
			}
			say("- %s：%d 個", title, len(found))
			for _, f := range found[:min(len(found), listed)] {
				say("  - %s", r.describe(f))
			}
			if len(found) > listed {
				say("  - 其餘 %d 個省略", len(found)-listed)
			}
		}
		say("")
	}
}

func (r *report) describe(f finding) string {
	text := f.question.label
	if f.delta.field != "" {
		text += "，欄位 " + strings.TrimPrefix(f.delta.field, "/")
	}
	text += "：" + f.delta.what
	if f.delta.old != "" || f.delta.new != "" {
		if r.hide && f.delta.what == "數字不同" {
			return text + "（金額已遮住）"
		}
		text += fmt.Sprintf("，v6 是 %s，v7 是 %s", f.delta.old, f.delta.new)
	}
	return text
}

func sortedKeys[K comparable, V any](m map[K]V, order func(a, b K) int) []K {
	keys := make([]K, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	slices.SortFunc(keys, order)
	return keys
}
