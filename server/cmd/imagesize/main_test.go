// Only synthetic OCI archives are needed. These tests never launch Docker.
package main

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"fmt"
	"testing"
)

func sampleOCI(t *testing.T, badLayer bool) ([]byte, int64) {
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
		if badLayer {
			return blob("layer.v1.tar+gzip", []byte(content))
		}
		var buf bytes.Buffer
		gz := gzip.NewWriter(&buf)
		if _, err := gz.Write([]byte(content)); err != nil {
			t.Fatal(err)
		}
		if err := gz.Close(); err != nil {
			t.Fatal(err)
		}
		want += int64(buf.Len())
		return blob("layer.v1.tar+gzip", buf.Bytes())
	}
	config := blob("config.v1+json", []byte(`{"os":"linux","architecture":"arm64"}`))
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
	input, want := sampleOCI(t, false)
	got, err := measure(bytes.NewReader(input), "arm64")
	if err != nil {
		t.Fatal(err)
	}
	if got.Layers != 2 || got.CompressedBytes != want || got.Arch != "arm64" || got.OS != "linux" || got.Compression != "gzip" {
		t.Fatalf("got %+v, expected two gzip layers totalling %d bytes", got, want)
	}
}

func TestRejectIncorrectOrCorruptImage(t *testing.T) {
	input, _ := sampleOCI(t, false)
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
	input, _ := sampleOCI(t, true)
	if _, err := measure(bytes.NewReader(input), "arm64"); err == nil {
		t.Fatal("counted uncompressed layer as gzip")
	}
}

func TestRejectWrongManifestSize(t *testing.T) {
	input, _ := sampleOCI(t, false)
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
