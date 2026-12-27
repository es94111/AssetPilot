package main

import (
	"context"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
)

const healthcheckUsage = `用法：
  assetpilot healthcheck

確認同一個容器裡的網站有回應，正常時結束代碼是 0。給 Docker 的 HEALTHCHECK 使用，沒有參數。`

// healthcheck 給 Docker 的 HEALTHCHECK 使用，映像裡沒有 curl。
//
// 問的是同一個容器裡的 /api/health，意義也相同：程式還能回應就算正常，資料庫離線不影響結果。
// 離線時需要登入的功能會回 503 並自動重試，重新啟動容器沒有幫助，只會讓還能用的部分一起中斷。
func healthcheck(ctx context.Context, env config.Env, args []string) error {
	if len(args) > 0 {
		return errors.New(healthcheckUsage)
	}
	host, port := env.Get("HOSTNAME"), env.Get("PORT")
	if addr, err := netip.ParseAddr(host); host == "" || err == nil && addr.IsUnspecified() {
		host = "127.0.0.1" // 監聽所有位址時，從本機連
		if addr.Is6() {
			host = "::1"
		}
	}
	if port == "" {
		port = "3000"
	}
	r, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://"+net.JoinHostPort(host, port)+"/api/health", nil)
	if err != nil {
		return err
	}
	client := &http.Client{Timeout: 4 * time.Second, Transport: &http.Transport{DisableKeepAlives: true}} // 不經過 HTTP_PROXY
	resp, err := client.Do(r)
	if err != nil {
		return err
	}
	defer func() { _ = resp.Body.Close() }()
	var body struct {
		Status string `json:"status"`
	}
	if err := json.UnmarshalRead(io.LimitReader(resp.Body, 1<<10), &body); err != nil || resp.StatusCode != http.StatusOK || body.Status != "ok" {
		return fmt.Errorf("/api/health 回應 %d，狀態 %q", resp.StatusCode, body.Status)
	}
	return nil
}
