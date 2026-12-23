package ids

import (
	"regexp"
	"testing"
)

func TestShape(t *testing.T) {
	compact := regexp.MustCompile(`^[0-9a-f]{12}4[0-9a-f]{3}[89ab][0-9a-f]{15}$`)
	dashed := regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`)
	seen := map[string]bool{}
	for range 1000 {
		id, uuid := New(), UUID()
		if !compact.MatchString(id) || !dashed.MatchString(uuid) {
			t.Fatalf("格式不符：%s %s", id, uuid)
		}
		if seen[id] || seen[uuid] {
			t.Fatal("識別碼重複")
		}
		seen[id], seen[uuid] = true, true
	}
}
