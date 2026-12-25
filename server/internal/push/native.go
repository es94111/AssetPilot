package push

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"time"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// 這個檔案把通知送到手機 App：Android 經過 Google 的 FCM，iPhone 直接送到 Apple 的 APNs。
//
// 憑證屬於發行 App 的人。沒有設定時，那個平台的 App 會顯示這個網站沒有開放手機通知。

// 手機的平台，也是 push_devices.platform 的值。
const (
	android = "android"
	ios     = "ios"
)

const (
	nativeTTL     = 12 * time.Hour // 手機離線超過這麼久就不用再送，和瀏覽器推播相同
	nativeTimeout = 15 * time.Second
	longestWait   = 30 * time.Second // 對方要求等更久時，這一則就放棄
	defaultWait   = 10 * time.Second // Google 與 Apple 都要求暫時失敗後至少等這麼久
)

// alert 是送到手機 App 的內容。
//
// 文字會經過 Google 或 Apple，也會出現在鎖定畫面，所以只說是哪一類的事，不放金額、帳戶、分類或股票名稱。
type alert struct {
	Title, Body string
	Target      string // App 要打開哪一頁，見 mobile/lib/platform/push_service.dart
	Channel     string // Android 的通知頻道，也是 iPhone 的分組
	Tag         string // 同一則重送時會取代，不會變成兩則
}

// alert 是這個事件在手機上的樣子。手機裝置綁定登入，換人登入就收不到，所以可以比瀏覽器推播說得清楚一點。
func (e Event) alert() alert {
	a := alert{Channel: e.Category, Tag: e.notification().Tag}
	switch e.Category {
	case billDue:
		a.Title, a.Body, a.Target = "信用卡今天結帳", "這一期的消費整理好了，打開看看要繳多少。", "accounts"
	case budgetExceeded:
		a.Title, a.Body, a.Target = "有一項預算超過了", "打開看看是哪一項，需要的話可以調整。", "budget"
	default:
		a.Title, a.Body, a.Target = "今天有股利", "打開看看是哪一檔，記得確認有沒有入帳。", "dividends"
	}
	return a
}

func testAlert() alert {
	return alert{"測試通知", "看到這一則，代表這支手機收得到 AssetPilot 的通知。", "notifications", "test", "test:" + ids.UUID()}
}

// 推播服務拒絕時的分類。文字會存進發送紀錄，不能包含權杖或金鑰。
type (
	goneError      struct{ reason string } // 這台裝置不會再收到，要刪除
	setupError     struct{ reason string } // 憑證或專案設定有問題，和裝置無關
	temporaryError struct {                // 對方忙碌，等一下再送
		reason string
		wait   time.Duration
	}
	rejectedError struct{ reason string } // 其他拒絕，多半是裝置的權杖不對
)

func (e goneError) Error() string      { return "裝置已經不能接收：" + e.reason }
func (e setupError) Error() string     { return "手機推播的設定有問題：" + e.reason }
func (e temporaryError) Error() string { return "推播服務暫時無法接收：" + e.reason }
func (e rejectedError) Error() string  { return "推播服務拒絕：" + e.reason }

// native 是一個平台的發送方式。sandbox 只有 iPhone 用到，回傳實際收下的環境。
type native interface {
	send(ctx context.Context, d dbq.PushDevice, a alert) (sandbox int64, err error)
}

// phones 列出設定好的平台。
func (s *Service) phones() map[string]native {
	out := map[string]native{}
	if s.fcm != nil {
		out[android] = s.fcm
	}
	if s.apns != nil {
		out[ios] = s.apns
	}
	return out
}

// devicesOf 列出要送的手機：登入沒有被撤銷，而且那個平台有設定憑證。
func (s *Service) devicesOf(ctx context.Context, userID string) ([]dbq.PushDevice, error) {
	phones := s.phones()
	if len(phones) == 0 {
		return nil, nil
	}
	rows, err := dbq.New(s.d.Store.Pool).PushDevices(ctx, dbq.PushDevicesParams{UserID: userID, Since: s.staleBefore()})
	if err != nil {
		return nil, err
	}
	out := rows[:0]
	for _, row := range rows {
		if phones[row.Platform] != nil {
			out = append(out, row)
		}
	}
	return out, nil
}

// deliverNative 逐一送到每支手機，並更新裝置的狀態。開始後不隨請求或關機取消，和 deliver 相同。
func (s *Service) deliverNative(ctx context.Context, out *result, devices []dbq.PushDevice, a alert) error {
	ctx = context.WithoutCancel(ctx)
	phones := s.phones()
	for _, d := range devices {
		sandbox, err := s.sendNative(ctx, phones[d.Platform], d, a)
		if err := s.recordNative(ctx, out, d, sandbox, err); err != nil {
			return err
		}
	}
	return nil
}

// sendNative 送出一則。對方明確說暫時收不下時再試一次；沒有收到回應的不重送，免得變成兩則。
func (s *Service) sendNative(ctx context.Context, to native, d dbq.PushDevice, a alert) (int64, error) {
	for retried := false; ; retried = true {
		attempt, cancel := context.WithTimeout(ctx, nativeTimeout)
		sandbox, err := to.send(attempt, d, a)
		cancel()
		var busy temporaryError
		if retried || !errors.As(err, &busy) || busy.wait > longestWait {
			return sandbox, err
		}
		s.pause(ctx, busy.wait)
	}
}

func (s *Service) recordNative(ctx context.Context, out *result, d dbq.PushDevice, sandbox int64, sent error) error {
	ctx, cancel := context.WithTimeout(ctx, writeTimeout)
	defer cancel()
	q, now := dbq.New(s.d.Store.Pool), s.d.NowMS()
	var gone goneError
	switch {
	case sent == nil:
		out.delivered++
		return q.PushDeviceDelivered(ctx, dbq.PushDeviceDeliveredParams{ID: d.ID, Token: d.Token, Now: now, Sandbox: sandbox})
	case errors.As(sent, &gone):
		out.expired++
		return q.PushDeviceGone(ctx, dbq.PushDeviceGoneParams{ID: d.ID, Token: d.Token})
	}
	out.failed++
	if len(out.reasons) < 3 {
		out.reasons = append(out.reasons, textx.Storable(sent.Error(), 200))
	}
	var rejected rejectedError
	if !errors.As(sent, &rejected) { // 設定錯誤、對方忙碌或斷線，不能算在裝置頭上
		s.d.Log.Warn("手機推播沒有送出", "platform", d.Platform, "err", sent)
		return nil
	}
	return q.PushDeviceFailed(ctx, dbq.PushDeviceFailedParams{ID: d.ID, Token: d.Token, MaxFailures: maxFailures})
}

// reply 是推播服務的回應。
type reply struct {
	status int
	header http.Header
	body   []byte
}

// exchange 送出請求並讀完回應。錯誤只留下種類：網址裡有裝置的權杖，不能寫進紀錄。
func exchange(client *http.Client, req *http.Request) (reply, error) {
	res, err := client.Do(req)
	if errors.Is(err, context.DeadlineExceeded) {
		return reply{}, fmt.Errorf("手機推播超過 %d 秒沒有回應", int(nativeTimeout.Seconds()))
	}
	if err != nil {
		return reply{}, errors.New("手機推播連線失敗")
	}
	defer func() { _ = res.Body.Close() }()
	body, err := io.ReadAll(io.LimitReader(res.Body, 64<<10))
	if err != nil {
		return reply{}, errors.New("手機推播的回應中斷")
	}
	return reply{res.StatusCode, res.Header, body}, nil
}

// retryAfter 是對方要求等多久，沒有說就用 defaultWait。
func retryAfter(h http.Header) time.Duration {
	if seconds, err := strconv.Atoi(h.Get("Retry-After")); err == nil && seconds > 0 {
		return max(time.Duration(min(seconds, 3600))*time.Second, defaultWait)
	}
	return defaultWait
}

// pause 等待一段時間，測試會換掉。
func pause(ctx context.Context, d time.Duration) {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-ctx.Done():
	case <-timer.C:
	}
}
