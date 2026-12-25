package push

import (
	"context"
	"io"
	"net/http"
	"net/netip"
	"testing"
	"time"
)

type reviewTrip func(*http.Request) (*http.Response, error)

func (f reviewTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// 各瀏覽器真實的端點格式（識別碼是假的），送出的主機與路徑都不能變。
func TestReviewRealEndpointShapes(t *testing.T) {
	for endpoint, want := range map[string]string{
		"https://fcm.googleapis.com/fcm/send/dQw4w9WgXcQ:APA91bH-abc_DEF123":           "",
		"https://fcm.googleapis.com/wp/dQw4w9WgXcQ:APA91bH-abc_DEF123":                 "",
		"https://android.googleapis.com/gcm/send/APA91bHabc":                           "",
		"https://updates.push.services.mozilla.com/wpush/v2/gAAAAABnabc-_def==":        "",
		"https://updates.push.services.mozilla.com/push/v1/gAAAAABn":                   "",
		"https://web.push.apple.com/QGuQyavXutnMH-abc_def":                             "",
		"https://api.push.apple.com/3/device/abc":                                      "",
		"https://wns2-par02p.notify.windows.com/w/?token=BQYAAACabc%2bdef%2fghi%3d%3d": "",
		"https://sg2p.notify.windows.com/w/?token=AwYAAAB&x=1":                         "",
		"https://fcm.googleapis.com:443/fcm/send/x:y":                                  "https://fcm.googleapis.com/fcm/send/x:y",
		"https://FCM.googleapis.com/fcm/send/x:y":                                      "https://fcm.googleapis.com/fcm/send/x:y",
	} {
		if want == "" {
			want = endpoint
		}
		s := New(deps(nil, nil))
		s.resolve = func(context.Context, string, time.Duration) []netip.Addr {
			return []netip.Addr{netip.MustParseAddr("8.8.8.8")}
		}
		sent := ""
		s.connect = func(netip.Addr) http.RoundTripper {
			return reviewTrip(func(r *http.Request) (*http.Response, error) {
				_, _ = io.Copy(io.Discard, r.Body)
				sent = "https://" + r.URL.Host + r.URL.RequestURI()
				return &http.Response{StatusCode: 201, Body: http.NoBody, Header: http.Header{}}, nil
			})
		}
		if err := s.send(t.Context(), testKeys, subscription{endpoint, validKey, validAuth}, []byte("x")); err != nil || sent != want {
			t.Errorf("%s\n送到 %s，錯誤 %v", endpoint, sent, err)
		}
	}
}
