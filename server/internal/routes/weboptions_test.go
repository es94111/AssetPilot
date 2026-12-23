package routes

import (
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// 設定頁列出的權限範圍與事件要和伺服器相同，順序就是畫面的順序。
func TestWebOptionsMatchServer(t *testing.T) {
	source, err := os.ReadFile(filepath.Join("..", "..", "..", "lib", "apiIntegrationUi.ts"))
	if err != nil {
		t.Fatal(err)
	}
	options := func(name string) (values []string) {
		_, rest, _ := strings.Cut(string(source), "export const "+name)
		block, _, _ := strings.Cut(rest, "\n];")
		for _, m := range regexp.MustCompile(`value: '([^']+)'`).FindAllStringSubmatch(block, -1) {
			values = append(values, m[1])
		}
		return values
	}
	var scopes []string
	for _, s := range apitoken.Scopes() {
		scopes = append(scopes, string(s))
	}
	events := []string{string(webhooks.TransactionCreated), string(webhooks.TransactionUpdated), string(webhooks.TransactionDeleted)}
	for name, want := range map[string][]string{"API_TOKEN_SCOPE_OPTIONS": scopes, "WEBHOOK_EVENT_OPTIONS": events} {
		if got := options(name); !slices.Equal(got, want) {
			t.Errorf("%s 是 %q，伺服器是 %q", name, got, want)
		}
	}
}
