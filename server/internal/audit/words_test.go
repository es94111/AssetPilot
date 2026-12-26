package audit

import (
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// 後台的操作紀錄和登入紀錄把伺服器寫下的代號換成白話。這裡從伺服器的程式找出全部會寫的代號，
// 網頁或 App 少了任何一個說法就失敗，不必等到有人看到代號才發現。

// folder 是一個資料夾裡的程式，不含測試。
type folder struct {
	path  string
	files []*ast.File
}

type sources struct {
	fset    *token.FileSet
	folders []folder
}

func readSources(t *testing.T) *sources {
	t.Helper()
	s := &sources{fset: token.NewFileSet()}
	err := filepath.WalkDir("..", func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		file, err := parser.ParseFile(s.fset, path, nil, parser.SkipObjectResolution)
		if err != nil {
			return err
		}
		dir := filepath.Dir(path)
		if n := len(s.folders); n == 0 || s.folders[n-1].path != dir {
			if i := slices.IndexFunc(s.folders, func(f folder) bool { return f.path == dir }); i >= 0 {
				s.folders[i].files = append(s.folders[i].files, file)
				return nil
			}
			s.folders = append(s.folders, folder{path: dir})
		}
		s.folders[len(s.folders)-1].files = append(s.folders[len(s.folders)-1].files, file)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func (f folder) inspect(visit func(ast.Node)) {
	for _, file := range f.files {
		ast.Inspect(file, func(n ast.Node) bool { visit(n); return true })
	}
}

// function 是有名字的函式：一般函式、方法，或存進變數的函式。
type function struct {
	name string
	kind *ast.FuncType
	node ast.Node
}

func (f folder) functions() (out []function) {
	f.inspect(func(n ast.Node) {
		switch n := n.(type) {
		case *ast.FuncDecl:
			out = append(out, function{n.Name.Name, n.Type, n})
		case *ast.AssignStmt:
			for i, value := range n.Rhs {
				if lit, ok := value.(*ast.FuncLit); ok && len(n.Lhs) == len(n.Rhs) {
					if name, ok := n.Lhs[i].(*ast.Ident); ok {
						out = append(out, function{name.Name, lit.Type, lit})
					}
				}
			}
		}
	})
	return out
}

// param 是名稱在參數裡的位置，沒有時是 -1。
func param(kind *ast.FuncType, name string) int {
	at := 0
	for _, field := range kind.Params.List {
		for _, id := range field.Names {
			if id.Name == name {
				return at
			}
			at++
		}
	}
	return -1
}

func called(call *ast.CallExpr) string {
	switch fun := call.Fun.(type) {
	case *ast.Ident:
		return fun.Name
	case *ast.SelectorExpr:
		return fun.Sel.Name
	}
	return ""
}

// texts 回答一段程式可能是哪些文字：直接寫的文字、常數、變數、參數（看每個呼叫的地方給了什麼），
// 或結構的欄位（看每個建立的地方放了什麼）。看不出來就是錯誤，不能默默漏掉。
func (s *sources) texts(f folder, e ast.Expr, depth int) ([]string, error) {
	unknown := fmt.Errorf("%s：看不出會寫下什麼代號，請改寫或讓這個測試看得懂", s.fset.Position(e.Pos()))
	if depth > 8 {
		return nil, unknown
	}
	all := func(list []ast.Expr) (out []string, err error) {
		for _, item := range list {
			got, err := s.texts(f, item, depth+1)
			if err != nil {
				return nil, err
			}
			out = append(out, got...)
		}
		return out, nil
	}
	switch e := e.(type) {
	case *ast.BasicLit:
		text, err := strconv.Unquote(e.Value)
		return []string{text}, err
	case *ast.ParenExpr:
		return s.texts(f, e.X, depth+1)
	case *ast.IndexExpr: // 只用在前面有固定文字的，例如 "integrity_" + reasons[0]
		return []string{"*"}, nil
	case *ast.BinaryExpr:
		left, err := s.texts(f, e.X, depth+1)
		if err != nil {
			return nil, err
		}
		right, err := s.texts(f, e.Y, depth+1)
		var out []string
		for _, a := range left {
			for _, b := range right {
				out = append(out, a+b)
			}
		}
		return out, err
	case *ast.SelectorExpr:
		found, err := s.fieldValues(f, e.Sel.Name)
		if err != nil || len(found) == 0 {
			return nil, unknown
		}
		return found, nil
	case *ast.Ident:
		// 從最裡面的函式往外找：先看裡面有沒有給值，再看是不是參數。
		functions := f.functions()
		slices.SortFunc(functions, func(a, b function) int { return int(b.node.Pos() - a.node.Pos()) })
		for _, fn := range functions {
			if e.Pos() < fn.node.Pos() || e.Pos() >= fn.node.End() {
				continue
			}
			if values := assigned(fn.node, e.Name); len(values) > 0 {
				return all(values)
			}
			if at := param(fn.kind, e.Name); at >= 0 {
				var given []ast.Expr
				f.inspect(func(n ast.Node) {
					if call, ok := n.(*ast.CallExpr); ok && called(call) == fn.name && at < len(call.Args) {
						given = append(given, call.Args[at])
					}
				})
				if len(given) == 0 {
					return nil, unknown
				}
				return all(given)
			}
		}
		for _, file := range f.files {
			for _, decl := range file.Decls {
				if group, ok := decl.(*ast.GenDecl); ok {
					if values := assigned(group, e.Name); len(values) > 0 {
						return all(values)
					}
				}
			}
		}
	}
	return nil, unknown
}

// assigned 是 node 裡給這個名稱的每一個值。
func assigned(node ast.Node, name string) (out []ast.Expr) {
	add := func(names []ast.Expr, values []ast.Expr) {
		for i, n := range names {
			if id, ok := n.(*ast.Ident); ok && id.Name == name && len(names) == len(values) {
				out = append(out, values[i])
			}
		}
	}
	ast.Inspect(node, func(n ast.Node) bool {
		switch n := n.(type) {
		case *ast.AssignStmt:
			add(n.Lhs, n.Rhs)
		case *ast.ValueSpec:
			names := make([]ast.Expr, len(n.Names))
			for i, id := range n.Names {
				names[i] = id
			}
			add(names, n.Values)
		}
		return true
	})
	return out
}

// fieldValues 是資料夾裡有這個欄位的結構，在整個伺服器建立時放進去的文字。
func (s *sources) fieldValues(f folder, field string) (out []string, err error) {
	name, at := "", 0
	f.inspect(func(n ast.Node) {
		spec, ok := n.(*ast.TypeSpec)
		if !ok {
			return
		}
		if body, ok := spec.Type.(*ast.StructType); ok {
			if i := param(&ast.FuncType{Params: body.Fields}, field); i >= 0 {
				name, at = spec.Name.Name, i
			}
		}
	})
	if name == "" {
		return nil, nil
	}
	pkg := f.files[0].Name.Name
	for _, other := range s.folders {
		other.inspect(func(n ast.Node) {
			lit, ok := n.(*ast.CompositeLit)
			if !ok || err != nil {
				return
			}
			if here := other.path == f.path && isType(lit.Type, "", name); !here && !isType(lit.Type, pkg, name) {
				return
			}
			if value := element(lit, field, at); value != nil {
				var got []string
				if got, err = s.texts(other, value, 1); err == nil {
					out = append(out, got...)
				}
			}
		})
	}
	return out, err
}

func isType(e ast.Expr, pkg, name string) bool {
	if pkg == "" {
		id, ok := e.(*ast.Ident)
		return ok && id.Name == name
	}
	sel, ok := e.(*ast.SelectorExpr)
	return ok && sel.Sel.Name == name && isType(sel.X, "", pkg)
}

// element 是結構裡某個欄位的內容，依欄位名稱或順序。沒有寫時是 nil。
func element(lit *ast.CompositeLit, field string, at int) ast.Expr {
	for i, item := range lit.Elts {
		if pair, ok := item.(*ast.KeyValueExpr); ok {
			if id, ok := pair.Key.(*ast.Ident); ok && id.Name == field {
				return pair.Value
			}
		} else if i == at {
			return item
		}
	}
	return nil
}

// written 找出伺服器會寫下的操作、結果，以及登入失敗的原因。
func written(t *testing.T) (actions, results, reasons []string) {
	t.Helper()
	s := readSources(t)
	for _, f := range s.folders {
		if f.path == filepath.Join("..", "audit") {
			continue
		}
		add := func(to *[]string, e ast.Expr) {
			got, err := s.texts(f, e, 0)
			if err != nil {
				t.Error(err)
			}
			*to = append(*to, got...)
		}
		entries := false
		f.inspect(func(n ast.Node) {
			switch n := n.(type) {
			case *ast.CallExpr:
				if called(n) == "SensitiveAction" {
					add(&actions, n.Args[2])
					add(&results, n.Args[3])
				}
			case *ast.CompositeLit:
				switch {
				case isType(n.Type, "audit", "Entry"):
					entries = true
					action := element(n, "Action", -1)
					if action == nil {
						t.Errorf("%s：沒有寫是什麼操作", s.fset.Position(n.Pos()))
						return
					}
					add(&actions, action)
					if result := element(n, "Result", -1); result != nil {
						add(&results, result)
					}
				case isType(n.Type, "auth", "LoginAttempt"):
					if reason := element(n, "FailureReason", -1); reason != nil {
						add(&reasons, reason)
					} else if element(n, "Success", -1) == nil {
						t.Errorf("%s：失敗的登入沒有寫原因", s.fset.Position(n.Pos()))
					}
				}
			}
		})
		if !entries {
			continue
		}
		f.inspect(func(n ast.Node) { // 建立之後才填結果的，例如 entry.Result = "failed"
			if set, ok := n.(*ast.AssignStmt); ok {
				for i, left := range set.Lhs {
					if sel, ok := left.(*ast.SelectorExpr); ok && sel.Sel.Name == "Result" && len(set.Lhs) == len(set.Rhs) {
						add(&results, set.Rhs[i])
					}
				}
			}
		})
	}
	tidy := func(list []string) []string {
		slices.Sort(list)
		return slices.DeleteFunc(slices.Compact(list), func(v string) bool { return v == "" }) // 空白存成 success
	}
	return tidy(actions), tidy(results), tidy(reasons)
}

var (
	symbols   = regexp.MustCompile(`[^a-zA-Z0-9]+`)
	webWord   = regexp.MustCompile(`(?m)^\s*"?([\w-]+)"?: "`)
	appWord   = regexp.MustCompile(`(?m)^\s+(?:'(\w+)'|_ when reason\.startsWith\('(\w+?)_?'\)) =>`)
	upperCase = regexp.MustCompile(`[A-Z]`)
)

// between 是檔案裡 after 之後、start 到 end 之間的文字。
func between(t *testing.T, path, after, start, end string) string {
	t.Helper()
	b, err := os.ReadFile(filepath.Join("..", "..", "..", filepath.FromSlash(path)))
	if err != nil {
		t.Fatal(err)
	}
	text := strings.ReplaceAll(string(b), "\r\n", "\n")
	for _, mark := range []string{after, start} {
		var found bool
		if _, text, found = strings.Cut(text, mark); !found {
			t.Fatalf("%s 裡找不到 %q", path, mark)
		}
	}
	text, _, _ = strings.Cut(text, end)
	return text
}

func words(pattern *regexp.Regexp, text string) (out []string) {
	for _, m := range pattern.FindAllStringSubmatch(text, -1) {
		out = append(out, strings.Join(m[1:], ""))
	}
	slices.Sort(out)
	return out
}

func TestEveryRecordHasWords(t *testing.T) {
	t.Parallel()
	actions, results, reasons := written(t)
	if len(actions) < 60 || len(reasons) < 8 {
		t.Fatalf("只找到 %d 種操作、%d 種登入失敗的原因，尋找的規則可能失效", len(actions), len(reasons))
	}
	var metadata []string
	for name := range allowedMetadata {
		metadata = append(metadata, upperCase.ReplaceAllStringFunc(name, func(c string) string { return "_" + strings.ToLower(c) }))
	}
	metadata = append(metadata, "ledger_id")
	reasons = append(reasons, "unknown") // auth.RecordLoginAttempt 沒有收到原因時寫的
	const dictionary, app = "lib/i18n/dictionaries/zh-TW.ts", "mobile/lib/screens/admin/"
	for _, c := range []struct {
		what       string
		codes      []string
		web, apart string // 網頁的段落，和它前面的段落
		file, name string // App 的檔案與函式
	}{
		{"操作", actions, "actions", "\n      audit: {\n", "audit_words.dart", "auditActions"},
		{"結果", results, "results", "\n      audit: {\n", "audit_words.dart", "auditWordsOfResult"},
		{"細節", metadata, "meta", "\n      audit: {\n", "audit_words.dart", "auditMeta"},
		{"改了哪些設定", nil, "fields", "\n      audit: {\n", "audit_words.dart", "auditFields"},
		{"角色", nil, "roles", "\n      audit: {\n", "audit_words.dart", "auditRoles"},
		{"登入失敗的原因", reasons, "reason", "\n      logins: {\n", "admin_words.dart", "loginReasonWords"},
	} {
		web := words(webWord, between(t, dictionary, c.apart, " "+c.web+": {\n", "\n        }"))
		phone := words(appWord, between(t, app+c.file, "String "+c.name+"(", "{\n", "\n}"))
		if !slices.Equal(web, phone) {
			t.Errorf("%s：網頁和 App 的說法不一樣多\n網頁 %q\nApp %q", c.what, web, phone)
		}
		for _, code := range c.codes {
			code = strings.TrimSuffix(code, "_*") // 後面會變的，用前面那一段的說法
			if _, found := slices.BinarySearch(web, symbols.ReplaceAllString(code, "_")); !found {
				t.Errorf("%s %q 沒有白話的說法", c.what, code)
			}
		}
	}
}
