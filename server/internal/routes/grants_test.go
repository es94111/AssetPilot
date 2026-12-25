package routes_test

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestEditGrants(t *testing.T) {
	s := testdb.New(t)
	for _, u := range []string{"u", "other"} {
		testapp.User(t, s, u, "")
	}
	a := testapp.New(t, s, testapp.Options{})
	for _, api := range []bool{true, false} {
		path, kind := "/api/user/mcp-credentials", "credential"
		change := map[string]any{"allowCreate": true, "readTools": []string{"list_tags"}}
		if api {
			path, kind = "/api/user/api-tokens", "token"
			change = map[string]any{"scopes": []string{"accounts:read"}}
		}
		w := a.Do("u", "POST", path, map[string]any{"name": "test", "scopes": []string{"transactions:read"}})
		var created map[string]any
		if w.Code != 201 || json.Unmarshal(w.Body.Bytes(), &created) != nil {
			t.Fatal(w.Code)
		}
		url := path + "/" + created[kind].(map[string]any)["id"].(string)
		check := func(user, method, url string, body any, code int) string {
			t.Helper()
			r := a.Do(user, method, url, body)
			if r.Code != code {
				t.Fatalf("%s %s %s: %d want %d", user, method, url, r.Code, code)
			}
			return r.Body.String()
		}
		change["expiresAt"] = "2027-01-15T00:00:00.000Z"
		check("other", "PATCH", url, change, 404)
		out := check("u", "PATCH", url, change, 200)
		if !strings.Contains(out, "2027-01-15") || !strings.Contains(out, map[bool]string{true: "accounts:read", false: "list_tags"}[api]) {
			t.Fatal("missing changes")
		}
		check("u", "PATCH", url, map[string]any{"expiresAt": "2020-01-01"}, 400)
		check("u", "DELETE", url, nil, 200)
		check("u", "PATCH", url, change, 404)
	}
}
