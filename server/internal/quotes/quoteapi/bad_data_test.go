package quoteapi

import (
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// redirect 把所有對外連線導向本機的假伺服器，才會經過真正的 HTTP 讀取、逾時與大小上限。
type redirect struct{ host string }

func (t redirect) RoundTrip(r *http.Request) (*http.Response, error) {
	r = r.Clone(r.Context())
	r.Header.Set("X-Target", r.URL.String())
	r.URL.Scheme, r.URL.Host = "http", t.host
	return http.DefaultTransport.RoundTrip(r)
}

func dayReply(price string) string {
	return `{"stat":"OK","data":[["115/12/22","1,000","1,000","1,040.00","1,060.00","1,030.00","` + price + `","+5.00","123"]]}`
}

// 自動更新遇到各種壞掉的回應時，要保留原本的股價 1000。
func TestBadQuotesKeepOldPrice(t *testing.T) {
	const none = `{"msgArray":[]}`
	real := func(z, y string) string {
		return `{"msgArray":[{"c":"2330","n":"台積電","z":"` + z + `","y":"` + y + `","d":"20261223","t":"10:00:00"}]}`
	}
	for _, c := range []struct {
		name          string
		realtime, day string
		want          float64
	}{
		{"對照：正常", real("1050.0000", "1045.0000"), "", 1050},
		{"對照：收盤價有逗號", none, dayReply("1,055.00"), 1055},
		{"空的內容", "", "", 1000},
		{"HTML 錯誤頁", "<html><body>503</body></html>", "<!DOCTYPE html>", 1000},
		{"收盤價是 --", none, dayReply("--"), 1000},
		{"收盤價是 X0.00", none, dayReply("X0.00"), 1000},
		{"收盤價是全形", none, dayReply("１０５５"), 1000},
		{"收盤價是空的", none, dayReply(""), 1000},
		{"沒有收盤價欄位", none, `{"stat":"OK","data":[["115/12/22","1","1"]]}`, 1000},
		{"負數", none, dayReply("-5"), 1000},
		{"即時價有逗號", real("1,050.0000", "1,045.0000"), "", 1050},
		{"最前面多一欄", none, `{"stat":"OK","fields":["序號","日期","成交股數","成交金額","開盤價","最高價","最低價","收盤價"],"data":[["1","115/12/22","1,000","1,000","1,040.00","1,060.00","1,030.00","1,055.00"]]}`, 1055},
		{"欄位名稱對不上", none, `{"stat":"OK","fields":["日期","成交股數","成交金額","開盤價","最高價","最低價","均價"],"data":[["115/12/22","1,000","1,000","1,040.00","1,060.00","1,030.00","1,055.00"]]}`, 1000},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			testdb.User(t, s, "u")
			addStock(t, s, "a", "u", "TW", "2330", 1000, 0)
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				switch target := r.Header.Get("X-Target"); {
				case strings.Contains(target, "getStockInfo"):
					_, _ = io.WriteString(w, c.realtime)
				case strings.Contains(target, "STOCK_DAY"):
					_, _ = io.WriteString(w, c.day)
				default:
					w.WriteHeader(404)
				}
			}))
			defer server.Close()
			f := setup(s, nil, nil)
			f.d.HTTP = &http.Client{Transport: redirect{strings.TrimPrefix(server.URL, "http://")}}
			out := Prices(f.d).Run(t.Context(), "測試")
			if got := testdb.One[float64](t, s, "SELECT current_price::float8 FROM stocks"); got != c.want {
				t.Errorf("股價變成 %v，應為 %v（%+v）", got, c.want, out)
			}
		})
	}
}

// 對方一直送資料或遲遲不回應時，要在期限內放棄，而且不改股價。
func TestSlowAndHugeQuotes(t *testing.T) {
	for _, c := range []struct {
		name   string
		answer func(w http.ResponseWriter, r *http.Request)
	}{
		{"遲遲不回應", func(_ http.ResponseWriter, r *http.Request) { <-r.Context().Done() }},
		{"超過 32 MiB", func(w http.ResponseWriter, _ *http.Request) {
			block := strings.Repeat(" ", 1<<20)
			for range 40 {
				if _, err := io.WriteString(w, block); err != nil {
					return
				}
			}
			_, _ = io.WriteString(w, `{"msgArray":[{"c":"2330","z":"5","y":"5"}]}`)
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			testdb.User(t, s, "u")
			addStock(t, s, "a", "u", "TW", "2330", 1000, 0)
			server := httptest.NewServer(http.HandlerFunc(c.answer))
			defer server.Close()
			f := setup(s, nil, nil)
			f.d.HTTP = &http.Client{Transport: redirect{strings.TrimPrefix(server.URL, "http://")}}
			started := time.Now()
			out := Prices(f.d).Run(t.Context(), "測試")
			if got := testdb.One[float64](t, s, "SELECT current_price::float8 FROM stocks"); got != 1000 || out.Failed != 1 {
				t.Errorf("股價變成 %v，結果 %+v", got, out)
			}
			if spent := time.Since(started); spent > 35*time.Second {
				t.Errorf("一檔股票等了 %v", spent)
			}
			t.Log(fmt.Sprint(time.Since(started)))
		})
	}
}
