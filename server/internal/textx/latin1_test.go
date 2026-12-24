package textx

import "testing"

func TestFromLatin1(t *testing.T) {
	for in, want := range map[string]string{"": "", "abc": "abc", "a\xff\x00": "aÿ\x00", "é": "Ã©"} {
		if got := FromLatin1(in); got != want {
			t.Errorf("FromLatin1(%q) = %q，應為 %q", in, got, want)
		}
	}
}
