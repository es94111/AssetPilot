package adminusers_test

import (
	"bytes"
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
)

type nodeAnswer struct {
	Status int    `json:"status"`
	Body   string `json:"body"`
}

// askNode 讓現行 Node 的路由在同一個測試庫依序回答 GET 請求。
func askNode(t *testing.T, s *store.Store, user string, paths []string) []nodeAnswer {
	t.Helper()
	input, err := json.Marshal(paths)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 2*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs",
		"server/testdata/admin-queries.mjs", user)
	cmd.Dir = "../../.."
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=" + testapp.JWTSecret, "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
		// 不讓 Node 順便執行會改變紀錄的自動工作。
		"ASSETPILOT_GO_JOBS=audit-prune,reports,stock-price,push,recurring,stock-recurring,webhook",
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(input), &stderr
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 無法回答：%v\n%s", err, stderr.String())
	}
	var answers []nodeAnswer
	if err := json.Unmarshal(out[bytes.LastIndexByte(bytes.TrimSpace(out), '\n')+1:], &answers); err != nil || len(answers) != len(paths) {
		t.Fatalf("Node 回答 %d 題，應為 %d 題（%v）", len(answers), len(paths), err)
	}
	return answers
}
