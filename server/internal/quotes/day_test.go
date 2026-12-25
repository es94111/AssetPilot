package quotes

import (
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// 2026-12-24 是星期四。
func taiwanTime(day, clock string) time.Time {
	at, err := time.ParseInLocation("2006-01-02 15:04", day+" "+clock, taipei)
	if err != nil {
		panic(err)
	}
	return at
}

// dayService 的時鐘由測試調整。
func dayService(at time.Time) (*Service, *upstreams, *time.Time) {
	u, now := &upstreams{replies: map[string]any{}}, &at
	return From(&core.Deps{Now: func() time.Time { return *now }, Log: slog.New(slog.DiscardHandler), HTTP: &http.Client{Transport: u}}), u, now
}

// live 是即時報價，limits 是漲停與跌停。
func live(symbol, day, last, reference string, limits ...string) object {
	info := object{"c": symbol, "n": "名稱", "d": strings.ReplaceAll(day, "-", ""), "t": "13:30:00", "z": last, "y": reference, "ts": "0"}
	if len(limits) == 2 {
		info["u"], info["w"] = limits[0], limits[1]
	}
	return object{"msgArray": []object{info}}
}

// daily 是證交所的日成交資訊，每列是「日 收盤 漲跌」。
func daily(rows ...string) object {
	data := [][]string{}
	for _, row := range rows {
		f := strings.Fields(row)
		data = append(data, []string{"115/12/" + f[0], "1,000", "1,000", f[1], f[1], f[1], f[1], f[2], "10", ""})
	}
	return object{"stat": "OK", "data": data,
		"fields": []string{"日期", "成交股數", "成交金額", "開盤價", "最高價", "最低價", "收盤價", "漲跌價差", "成交筆數", "註記"}}
}

func openDays(days ...string) object {
	data := [][]string{}
	for _, day := range days {
		data = append(data, []string{"115/12/" + day, "1", "1", "1", "1", "1"})
	}
	return object{"stat": "OK", "data": data}
}

const marketDays = "FMTQIK"

func tw(symbol string) Symbol { return Symbol{Code: symbol} }

func (d Day) String() string { return fmt.Sprintf("%s %v", d.Date, d.Previous) }

func wantDay(t *testing.T, name string, s *Service, symbol string, price float64, want string) {
	t.Helper()
	if got := s.Day(tw(symbol), price, s.TaiwanSession()).String(); got != want {
		t.Errorf("%s：%s 現價 %v 得到 %q，應為 %q", name, symbol, price, got, want)
	}
}

func refresh(t *testing.T, s *Service, symbols ...string) {
	t.Helper()
	for _, symbol := range symbols {
		if err := s.RefreshDay(t.Context(), tw(symbol)); err != nil {
			t.Errorf("%s：%v", symbol, err)
		}
	}
}

// 數字取自 2026-12-24 的實際行情。
func TestTaiwanDay(t *testing.T) {
	s, u, now := dayService(taiwanTime("2026-12-24", "10:00"))
	u.set(marketDays, openDays("21", "22", "23"))
	day := func(symbol string, reply object, rows ...string) {
		u.set("tse_"+symbol+".tw", reply)
		u.set("date=20261201&stockNo="+symbol, daily(rows...))
	}
	day("2330", live("2330", "2026-12-24", "2120.0000", "2065.0000", "2270.0000", "1860.0000"), "22 2,145.00 -50.00", "23 2,065.00 -80.00")
	day("00646", live("00646", "2026-12-24", "77.1000", "76.2500", "99999.9500"), "23 76.25 +0.10")            // 沒有漲跌幅限制
	day("6231", live("6231", "2026-12-24", "281.0000", "285.0000", "313.5000", "252.0000"), "23 285.00 15.50") // 除權，昨收仍是收盤價
	day("8299", live("8299", "2026-12-24", "1440.0000", "1435.0000", "1575.0000", "1295.0000"), "23 1,495.00 5.00")
	day("1111", live("1111", "2026-12-24", "-", "50.0000", "55.0000", "45.0000"), "22 49.00 +0.10", "23 50.00 +1.00")
	day("2222", live("2222", "2026-12-24", "10.0000", "9.5000", "10.4500", "8.5500"), "18 9.50 0.00") // 昨天停牌，今天恢復
	wantDay(t, "還沒查過", s, "2330", 2120, " 0")
	if !s.DayStale(tw("2330"), s.TaiwanSession()) {
		t.Error("沒查過應該要補查")
	}
	refresh(t, s, "2330", "00646", "6231", "8299", "1111", "2222")
	if got := s.TaiwanSession(); got != (Session{"2026-12-24", "2026-12-23"}) {
		t.Fatalf("交易日是 %+v", got)
	}
	check := func(name string) {
		t.Helper()
		wantDay(t, name, s, "2330", 2120, "2026-12-24 2065")
		wantDay(t, name+"、小寫與空白", s, " 2330 ", 2120, "2026-12-24 2065")
		wantDay(t, name+"、沒有漲跌幅限制", s, "00646", 77.1, "2026-12-24 76.25")
		wantDay(t, name+"、除權", s, "6231", 281, "2026-12-24 0")
		wantDay(t, name+"、除息", s, "8299", 1440, "2026-12-24 0")
		wantDay(t, name+"、今天沒有成交，現價是昨天的", s, "1111", 50, "2026-12-23 0")
		wantDay(t, name+"、昨天停牌", s, "2222", 10, "2026-12-24 0")
		wantDay(t, name+"、使用者自己填的", s, "2330", 2121, " 0")
		wantDay(t, name+"、沒有股價", s, "2330", 0, " 0")
	}
	check("盤中")
	if s.DayStale(tw("2330"), s.TaiwanSession()) {
		t.Error("已經知道就不用再查")
	}

	// 股價又變了。資料庫可能是較早查到的，兩個都認得。
	*now = now.Add(time.Minute)
	u.set("tse_2330.tw", live("2330", "2026-12-24", "2125.0000", "2065.0000", "2270.0000", "1860.0000"))
	s.Realtime(t.Context(), "2330")
	wantDay(t, "較新", s, "2330", 2125, "2026-12-24 2065")
	check("較早")

	// 到下一個交易日開盤以前都是同一天，包含週末。
	for _, at := range []time.Time{taiwanTime("2026-12-24", "23:59"), taiwanTime("2026-12-25", "08:59")} {
		*now = at
		check(at.Format("01-02 15:04"))
	}
	// 開盤以後，還不知道今天有沒有開市，不能把昨天的當成今天。
	*now = taiwanTime("2026-12-25", "09:00")
	wantDay(t, "隔天開盤", s, "2330", 2120, "2026-12-24 0")
	if !s.DayStale(tw("2330"), s.TaiwanSession()) {
		t.Error("換日後應該要補查")
	}
	// 休市：即時報價仍是前一個交易日。
	s.Realtime(t.Context(), "2330")
	check("平日休市")
	// 有開市：現價還是昨天的。
	u.set("tse_2330.tw", live("2330", "2026-12-25", "2130.0000", "2120.0000", "2330.0000", "1910.0000"))
	*now = now.Add(time.Minute)
	s.Realtime(t.Context(), "2330")
	wantDay(t, "現價還沒更新", s, "2330", 2120, "2026-12-24 0")
	wantDay(t, "收盤價還是昨天查的", s, "2330", 2130, "2026-12-25 0")
}

// 重新啟動後在週末補查：只靠日成交資訊也算得出星期五的漲跌。
func TestTaiwanWeekend(t *testing.T) {
	for name, at := range map[string]time.Time{
		"星期六": taiwanTime("2026-12-19", "12:00"), "星期日": taiwanTime("2026-12-20", "23:00"), "星期一盤前": taiwanTime("2026-12-21", "08:45"),
	} {
		s, u, _ := dayService(at)
		u.set(marketDays, openDays("16", "17", "18"))
		u.set("mis.twse", errOffline)
		u.set("date=20261201&stockNo=2330", daily("16 2,020.00 +20.00", "17 2,090.00 +70.00", "18 2,125.00 +35.00"))
		u.set("date=20261201&stockNo=2474", daily("16 192.00 0.00", "17 193.50 +1.50", "18 190.00 X0.00"))
		u.set("date=20261201&stockNo=1234", daily("16 10.00 0.00", "17 10.00 0.00", "18 10.00 0.00"))
		u.set("date=20261201&stockNo=5555", daily("15 10.00 0.00", "16 11.00 +1.00"))
		refresh(t, s, "2330", "2474", "1234", "5555")
		wantDay(t, name, s, "2330", 2125, "2026-12-18 2090")
		wantDay(t, name+"平盤", s, "1234", 10, "2026-12-18 10")
		wantDay(t, name+"除息", s, "2474", 190, "2026-12-18 0")
		wantDay(t, name+"停牌", s, "5555", 11, "2026-12-16 0")
		wantDay(t, name+"舊的現價", s, "2330", 2090, "2026-12-17 0")
	}
}

// 盤前的即時報價日期已經是今天，但價格是昨天的，或是試算的，都不能當成今天的。
func TestTaiwanBeforeOpen(t *testing.T) {
	s, u, now := dayService(taiwanTime("2026-12-24", "08:50"))
	u.set(marketDays, openDays("22", "23"))
	u.set("tse_2330.tw", live("2330", "2026-12-24", "2100.0000", "2065.0000", "2270.0000", "1860.0000"))
	u.set("date=20261201&stockNo=2330", daily("22 2,145.00 -50.00", "23 2,065.00 -80.00"))
	refresh(t, s, "2330")
	wantDay(t, "盤前", s, "2330", 2065, "2026-12-23 2145")
	wantDay(t, "試算的價格", s, "2330", 2100, " 0")
	*now = taiwanTime("2026-12-24", "09:01")
	trial := live("2330", "2026-12-24", "2100.0000", "2065.0000", "2270.0000", "1860.0000")
	trial["msgArray"].([]object)[0]["ts"] = "1"
	u.set("tse_2330.tw", trial)
	s.Realtime(t.Context(), "2330")
	wantDay(t, "盤中試算", s, "2330", 2100, " 0")
}

// 櫃買的除權息寫成文字，月初要接上個月的收盤價。
func TestTPExAcrossMonths(t *testing.T) {
	s, u, _ := dayService(taiwanTime("2026-12-01", "20:00"))
	u.set("FMTQIK?response=json&date=20261101", object{"stat": "OK", "data": [][]string{{"115/11/27"}, {"115/11/30"}}})
	u.set("FMTQIK?response=json&date=20261201", openDays("01"))
	u.set("otc_", live("6488", "2026-12-01", "618.0000", "562.0000"))
	u.set(twseDay, object{"stat": "很抱歉，沒有符合條件的資料!"})
	month := func(symbol, month string, rows ...[]string) {
		u.set("code="+symbol+"&date=2026%2F"+month+"%2F01", object{"stat": "ok", "tables": []object{{"data": rows,
			"fields": []string{"日 期", "成交張數", "成交仟元", "開盤", "最高", "最低", "收盤", "漲跌", "筆數"}}}})
	}
	row := func(date, price, change string) []string {
		return []string{date, "1", "1", price, price, price, price, change, "1"}
	}
	month("6488", "11", row("115/11/30", "562.00", "-2.00"))
	month("6488", "12", row("115/12/01", "618.00", "56.00"))
	month("6231", "11", row("115/11/30", "285.00", "15.50"))
	month("6231", "12", row("115/12/01", "281.00", "除權 "))
	refresh(t, s, "6488", "6231")
	wantDay(t, "上櫃", s, "6488", 618, "2026-12-01 562")
	wantDay(t, "上櫃除權", s, "6231", 281, "2026-12-01 0")
}

var errOffline = fmt.Errorf("斷線")

// 失敗或查不到時隔一段時間才再試，已經知道的內容不受影響。
func TestDayRetry(t *testing.T) {
	s, u, now := dayService(taiwanTime("2026-12-19", "12:00"))
	stale := func() bool { return s.DayStale(tw("2330"), s.TaiwanSession()) }
	u.set(marketDays, 404)
	if err := s.RefreshDay(t.Context(), tw("2330")); err == nil {
		t.Error("開市日查不到應該回報錯誤")
	}
	if stale() {
		t.Error("剛失敗不能馬上再試")
	}
	*now = now.Add(dayRetryError)
	if !stale() {
		t.Error("過了一段時間應該再試")
	}
	u.set(marketDays, openDays("17", "18"))
	u.set(twseDay, object{"stat": "很抱歉，沒有符合條件的資料!"})
	u.set(tpexMonth, object{"stat": "ok", "tables": []object{}})
	refresh(t, s, "2330")
	if stale() {
		t.Error("沒有這檔股票時，不能每次讀取都再查")
	}
	*now = now.Add(dayRetry)
	if !stale() {
		t.Error("30 分鐘後應該再試")
	}
}

func yahooDays(currency string, events object, rows ...string) object {
	var times []int64
	var prices []float64
	for _, row := range rows {
		var day string
		var price float64
		_, _ = fmt.Sscan(row, &day, &price)
		at, _ := time.ParseInLocation(time.DateOnly, "2026-"+day, newYork)
		times, prices = append(times, at.Add(16*time.Hour).Unix()), append(prices, float64(float32(price)))
	}
	return object{"chart": object{"result": []object{{"meta": object{"symbol": "X", "currency": currency, "gmtoffset": -18000, "regularMarketTime": times[len(times)-1], "regularMarketPrice": prices[len(prices)-1]},
		"timestamp": times, "events": events, "indicators": object{"quote": []object{{"close": prices}}}}}}}
}

func TestUSDay(t *testing.T) {
	at := time.Date(2026, 12, 24, 15, 0, 0, 0, time.UTC) // 紐約 10:00
	s, u, now := dayService(at)
	open := func(day time.Time) bool { // 12 月 25 日休市
		return day.Weekday() != time.Saturday && day.Weekday() != time.Sunday && day.Format(time.DateOnly) != "2026-12-25"
	}
	event := func(day int) object {
		return object{fmt.Sprint(day): object{"date": time.Date(2026, 12, day, 9, 30, 0, 0, newYork).Unix(), "amount": 0.5}}
	}
	u.set("chart/AAPL", yahooDays("USD", nil, "12-22 341.54", "12-23 342.43", "12-24 344.47"))
	u.set("chart/KO", yahooDays("USD", object{"dividends": event(24)}, "12-23 70", "12-24 69"))
	u.set("chart/OLD", yahooDays("USD", object{"dividends": event(23)}, "12-22 71", "12-23 70", "12-24 69"))
	u.set("chart/SPLT", yahooDays("USD", object{"splits": event(24)}, "12-23 70", "12-24 7"))
	u.set("chart/BRK-B", yahooDays("USD", nil, "12-23 500.12", "12-24 501.25"))
	u.set("chart/GBPX", yahooDays("GBp", nil, "12-23 70", "12-24 71"))
	u.set("chart/HALT", yahooDays("USD", nil, "12-21 70", "12-22 71"))
	want := func(name, symbol string, price float64, want string) {
		t.Helper()
		if got := s.Day(Symbol{true, symbol}, price, USSession(*now, open)).String(); got != want {
			t.Errorf("%s：%s 得到 %q，應為 %q", name, symbol, got, want)
		}
	}
	for _, symbol := range []string{"AAPL", "KO", "OLD", "SPLT", "BRK.B", "GBPX", "HALT", "NONE"} {
		if err := s.RefreshDay(t.Context(), Symbol{true, symbol}); err != nil {
			t.Error(symbol, err)
		}
	}
	check := func(name string) {
		t.Helper()
		want(name, "AAPL", 344.47, "2026-12-24 342.43")
		want(name, "aapl", 344.47, "2026-12-24 342.43")
		want(name, "OLD", 69, "2026-12-24 70") // 昨天除息不影響今天
		want(name, "BRK.B", 501.25, "2026-12-24 500.12")
		want(name+"除息", "KO", 69, "2026-12-24 0")
		want(name+"分割", "SPLT", 7, "2026-12-24 0")
		want(name+"不是美元", "GBPX", 71, " 0")
		want(name+"停牌", "HALT", 71, "2026-12-22 0")
		want(name+"查無代號", "NONE", 1, " 0")
	}
	check("盤中")
	want("還沒更新的現價", "AAPL", 342.43, "2026-12-23 0")
	// 更新股價時查到的新價格，不必重抓收盤價。
	u.set("chart/AAPL?range=1d", yahooDays("USD", nil, "12-24 345.5"))
	if _, err := s.USQuote(t.Context(), "AAPL"); err != nil {
		t.Fatal(err)
	}
	want("更新後", "AAPL", 345.5, "2026-12-24 342.43")
	// 休市日、週末，到星期一開盤以前。
	*now = time.Date(2026, 12, 28, 14, 29, 0, 0, time.UTC)
	check("星期一盤前")
	*now = now.Add(time.Minute)
	want("星期一開盤", "AAPL", 344.47, "2026-12-24 0")
}

// 剛開盤時還沒有當天的收盤價，之後要再補查。
func TestUSDayJustOpened(t *testing.T) {
	s, u, now := dayService(time.Date(2026, 12, 24, 14, 31, 0, 0, time.UTC))
	open := func(day time.Time) bool { return day.Weekday() != time.Saturday && day.Weekday() != time.Sunday }
	aapl := Symbol{true, "AAPL"}
	day := func() string { return s.Day(aapl, 344, USSession(*now, open)).String() }
	u.set("chart/AAPL", yahooDays("USD", nil, "12-22 341", "12-23 342"))
	u.set("chart/AAPL?range=1d", yahooDays("USD", nil, "12-24 344"))
	if _, err := s.USQuote(t.Context(), "AAPL"); err != nil {
		t.Fatal(err)
	}
	if err := s.RefreshDay(t.Context(), aapl); err != nil || day() != "2026-12-24 0" {
		t.Errorf("還沒有當天資料時得到 %s（%v）", day(), err)
	}
	*now = now.Add(dayRetry)
	if !s.DayStale(aapl, USSession(*now, open)) {
		t.Error("應該要再補查")
	}
	u.set("chart/AAPL", yahooDays("USD", nil, "12-22 341", "12-23 342", "12-24 345"))
	if err := s.RefreshDay(t.Context(), aapl); err != nil || day() != "2026-12-24 342" {
		t.Errorf("補查後得到 %s（%v）", day(), err)
	}
	if *now = now.Add(dayRetry); s.DayStale(aapl, USSession(*now, open)) {
		t.Error("已經知道就不用再查")
	}
}

func TestDayMemoryLimit(t *testing.T) {
	s, _, now := dayService(taiwanTime("2026-12-24", "10:00"))
	for i := range maxDays + 5 {
		*now = now.Add(time.Millisecond)
		s.days.record(tw(fmt.Sprint(i)), *now)
	}
	if len(s.days.records) != maxDays || s.days.records[tw("4")] != nil || s.days.records[tw("5")] == nil {
		t.Errorf("記住 %d 檔，應移除最舊的", len(s.days.records))
	}
}
