// Command imagesize measures a single-platform OCI archive from BuildKit.
// Stream from stdin, without unpacking the image or loading it into Docker.
package main

import (
	"archive/tar"
	"bufio"
	"compress/gzip"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json/v2"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"runtime"
	"strings"
	"time"
)

type descriptor struct {
	Digest    string `json:"digest"`
	Size      int64  `json:"size"`
	MediaType string `json:"mediaType"`
}

type document struct {
	SchemaVersion int `json:"schemaVersion"`
	RootFS        struct {
		Type    string   `json:"type"`
		DiffIDs []string `json:"diff_ids"`
	} `json:"rootfs"`
	Manifests []descriptor `json:"manifests"`
	Config    descriptor   `json:"config"`
	Layers    []descriptor `json:"layers"`
	OS        string       `json:"os"`
	Arch      string       `json:"architecture"`
}

type measurement struct {
	OS              string  `json:"os"`
	Arch            string  `json:"arch"`
	Compression     string  `json:"compression"`
	Layers          int     `json:"layers"`
	CompressedBytes int64   `json:"compressedBytes"`
	LayerBytes      []int64 `json:"layerBytes,omitempty"`
}

// A manifest identifies the compressed blob. The config identifies the
// uncompressed tar stream by DiffID, in filesystem order. Read through EOF
// to verify the gzip trailer without storing or extracting any files.
func layerDiffID(r io.Reader) string {
	gz, err := gzip.NewReader(r)
	if err != nil {
		return ""
	}
	digest := sha256.New()
	// nosemgrep: go.lang.security.decompression_bomb.potential-dos-via-decompression-bomb -- 本機量測工具，只讀自己建置的映像，邊讀邊算雜湊，不保留內容
	_, readErr := io.Copy(digest, gz)
	if closeErr := gz.Close(); readErr != nil || closeErr != nil {
		return ""
	}
	return fmt.Sprintf("sha256:%x", digest.Sum(nil))
}

func gzipLayer(mediaType string) bool {
	return mediaType == "application/vnd.oci.image.layer.v1.tar+gzip" ||
		mediaType == "application/vnd.oci.image.layer.nondistributable.v1.tar+gzip"
}

func measure(input io.Reader, arch string) (measurement, error) {
	files := map[string]int64{}
	diffIDs := map[string]string{}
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
			diffIDs[key] = layerDiffID(reader)
		} else if h.Size <= 1<<20 {
			var doc document
			if json.UnmarshalRead(reader, &doc) == nil {
				metadata[key] = doc
			}
		}
		// nosemgrep: go.lang.security.decompression_bomb.potential-dos-via-decompression-bomb -- 讀的是未解壓的封存內容，直接丟棄，不佔記憶體
		if _, err := io.Copy(io.Discard, reader); err != nil {
			return measurement{}, err
		}
		if key != "index.json" && key != fmt.Sprintf("sha256:%x", digest.Sum(nil)) {
			return measurement{}, errors.New("blob digest mismatch")
		}
	}
	index := metadata["index.json"]
	if index.SchemaVersion != 2 || len(index.Manifests) != 1 {
		return measurement{}, errors.New("expected one OCI manifest")
	}
	manifest := index.Manifests[0]
	image := metadata[manifest.Digest]
	if manifest.MediaType != "application/vnd.oci.image.manifest.v1+json" || image.SchemaVersion != 2 ||
		image.Config.MediaType != "application/vnd.oci.image.config.v1+json" {
		return measurement{}, errors.New("expected OCI image manifest and config")
	}
	if manifest.Size != files[manifest.Digest] || image.Config.Size != files[image.Config.Digest] {
		return measurement{}, errors.New("manifest or config size mismatch")
	}
	config := metadata[image.Config.Digest]
	if config.OS != "linux" || config.Arch != arch || len(image.Layers) == 0 {
		return measurement{}, errors.New("expected a Linux image for the requested architecture")
	}
	if config.RootFS.Type != "layers" || len(config.RootFS.DiffIDs) != len(image.Layers) {
		return measurement{}, errors.New("root filesystem does not match the layer count")
	}
	result := measurement{OS: config.OS, Arch: config.Arch, Compression: "gzip", Layers: len(image.Layers)}
	for i, layer := range image.Layers {
		if diffIDs[layer.Digest] == "" || !gzipLayer(layer.MediaType) || files[layer.Digest] != layer.Size || layer.Size <= 0 {
			return measurement{}, errors.New("invalid gzip layer")
		}
		if diffIDs[layer.Digest] != config.RootFS.DiffIDs[i] {
			return measurement{}, fmt.Errorf("root filesystem mismatch at layer %d", i+1)
		}
		result.LayerBytes = append(result.LayerBytes, layer.Size)
		result.CompressedBytes += layer.Size
	}
	return result, nil
}

func run(input io.Reader, output io.Writer, arch, revision string, replay bool) error {
	if revision != "" || replay {
		if _, err := hex.DecodeString(revision); len(revision) != 40 || err != nil || strings.ToLower(revision) != revision {
			return errors.New("expected a full lowercase Git commit ID")
		}
	}
	var report any
	if replay {
		result, err := summarize(input, arch, revision)
		if err != nil {
			return err
		}
		report = result
	} else {
		size, err := measure(input, arch)
		if err != nil {
			return err
		}
		if revision == "" {
			size.LayerBytes = nil // Preserve the original single-image output.
			report = size
		} else {
			report = observationRecord{Revision: revision, CompletedAt: time.Now().UTC(), Image: size}
		}
	}
	if err := json.MarshalWrite(output, report); err != nil {
		return err
	}
	_, err := fmt.Fprintln(output)
	return err
}

func main() {
	arch := flag.String("arch", runtime.GOARCH, "expected Linux image architecture")
	revision := flag.String("revision", "", "record the full source commit ID and compressed layer sizes")
	replay := flag.Bool("summary", false, "verify three JSON lines for -revision instead of reading an OCI archive")
	flag.Parse()
	if flag.NArg() != 0 {
		fmt.Fprintln(os.Stderr, "expected input on stdin")
		os.Exit(2)
	}
	if err := run(os.Stdin, os.Stdout, *arch, *revision, *replay); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
