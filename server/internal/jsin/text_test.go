package jsin

import (
	"math"
	"testing"
)

func TestText(t *testing.T) {
	for _, c := range []struct {
		in   any
		want string
	}{
		{nil, "null"}, {"", ""}, {" a ", " a "}, {true, "true"}, {false, "false"}, {0.0, "0"}, {1.5, "1.5"}, {1e21, "1e+21"}, {1e-7, "1e-7"},
		{math.NaN(), "NaN"}, {math.Inf(1), "Infinity"}, {math.Inf(-1), "-Infinity"},
		{[]any{}, ""}, {[]any{"a", nil, 1.0, []any{"b", false}}, "a,,1,b,false"}, {map[string]any{"a": 1.0}, "[object Object]"},
	} {
		if got := Text(c.in); got != c.want {
			t.Errorf("Text(%v) = %q，應為 %q", c.in, got, c.want)
		}
	}
}
