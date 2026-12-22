// Command imagesize measures a single-platform OCI archive from BuildKit.
// Stream from stdin, without unpacking the image or loading it into Docker.
package main

import (
	"archive/tar"
	"bufio"
	"compress/gzip"
	"crypto/sha256"
	"encoding/json/v2"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"runtime"
	"strings"
)

type descriptor struct {
	Digest    string `json:"digest"`
	Size      int64  `json:"size"`
	MediaType string `json:"mediaType"`
}

type document struct {
	Manifests []descriptor `json:"manifests"`
	Config    descriptor   `json:"config"`
	Layers    []descriptor `json:"layers"`
	OS        string       `json:"os"`
	Arch      string       `json:"architecture"`
}

type measurement struct {
	OS              string `json:"os"`
	Arch            string `json:"arch"`
	Compression     string `json:"compression"`
	Layers          int    `json:"layers"`
	CompressedBytes int64  `json:"compressedBytes"`
}

// Reading through EOF verifies the gzip trailer, including the uncompressed
// size and CRC. A matching OCI digest alone does not validate the gzip stream.
func validGzip(r io.Reader) bool {
	gz, err := gzip.NewReader(r)
	if err != nil {
		return false
	}
	_, readErr := io.Copy(io.Discard, gz)
	closeErr := gz.Close()
	return readErr == nil && closeErr == nil
}

func gzipLayer(mediaType string) bool {
	return mediaType == "application/vnd.oci.image.layer.v1.tar+gzip" ||
		mediaType == "application/vnd.oci.image.layer.nondistributable.v1.tar+gzip"
}

func measure(input io.Reader, arch string) (measurement, error) {
	files := map[string]int64{}
	compressed := map[string]bool{}
	metadata := map[string]document{}
	tr := tar.NewReader(input)
	for {
		h, err := tr.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return measurement{}, err
		}
		if h.Typeflag != tar.TypeReg {
			continue
		}
		name := strings.TrimPrefix(h.Name, "./")
		if name != "index.json" && !strings.HasPrefix(name, "blobs/sha256/") {
			continue
		}
		key := strings.Replace(name, "blobs/sha256/", "sha256:", 1)
		if _, exists := files[key]; exists {
			return measurement{}, errors.New("duplicate archive member")
		}
		files[key] = h.Size
		digest := sha256.New()
		reader := bufio.NewReader(io.TeeReader(tr, digest))
		header, _ := reader.Peek(3)
		// Stream each candidate layer once. Only retain the validation result.
		if string(header) == "\x1f\x8b\x08" {
			compressed[key] = validGzip(reader)
		} else if h.Size <= 1<<20 {
			var doc document
			if json.UnmarshalRead(reader, &doc) == nil {
				metadata[key] = doc
			}
		}
		if _, err := io.Copy(io.Discard, reader); err != nil {
			return measurement{}, err
		}
		if key != "index.json" && key != fmt.Sprintf("sha256:%x", digest.Sum(nil)) {
			return measurement{}, errors.New("blob digest mismatch")
		}
	}
	index := metadata["index.json"]
	if len(index.Manifests) != 1 {
		return measurement{}, errors.New("expected one OCI manifest")
	}
	manifest := index.Manifests[0]
	image := metadata[manifest.Digest]
	if manifest.Size != files[manifest.Digest] || image.Config.Size != files[image.Config.Digest] {
		return measurement{}, errors.New("manifest or config size mismatch")
	}
	config := metadata[image.Config.Digest]
	if config.OS != "linux" || config.Arch != arch || len(image.Layers) == 0 {
		return measurement{}, errors.New("expected a Linux image for the requested architecture")
	}
	result := measurement{OS: config.OS, Arch: config.Arch, Compression: "gzip", Layers: len(image.Layers)}
	for _, layer := range image.Layers {
		if !compressed[layer.Digest] || !gzipLayer(layer.MediaType) || files[layer.Digest] != layer.Size || layer.Size <= 0 {
			return measurement{}, errors.New("invalid gzip layer")
		}
		result.CompressedBytes += layer.Size
	}
	return result, nil
}

func main() {
	arch := flag.String("arch", runtime.GOARCH, "expected Linux image architecture")
	flag.Parse()
	size, err := measure(os.Stdin, *arch)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	if err = json.MarshalWrite(os.Stdout, size); err != nil {
		fmt.Fprintln(os.Stderr, "failed to write sizes")
		os.Exit(1)
	}
	fmt.Println()
}
