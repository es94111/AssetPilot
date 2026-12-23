package main

import (
	"bytes"
	"cmp"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/routes"
)

// App 各版本呼叫的 API 清單：
//
//	go run ./cmd/acceptance app-calls 目前=../mobile v6.19.0=<該版本的 mobile 資料夾> ...
//
// App 不會跟著伺服器更新，所以每個版本用到的操作都要存在。只讀原始碼，不需要 Flutter。

// callPatterns 從 Dart、Kotlin 與 Swift 找出請求。沒有寫方法的是 GET，Swift 只有一個 POST。
var callPatterns = []struct {
	method string
	find   *regexp.Regexp
}{
	{"", regexp.MustCompile(`(?:_send|_getMapFromSend)\(\s*'([A-Z]+)',\s*'([^']+)'`)},
	{"", regexp.MustCompile(`MultipartRequest\(\s*'([A-Z]+)',\s*_uri\('([^']+)'`)},
	{"", regexp.MustCompile(`\.(post|get|put|delete)\(\s*_uri\(\s*'([^']+)'`)},
	{"GET", regexp.MustCompile(`_get(?:Map|List)\(\s*'([^']+)'`)},
	{"GET", regexp.MustCompile(`Uri\(path: '(/api/[^']+)'`)},
	{"GET", regexp.MustCompile(`'\$_baseUrl(/api/[^']+)'`)},
	{"GET", regexp.MustCompile(`URL\("\$\w+(/api/[^"]+)"`)},
	{"POST", regexp.MustCompile(`appendingPathComponent\("(api/[^"]+)"`)},
}

var (
	interpolated = regexp.MustCompile(`\$\{[^}]*\}|\$\w+`)
	optionalTail = regexp.MustCompile(`\$\{refresh.*$`)
)

// appCalls 找出一個版本呼叫的全部操作，參數一律寫成 {}。
func appCalls(dir string) ([]string, error) {
	var found []string
	err := filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !slices.Contains([]string{".dart", ".kt", ".swift"}, filepath.Ext(path)) || strings.Contains(filepath.ToSlash(path), "/test") || strings.Contains(path, "Tests") {
			return err
		}
		b, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		for _, p := range callPatterns {
			for _, m := range p.find.FindAllStringSubmatch(string(b), -1) {
				method, target := p.method, m[len(m)-1]
				if method == "" {
					method = strings.ToUpper(m[1])
				}
				target, _, _ = strings.Cut(interpolated.ReplaceAllString(optionalTail.ReplaceAllString(target, ""), "{}"), "?")
				found = append(found, method+" /"+strings.TrimPrefix(target, "/"))
			}
		}
		return nil
	})
	slices.Sort(found)
	return slices.Compact(found), err
}

// served 回答 Go 有沒有這個操作。
func served() func(call string) bool {
	rt := httpapi.NewRouter("all", http.NotFoundHandler())
	routes.Register(rt, &core.Deps{})
	owned := map[string]bool{}
	for _, op := range rt.Owned() {
		owned[regexp.MustCompile(`\{[^}]*\}`).ReplaceAllString(op, "{}")] = true
	}
	return func(call string) bool { return owned[call] }
}

// brokenInApp 是 App 本來就送錯的請求，v6 與 v7 都回 405。
var brokenInApp = []string{"POST /api/recurring/{}/toggle"}

func appCallsMain(args []string) int {
	exists := served()
	users := map[string][]string{} // 操作 → 用到它的版本
	var versions []string
	for _, arg := range args {
		version, dir, ok := strings.Cut(arg, "=")
		if !ok {
			fmt.Fprintln(os.Stderr, "用法：app-calls 版本=資料夾 ...")
			return 2
		}
		calls, err := appCalls(dir)
		if err != nil || len(calls) == 0 {
			fmt.Fprintln(os.Stderr, version, "讀不到 App 的原始碼：", err)
			return 1
		}
		versions = append(versions, version)
		for _, c := range calls {
			users[c] = append(users[c], version)
		}
	}
	fmt.Printf("| App 呼叫的 API | 使用的版本 | Go |\n| --- | --- | :-: |\n")
	missing := 0
	for _, call := range sortedKeys(users, func(a, b string) int {
		_, x, _ := strings.Cut(a, " ")
		_, y, _ := strings.Cut(b, " ")
		return cmp.Or(cmp.Compare(x, y), cmp.Compare(a, b))
	}) {
		who, state := strings.Join(users[call], "、"), "有"
		if len(users[call]) == len(versions) {
			who = "全部"
		}
		if !exists(call) {
			state = "**沒有**"
			if slices.Contains(brokenInApp, call) {
				state = "v6 也沒有"
			} else {
				missing++
			}
		}
		fmt.Printf("| `%s` | %s | %s |\n", call, who, state)
	}
	fmt.Printf("\n共 %d 個操作，比對 %d 個版本，Go 少了 %d 個。\n", len(users), len(versions), missing)
	return min(missing, 1)
}

func encode(l *lab, body any) []byte {
	b, err := json.Marshal(body)
	l.must(err, "產生請求")
	return b
}

func decodeInto(content []byte, out *map[string]any) {
	*out = map[string]any{}
	_ = json.Unmarshal(content, out)
}

// samplePNG 每次產生相同的圖片，兩個版本的大小才能比較。
func samplePNG() []byte {
	img := image.NewNRGBA(image.Rect(0, 0, 64, 64))
	for i := range 64 * 64 {
		img.Set(i%64, i/64, color.NRGBA{uint8(i), uint8(i >> 4), uint8(i * 7), 255})
	}
	var b bytes.Buffer
	_ = png.Encode(&b, img)
	return b.Bytes()
}
