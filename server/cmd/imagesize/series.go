package main

import (
	"bufio"
	"encoding/json/v2"
	"errors"
	"io"
	"slices"
	"time"
)

type observationRecord struct {
	Revision    string      `json:"revision"`
	CompletedAt time.Time   `json:"completedAt"`
	Image       measurement `json:"image"`
}

type summary struct {
	Revision    string   `json:"revision"`
	Platform    string   `json:"platform"`
	Compression string   `json:"compression"`
	Layers      [3]int   `json:"layers"`
	Sizes       [3]int64 `json:"sizes"`
	MedianBytes int64    `json:"medianBytes"`
}

func (m measurement) validFor(arch string) bool {
	if m.OS != "linux" || m.Arch != arch || m.Compression != "gzip" ||
		m.Layers == 0 || m.Layers != len(m.LayerBytes) || m.CompressedBytes <= 0 {
		return false
	}
	// Subtract bounded positive sizes so an overflowing sum cannot pass.
	remaining := m.CompressedBytes
	for _, n := range m.LayerBytes {
		if n <= 0 || n > remaining {
			return false
		}
		remaining -= n
	}
	return remaining == 0
}

// Builds run serially. Equal byte counts are expected on cache hits, but
// a copied record or an earlier completion cannot stand in for a new run.
func summarize(input io.Reader, arch, revision string) (summary, error) {
	result := summary{Revision: revision, Platform: "linux/" + arch, Compression: "gzip"}
	lines := bufio.NewScanner(input)
	var previous time.Time
	for i := range result.Sizes {
		var record observationRecord
		if !lines.Scan() || json.Unmarshal(lines.Bytes(), &record, json.RejectUnknownMembers(true)) != nil {
			return summary{}, errors.New("expected three image records")
		}
		if record.Revision != revision || !record.CompletedAt.After(previous) || !record.Image.validFor(arch) {
			return summary{}, errors.New("invalid, mismatched or repeated image measurement")
		}
		previous = record.CompletedAt
		result.Layers[i] = record.Image.Layers
		result.Sizes[i] = record.Image.CompressedBytes
	}
	if lines.Scan() || lines.Err() != nil {
		return summary{}, errors.New("unexpected or unreadable image data")
	}
	sizes := result.Sizes
	slices.Sort(sizes[:])
	result.MedianBytes = sizes[1]
	return result, nil
}
