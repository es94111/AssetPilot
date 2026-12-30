package push

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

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
	case ledgerNews: // 名稱由邀請的人自己取，寫出來會變成別人能控制的鎖定畫面文字
		a.Title, a.Body, a.Target = "有人邀請你一起記帳", "打開看看是誰的帳本，再決定要不要加入。", "ledgers"
		if strings.HasPrefix(e.Key, joinedKey) {
			a.Title, a.Body = "有人加入了共用帳本", "打開看看是誰。"
		}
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
	temporaryError struct{ reason string } // 對方明確說現在收不下，下次掃描再送
	rejectedError  struct{ reason string } // 裝置的權杖不對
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
// 一支手機出錯不影響其他支，資料庫的錯誤最後一起回傳。
func (s *Service) deliverNative(ctx context.Context, out *result, devices []dbq.PushDevice, a alert) error {
	ctx = context.WithoutCancel(ctx)
	phones := s.phones()
	var errs []error
	for _, d := range devices {
		d, err := s.current(ctx, d)
		if errors.Is(err, pgx.ErrNoRows) { // 等前面的裝置時已經登出或換人登入
			continue
		}
		if err != nil { // 不能確認是誰的手機就不送，留到下次掃描
			out.failed++
			out.postponed++
			errs = append(errs, err)
			continue
		}
		attempt, cancel := context.WithTimeout(ctx, nativeTimeout)
		sandbox, sent := phones[d.Platform].send(attempt, d, a)
		cancel()
		errs = append(errs, s.recordNative(ctx, out, d, sandbox, sent))
	}
	return errors.Join(errs...)
}

// current 重新讀取裝置。已經登出、換人登入或刪除時回傳 pgx.ErrNoRows。
func (s *Service) current(ctx context.Context, d dbq.PushDevice) (dbq.PushDevice, error) {
	ctx, cancel := context.WithTimeout(ctx, writeTimeout)
	defer cancel()
	return dbq.New(s.d.Store.Pool).PushDeviceCurrent(ctx, dbq.PushDeviceCurrentParams{ID: d.ID, Token: d.Token, UserID: d.UserID, Since: s.staleBefore()})
}

// recordNative 記下一支手機的結果。被拒絕的只放進 out.refused，由呼叫端決定要不要累計。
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
	var (
		busy     temporaryError
		setup    setupError
		rejected rejectedError
	)
	switch {
	case errors.As(sent, &rejected):
		out.refused = append(out.refused, d)
		return nil
	case errors.As(sent, &busy):
		out.postponed++
	case !errors.As(sent, &setup):
		out.unknown++
	}
	// 設定錯誤、對方忙碌或斷線，不能算在裝置頭上
	s.d.Log.Warn("手機推播沒有送出", "platform", d.Platform, "err", sent)
	return nil
}

// countRefused 累計權杖被拒絕的次數，太多次就刪除裝置。
func (s *Service) countRefused(ctx context.Context, devices []dbq.PushDevice) error {
	var errs []error
	for _, d := range devices {
		ctx, cancel := context.WithTimeout(ctx, writeTimeout)
		errs = append(errs, dbq.New(s.d.Store.Pool).PushDeviceFailed(ctx, dbq.PushDeviceFailedParams{ID: d.ID, Token: d.Token, MaxFailures: maxFailures}))
		cancel()
	}
	return errors.Join(errs...)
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

// credential 整理環境變數裡的憑證檔。部署平台常多留引號，或不能放多行與引號，
// 所以接受檔案原本的內容或它的 Base64。start 是檔案開頭的文字，看不懂時回傳空字串。
func credential(raw, start string) string {
	raw = textx.Trim(strings.Trim(textx.Trim(raw), `"'`))
	if strings.HasPrefix(raw, start) {
		return raw
	}
	packed := strings.Join(strings.Fields(strings.NewReplacer(`\r`, "", `\n`, "").Replace(raw)), "") // 有些工具每 76 字換一行
	decoded, err := base64.RawStdEncoding.DecodeString(strings.TrimRight(packed, "="))
	if text := textx.Trim(string(decoded)); err == nil && strings.HasPrefix(text, start) {
		return text
	}
	return ""
}
