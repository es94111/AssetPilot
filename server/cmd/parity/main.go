// Command parity compares two explicitly started, isolated, local test instances.
// Read test sessions from stdin. Do not include credentials in flags, output or logs.
package main

import (
	"encoding/json/v2"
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
	Inputs      map[string]string `json:"inputs"`
	Cases       []parity.Case     `json:"cases"`
}

func run(r io.Reader) error {
	var s suite
	if err := json.UnmarshalRead(r, &s, json.RejectUnknownMembers(true)); err != nil {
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
	diffs, err := parity.Run(left, right, s.Cases)
	if err != nil {
		return err
	}
	if len(diffs) != 0 {
		// Avoid printing response bodies, which may contain private user data or test credentials.
		fields := make([]string, 0, min(len(diffs), 12))
		for _, diff := range diffs[:cap(fields)] {
			field, _, _ := strings.Cut(diff, "：")
			fields = append(fields, field)
		}
		return fmt.Errorf("回應有 %d 處差異\n%s", len(diffs), strings.Join(fields, "\n"))
	}
	if os.Getenv("PARITY_RECEIPTS") == "1" {
		pipe := os.NewFile(3, "parity-receipts")
		if pipe == nil {
			return fmt.Errorf("缺少測試驗證管道")
		}
		writeErr := json.MarshalWrite(pipe, [2][]parity.Receipt{left.Receipts, right.Receipts})
		if closeErr := pipe.Close(); writeErr != nil || closeErr != nil {
			return fmt.Errorf("無法傳送測試比對摘要")
		}
	}
	fmt.Printf("%d requests per side, expected statuses matched, no HTTP differences\n", len(s.Cases))
	return nil
}

func main() {
	if err := run(os.Stdin); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
