//go:build tools

// Package tools 先鎖定計畫書第 4 節選定、但還沒有程式使用的套件版本，
// 平行開發的分支才不會各自修改 go.mod 而衝突。套件開始使用後就刪掉那一行。
package tools

import (
	_ "github.com/SherClockHolmes/webpush-go"
	_ "github.com/getsentry/sentry-go"
	_ "github.com/modelcontextprotocol/go-sdk/mcp"
	_ "github.com/pressly/goose/v3"
	_ "github.com/resend/resend-go/v3"
	_ "github.com/wneessen/go-mail"
	_ "golang.org/x/image/draw"
)
