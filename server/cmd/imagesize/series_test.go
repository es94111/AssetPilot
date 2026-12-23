package main

import (
	"bytes"
	"encoding/json/v2"
	"fmt"
	"strings"
	"testing"
)

const sampleRevision = "0123456789abcdef0123456789abcdef01234567"

func TestLayerSizesCanBeCheckedIndependently(t *testing.T) {
	archive, total := sampleOCI(t, nil)
	got, err := measure(bytes.NewReader(archive), "arm64")
	if err != nil {
		t.Fatal(err)
	}
	data, err := json.Marshal(got)
	if err != nil {
		t.Fatal(err)
	}
	var detail struct {
		LayerBytes []int64 `json:"layerBytes"`
	}
	if err := json.Unmarshal(data, &detail); err != nil {
		t.Fatal(err)
	}
	if len(detail.LayerBytes) != 2 || detail.LayerBytes[0]+detail.LayerBytes[1] != total {
		t.Fatalf("missing or incorrect compressed layer sizes: %s", data)
	}
}

func observation(second, bytes int) string {
	return fmt.Sprintf(`{"revision":"%s","completedAt":"2026-01-01T00:00:%02dZ","image":{"os":"linux","arch":"arm64","compression":"gzip","layers":2,"compressedBytes":%d,"layerBytes":[10,%d]}}`,
		sampleRevision, second, bytes, bytes-10)
}

func TestThreeBuildMedian(t *testing.T) {
	for _, tc := range []struct {
		sizes [3]int64
		want  int64
	}{
		{[3]int64{312, 101, 209}, 209},
		{[3]int64{110, 110, 110}, 110}, // Independently built images may have identical content.
	} {
		var log strings.Builder
		for i, n := range tc.sizes {
			fmt.Fprintln(&log, observation(i, int(n)))
		}
		got, err := summarize(strings.NewReader(log.String()), "arm64", sampleRevision)
		if err != nil || got.Sizes != tc.sizes || got.MedianBytes != tc.want || got.Platform != "linux/arm64" ||
			got.Revision != sampleRevision || got.Compression != "gzip" || got.Layers != [3]int{2, 2, 2} {
			t.Fatalf("got %+v, %v", got, err)
		}
	}
}

func TestRejectIncompleteOrMixedImageSeries(t *testing.T) {
	first, second, last := observation(1, 30), observation(2, 40), observation(3, 35)
	valid := []string{first, second, last}
	cases := map[string][]string{
		"two":          valid[:2],
		"four":         {first, second, last, observation(4, 60)},
		"copied":       {first, first, last},
		"out of order": {second, first, last},
		"truncated":    {first, second, last[:len(last)-1]},
	}
	for name, fields := range map[string][2]string{
		"different revision":           {sampleRevision, strings.Repeat("a", 40)},
		"different OS":                 {"linux", "darwin"},
		"different architecture":       {"arm64", "amd64"},
		"different compression":        {"gzip", "zstd"},
		"invalid count":                {`"layers":2`, `"layers":1`},
		"missing layers":               {`,"layerBytes":[10,30]`, ""},
		"no layers":                    {`"layers":2,"compressedBytes":40,"layerBytes":[10,30]`, `"layers":0,"compressedBytes":0,"layerBytes":[]`},
		"zero size":                    {"[10,30]", "[0,40]"},
		"negative size":                {"[10,30]", "[-1,41]"},
		"overflow":                     {`"layers":2,"compressedBytes":40,"layerBytes":[10,30]`, `"layers":3,"compressedBytes":40,"layerBytes":[9223372036854775807,9223372036854775807,42]`},
		"changed total outside median": {"[10,30]", "[10,29]"},
		"duplicate field":              {`"os":`, `"os":"linux","os":`},
		"unrecognized data":            {`"os":`, `"notes":"private","os":`},
	} {
		changed := strings.Replace(second, fields[0], fields[1], 1)
		if changed == second {
			t.Fatalf("invalid test case %s", name)
		}
		cases[name] = []string{first, changed, last}
	}
	for name, records := range cases {
		if _, err := summarize(strings.NewReader(strings.Join(records, "\n")), "arm64", sampleRevision); err == nil || strings.Contains(err.Error(), "private") {
			t.Errorf("%s accepted or included raw input in an error", name)
		}
	}
}

func TestImageCommand(t *testing.T) {
	input, want := sampleOCI(t, nil)
	var out bytes.Buffer
	if err := run(bytes.NewReader(input), &out, "arm64", "", false); err != nil {
		t.Fatal(err)
	}
	legacy := fmt.Sprintf(`{"os":"linux","arch":"arm64","compression":"gzip","layers":2,"compressedBytes":%d}`+"\n", want)
	if out.String() != legacy {
		t.Fatalf("legacy output changed: %q", out.String())
	}
	out.Reset()
	if err := run(bytes.NewReader(input), &out, "arm64", sampleRevision, false); err != nil {
		t.Fatal(err)
	}
	var sample observationRecord
	if err := json.Unmarshal(out.Bytes(), &sample, json.RejectUnknownMembers(true)); err != nil {
		t.Fatal(err)
	}
	if sample.Revision != sampleRevision || sample.CompletedAt.IsZero() || !sample.Image.validFor("arm64") || sample.Image.CompressedBytes != want {
		t.Fatalf("unexpected measurement: %+v", sample)
	}
	raw := strings.Join([]string{observation(1, 100), observation(2, 110), observation(3, 105)}, "\n")
	out.Reset()
	if err := run(strings.NewReader(raw), &out, "arm64", sampleRevision, true); err != nil {
		t.Fatal(err)
	}
	var report summary
	if err := json.Unmarshal(out.Bytes(), &report); err != nil || report.MedianBytes != 105 {
		t.Fatalf("unexpected report: %s", out.String())
	}
	for _, rev := range []string{"", "HEAD", sampleRevision[:8], strings.Repeat("z", 40), strings.Repeat("1", 41)} {
		for _, replay := range []bool{true, false} {
			if !replay && rev == "" {
				continue
			}
			out.Reset()
			src := input
			if replay {
				src = []byte(strings.ReplaceAll(raw, sampleRevision, rev))
			}
			if err := run(bytes.NewReader(src), &out, "arm64", rev, replay); err == nil || out.Len() != 0 {
				t.Errorf("invalid revision accepted for replay=%v", replay)
			}
		}
	}
}
