package upstream

import (
	"net/http"
	"testing"
	"time"
)

type reviewTrip func(*http.Request) (*http.Response, error)

func (f reviewTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// 記錄哪些轉址還能跟。最後兩個是同一台主機，只是寫法不同。
func TestReviewRedirectShapes(t *testing.T) {
	const from = "https://www.twse.com.tw/exchangeReport/STOCK_DAY?date=20261201"
	for to, follow := range map[string]bool{
		"/rwd/zh/afterTrading/STOCK_DAY":                         true,
		"https://www.twse.com.tw/rwd/zh/afterTrading/STOCK_DAY":  true,
		"http://www.twse.com.tw/rwd/zh/afterTrading/STOCK_DAY":   false,
		"https://wwwc.twse.com.tw/rwd/zh/afterTrading/STOCK_DAY": false,
		"https://x@www.twse.com.tw/":                             false,
		"https://www.twse.com.tw:443/rwd/afterTrading/STOCK_DAY": true,
		"https://WWW.twse.com.tw/rwd/zh/afterTrading/STOCK_DAY":  true,
	} {
		client := &http.Client{Transport: reviewTrip(func(r *http.Request) (*http.Response, error) {
			if r.URL.String() == from {
				return &http.Response{StatusCode: 302, Header: http.Header{"Location": {to}}, Body: http.NoBody, Request: r}, nil
			}
			return &http.Response{StatusCode: 200, Header: http.Header{}, Body: http.NoBody, Request: r}, nil
		})}
		if _, err := Get(t.Context(), client, time.Second, from, nil); (err == nil) != follow {
			t.Errorf("%s：%v，預期跟隨 %v", to, err, follow)
		}
	}
}
