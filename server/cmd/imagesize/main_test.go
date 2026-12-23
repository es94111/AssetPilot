// Only synthetic OCI archives are needed. These tests never launch Docker.
package main

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"fmt"
	"strings"
	"testing"
)

func sampleOCI(t *testing.T, changeLayer func([]byte) (string, []byte)) ([]byte, int64) {
	t.Helper()
	return sampleRoot(t, changeLayer, "layers", "app", "assets")
}

func sampleRoot(t *testing.T, changeLayer func([]byte) (string, []byte), kind string, contents ...string) ([]byte, int64) {
	t.Helper()
	var archive bytes.Buffer
	tw := tar.NewWriter(&archive)
	put := func(name string, data []byte) {
		t.Helper()
		if err := tw.WriteHeader(&tar.Header{Name: name, Size: int64(len(data)), Mode: 0600}); err != nil {
			t.Fatal(err)
		}
		if _, err := tw.Write(data); err != nil {
			t.Fatal(err)
		}
	}
	blob := func(kind string, data []byte) string {
		t.Helper()
		digest := fmt.Sprintf("%x", sha256.Sum256(data))
		put("blobs/sha256/"+digest, data)
		return fmt.Sprintf(`{"mediaType":"application/vnd.oci.image.%s","digest":"sha256:%s","size":%d}`, kind, digest, len(data))
	}
	var want int64
	layer := func(content string) string {
		t.Helper()
		var buf bytes.Buffer
		gz := gzip.NewWriter(&buf)
		if _, err := gz.Write([]byte(content)); err != nil {
			t.Fatal(err)
		}
		if err := gz.Close(); err != nil {
			t.Fatal(err)
		}
		kind, data := "layer.v1.tar+gzip", buf.Bytes()
		// Compute the descriptor after mutation so digest and size are both valid.
		if changeLayer != nil {
			kind, data = changeLayer(data)
		}
		want += int64(len(data))
		return blob(kind, data)
	}
	var ids []string
	for _, content := range contents {
		ids = append(ids, fmt.Sprintf(`"sha256:%x"`, sha256.Sum256([]byte(content))))
	}
	config := blob("config.v1+json", fmt.Appendf(nil,
		`{"os":"linux","architecture":"arm64","rootfs":{"type":%q,"diff_ids":[%s]}}`, kind, strings.Join(ids, ",")))
	first, second := layer("app"), layer("assets")
	blob("config.v1+json", []byte(`{"unused":"must not count"}`))
	manifest := blob("manifest.v1+json", fmt.Appendf(nil, `{"schemaVersion":2,"config":%s,"layers":[%s,%s]}`, config, first, second))
	put("index.json", fmt.Appendf(nil, `{"schemaVersion":2,"manifests":[%s]}`, manifest))
	if err := tw.Close(); err != nil {
		t.Fatal(err)
	}
	return archive.Bytes(), want
}

func TestCompressedLayers(t *testing.T) {
	input, want := sampleOCI(t, nil)
	got, err := measure(bytes.NewReader(input), "arm64")
	if err != nil {
		t.Fatal(err)
	}
	if got.Layers != 2 || got.CompressedBytes != want || got.Arch != "arm64" || got.OS != "linux" || got.Compression != "gzip" {
		t.Fatalf("got %+v, expected two gzip layers totalling %d bytes", got, want)
	}
}

func TestRejectIncorrectOrCorruptImage(t *testing.T) {
	input, _ := sampleOCI(t, nil)
	if _, err := measure(bytes.NewReader(input), "amd64"); err == nil {
		t.Fatal("measured a different platform")
	}
	tampered := bytes.Clone(input)
	offset := bytes.Index(tampered, []byte{0x1f, 0x8b, 0x08})
	if offset < 0 {
		t.Fatal("fixture lacks compressed data")
	}
	tampered[offset+12] ^= 1
	if _, err := measure(bytes.NewReader(tampered), "arm64"); err == nil {
		t.Fatal("measured a layer with the wrong digest")
	}
	if _, err := measure(bytes.NewReader(input[:offset+12]), "arm64"); err == nil {
		t.Fatal("accepted truncated archive")
	}
}

func TestRejectUncompressedLayerWithGzipLabel(t *testing.T) {
	input, _ := sampleOCI(t, func(data []byte) (string, []byte) {
		return "layer.v1.tar+gzip", fmt.Appendf(nil, "plain text %x", data)
	})
	if _, err := measure(bytes.NewReader(input), "arm64"); err == nil {
		t.Fatal("counted uncompressed layer as gzip")
	}
}

func TestRejectWrongManifestSize(t *testing.T) {
	input, _ := sampleOCI(t, nil)
	// Only change the index, not the manifest or its digest.
	size := bytes.LastIndex(input, []byte(`"size":`))
	if size < 0 {
		t.Fatal("missing descriptor")
	}
	input[size+len(`"size":`)] = '9'
	if _, err := measure(bytes.NewReader(input), "arm64"); err == nil {
		t.Fatal("accepted inconsistent manifest size")
	}
}

func TestRejectInvalidCompressedLayersWithMatchingDescriptors(t *testing.T) {
	for _, tc := range []struct {
		name   string
		change func([]byte) (string, []byte)
	}{
		{"truncated", func(data []byte) (string, []byte) {
			return "layer.v1.tar+gzip", data[:len(data)-1]
		}},
		{"bad checksum", func(data []byte) (string, []byte) {
			data[len(data)-8] ^= 1
			return "layer.v1.tar+gzip", data
		}},
		{"not a layer", func(data []byte) (string, []byte) {
			return "other.v1+gzip", data
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			input, _ := sampleOCI(t, tc.change)
			if _, err := measure(bytes.NewReader(input), "arm64"); err == nil {
				t.Fatal("counted an invalid gzip layer with a matching descriptor")
			}
		})
	}
}

func TestRestrictedOCILayer(t *testing.T) {
	input, want := sampleOCI(t, func(data []byte) (string, []byte) {
		return "layer.nondistributable.v1.tar+gzip", data
	})
	got, err := measure(bytes.NewReader(input), "arm64")
	if err != nil || got.CompressedBytes != want {
		t.Fatalf("got %+v and %v, expected %d compressed bytes", got, err, want)
	}
}

func TestRejectMismatchedRootFS(t *testing.T) {
	for _, tc := range []struct {
		name     string
		kind     string
		contents []string
	}{
		{"wrong order", "layers", []string{"assets", "app"}},
		{"different content", "layers", []string{"app", "other"}},
		{"missing layer", "layers", []string{"app"}},
		{"extra layer", "layers", []string{"app", "assets", "other"}},
		{"wrong root type", "other", []string{"app", "assets"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			archive, _ := sampleRoot(t, nil, tc.kind, tc.contents...)
			var output bytes.Buffer
			if err := run(bytes.NewReader(archive), &output, "arm64", sampleRevision, false); err == nil || output.Len() != 0 {
				t.Fatal("reported an image whose layers do not match its root filesystem")
			}
		})
	}
}

func TestRejectWrongIndexMetadata(t *testing.T) {
	input, _ := sampleOCI(t, nil)
	for _, tc := range [][2]string{
		{`"schemaVersion":2`, `"schemaVersion":1`},
		{"manifest.v1+json", "manifest.v2+json"},
	} {
		// Keep the tar entry size and the referenced blob digests unchanged.
		data := bytes.Clone(input)
		offset := bytes.LastIndex(data, []byte(tc[0]))
		if offset < 0 {
			t.Fatal("missing test descriptor")
		}
		copy(data[offset:], tc[1])
		if _, err := measure(bytes.NewReader(data), "arm64"); err == nil {
			t.Errorf("accepted %s", tc[1])
		}
	}
}
