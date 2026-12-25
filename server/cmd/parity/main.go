// Command parity compares two explicitly started, isolated, local test instances.
// Read test sessions from stdin. Do not include credentials in flags, output or logs.
package main

import (
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"maps"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/parity"
)

type suite struct {
	LeftInputs  map[string]string `json:"leftInputs"`
	RightInputs map[string]string `json:"rightInputs"`
	Left        int               `json:"left"`
	Right       int               `json:"right"`
	// GoRoutes 是右站由 Go 處理的群組。空的表示兩站都是 Node。
	GoRoutes string            `json:"goRoutes,omitempty"`
	Inputs   map[string]string `json:"inputs"`
	Cases    []parity.Case     `json:"cases"`
}

// errDifferent 只用於 --go 模式：請求全部送完，但回應有差異。
var errDifferent = errors.New("")

func run(r io.Reader, spec []byte) error {
	var s suite
	if err := json.UnmarshalRead(r, &s, json.RejectUnknownMembers(true), parity.ExactNumbers); err != nil {
		return fmt.Errorf("讀取測試劇本失敗，請檢查 JSON 格式和欄位名稱")
	}
	if s.Left == s.Right || s.Left < 1024 || s.Right < 1024 || s.Left > 65535 || s.Right > 65535 || len(s.Cases) == 0 {
		return fmt.Errorf("需要不同的本機測試連接埠與非空劇本")
	}
	for _, c := range s.Cases {
		if c.Name == "" || c.ExpectStatus < 200 || c.ExpectStatus > 599 || c.Method == "" || len(c.Path) < 2 || c.Path[0] != '/' || c.Path[1] == '/' {
			return fmt.Errorf("請求缺少名稱、方法、相對路徑或預期狀態碼")
		}
	}
	side := func(port int, local map[string]string) *parity.Side {
		inputs := make(map[string]string)
		maps.Copy(inputs, s.Inputs)
		maps.Copy(inputs, local)
		client := &http.Client{
			Timeout:       15 * time.Second,
			Transport:     &http.Transport{},
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		}
		return &parity.Side{Base: "http://127.0.0.1:" + strconv.Itoa(port), Inputs: inputs, HTTP: client}
	}
	left, right := side(s.Left, s.LeftInputs), side(s.Right, s.RightInputs)
	defer left.HTTP.CloseIdleConnections()
	defer right.HTTP.CloseIdleConnections()
	check, err := newContract(spec)
	if err != nil {
		return err
	}
	defer check.validator.Release()
	// Node 使用當時發布的契約，Go 仍須完整通過現行契約。兩站的內容也會逐項比對。
	legacy := check
	if path := os.Getenv("PARITY_NODE_SPEC"); path != "" && s.GoRoutes != "" {
		original, readErr := os.ReadFile(path)
		if readErr != nil {
			return readErr
		}
		legacy, err = newContract(original)
		if err != nil {
			return err
		}
		defer legacy.validator.Release()
	}
	left.Inspect, right.Inspect = legacy.inspect("A"), check.inspect("B")
	left.Name, right.Name = "A 站（Node）", "B 站（Node）"
	if s.GoRoutes != "" {
		left.Name, right.Name = "Node", "Go"
		left.Mark, right.Mark = marker(4), marker(5)
	}
	diffs, err := parity.Run(left, right, s.Cases)
	var routed tally
	var different error
	if s.GoRoutes != "" {
		routed = count(right.Served)
		fmt.Println(routed)
	}
	if len(diffs) != 0 {
		// parity 的訊息只有欄位和型別，不含可能帶有個人資料或測試憑證的內容。
		shown := diffs[:min(len(diffs), 20)]
		text := fmt.Sprintf("回應有 %d 處差異\n%s", len(diffs), strings.Join(shown, "\n"))
		if len(shown) < len(diffs) {
			text += fmt.Sprintf("\n（只列出前 %d 處）", len(shown))
		}
		if s.GoRoutes == "" || err != nil {
			return errors.Join(errors.New(text), err)
		}
		// 請求都送完了，接著還能比對資料庫，一次看到所有差異。
		different = fmt.Errorf("%w%s", errDifferent, text)
	}
	if err != nil {
		return err
	}
	if os.Getenv("PARITY_RECEIPTS") == "1" {
		pipe := os.NewFile(3, "parity-receipts")
		if pipe == nil {
			return fmt.Errorf("缺少測試驗證管道")
		}
		output := []any{left.Receipts, right.Receipts}
		if s.GoRoutes != "" {
			output = append(output, routed)
		}
		writeErr := json.MarshalWrite(pipe, output)
		if closeErr := pipe.Close(); writeErr != nil || closeErr != nil {
			return fmt.Errorf("無法傳送測試比對摘要")
		}
	}
	if legacy != check {
		if err := errors.Join(different, legacy.result(len(s.Cases)), check.result(len(s.Cases))); err != nil {
			return err
		}
		check.total += legacy.total
	}
	if err := errors.Join(different, check.result(2*len(s.Cases))); err != nil {
		return err
	}
	fmt.Printf("%d requests per side, expected statuses matched, no HTTP differences, %d OpenAPI responses validated\n", len(s.Cases), check.total)
	return nil
}

func main() {
	spec, err := os.ReadFile("asset_openapi.yaml")
	if err != nil {
		fmt.Fprintln(os.Stderr, "請從專案根目錄執行，需讀取 asset_openapi.yaml")
		os.Exit(1)
	}
	if err := run(os.Stdin, spec); err != nil {
		fmt.Fprintln(os.Stderr, err)
		if errors.Is(err, errContract) || errors.Is(err, errDifferent) {
			os.Exit(3)
		}
		os.Exit(1)
	}
}
