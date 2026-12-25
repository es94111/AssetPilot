package mcpauth

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestConnectionGrantDeadline(t *testing.T) {
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	id := s.newClient(t, nil)["client_id"].(string)
	tokens := s.newTokens(t, "u1", id)
	path := "/api/user/mcp-oauth-connections/" + id
	patch := func(body object, want int) {
		t.Helper()
		status, _, _ := s.send(t, newRequest("PATCH", path, "u1", body))
		if status != want {
			t.Fatalf("patch: %d want %d", status, want)
		}
	}
	patch(object{"readTools": []string{"create_transaction"}}, 400)
	patch(object{"allowCreate": true, "readTools": []string{"list_tags"}, "expiresAt": start.Add(time.Minute).Format(time.RFC3339)}, 200)
	c := s.works(t, tokens["access_token"])
	if c == nil || !c.AllowCreate || c.ReadTools == nil || len(*c.ReadTools) != 1 || (*c.ReadTools)[0] != "list_tags" {
		t.Fatal("grant did not take effect")
	}
	patch(object{"readTools": []string{}}, 200)
	statusList, result, _ := s.send(t, newRequest("GET", "/api/user/mcp-oauth-connections", "u1", nil))
	if statusList != 200 {
		t.Fatal("list", statusList)
	}
	row := result["connections"].([]any)[0].(map[string]any)
	if tools, ok := row["readTools"].([]any); !ok || len(tools) != 0 {
		t.Fatal("list must explicitly return an empty tool selection")
	}
	if c = s.works(t, tokens["access_token"]); c == nil || c.ReadTools == nil || len(*c.ReadTools) != 0 {
		t.Fatal("empty list must deny reads")
	}
	s.forward(time.Minute)
	if s.works(t, tokens["access_token"]) != nil {
		t.Fatal("expired access")
	}
	patch(object{"expiresAt": nil}, 404)
	status, _, _ := s.send(t, newRequest("POST", "/api/oauth/token", "", refreshForm(id, tokens["refresh_token"])))
	if status != 400 {
		t.Fatal("expired refresh", status)
	}
	fresh := s.newTokens(t, "u1", id)
	if s.works(t, tokens["access_token"]) != nil {
		t.Fatal("old access revived")
	}
	if c = s.works(t, fresh["access_token"]); c == nil || c.AllowCreate {
		t.Fatal("fresh grant must be read only")
	}
}
