package attachments

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"io"
)

// metadata 是重新壓縮時要保留的資訊。標準庫解碼時會丟掉它們。
type metadata struct {
	orientation int
	// profile 是 RGB 色彩描述檔。iPhone 照片使用 Display P3，少了它顏色會變淡。
	// sharp 會把顏色換算成 sRGB，這裡改成原樣附在新檔案裡，看起來相同。
	profile []byte
}

const (
	maxProfile = 4 << 20
	exifHeader = "Exif\x00\x00"
	iccHeader  = "ICC_PROFILE\x00"
)

// readMetadata 讀不懂的內容一律略過，圖片本身能不能用由解碼器決定。
func readMetadata(b []byte, mimeType string) metadata {
	var exif, icc []byte
	switch mimeType {
	case "image/jpeg":
		exif, icc = jpegMetadata(b)
	case "image/png":
		exif, icc = pngMetadata(b)
	case "image/webp":
		for chunk := range riffChunks(b) {
			switch chunk.name {
			case "EXIF":
				exif = chunk.data
			case "ICCP":
				icc = chunk.data
			}
		}
	case "image/tiff":
		exif = b
	}
	m := metadata{orientation: orientation(bytes.TrimPrefix(exif, []byte(exifHeader)))}
	if len(icc) >= 128 && string(icc[16:20]) == "RGB " {
		m.profile = icc
	}
	return m
}

func jpegMetadata(b []byte) (exif, icc []byte) {
	for i := 2; i+4 <= len(b) && b[i] == 0xff; {
		marker := b[i+1]
		if marker == 0xff { // 補位
			i++
			continue
		}
		end := i + 2 + int(binary.BigEndian.Uint16(b[i+2:]))
		if marker == 0xda || end < i+4 || end > len(b) {
			break
		}
		data := b[i+4 : end]
		switch {
		case marker == 0xe1 && exif == nil && bytes.HasPrefix(data, []byte(exifHeader)):
			exif = data
		case marker == 0xe2 && bytes.HasPrefix(data, []byte(iccHeader)) && len(data) > len(iccHeader)+2:
			icc = append(icc, data[len(iccHeader)+2:]...) // 太大的描述檔會依序分成好幾段
		}
		i = end
	}
	return exif, icc
}

func pngMetadata(b []byte) (exif, icc []byte) {
	for i := 8; i+12 <= len(b); {
		size := int64(binary.BigEndian.Uint32(b[i:]))
		if size > int64(len(b)-i-12) {
			break
		}
		name, data := string(b[i+4:i+8]), b[i+8:i+8+int(size)]
		switch name {
		case "eXIf":
			exif = data
		case "iCCP": // 名稱、0、壓縮方式，接著是 zlib
			if n := bytes.IndexByte(data, 0); n >= 0 && n+2 <= len(data) {
				if z, err := zlib.NewReader(bytes.NewReader(data[n+2:])); err == nil {
					if icc, err = io.ReadAll(io.LimitReader(z, maxProfile+1)); err != nil || len(icc) > maxProfile {
						icc = nil
					}
				}
			}
		}
		i += 12 + int(size)
	}
	return exif, icc
}

type riffChunk struct {
	name string
	data []byte
}

func riffChunks(b []byte) func(func(riffChunk) bool) {
	return func(yield func(riffChunk) bool) {
		for i := 12; i+8 <= len(b); {
			size := int64(binary.LittleEndian.Uint32(b[i+4:]))
			if size > int64(len(b)-i-8) {
				return
			}
			if !yield(riffChunk{string(b[i : i+4]), b[i+8 : i+8+int(size)]}) {
				return
			}
			i += 8 + int(size) + int(size&1)
		}
	}
}

func animatedWebP(b []byte) bool {
	for chunk := range riffChunks(b) {
		if chunk.name == "ANIM" || chunk.name == "ANMF" {
			return true
		}
	}
	return false
}

// orientation 從 TIFF 結構的第一個目錄讀取方向（標籤 274），沒有時回傳 1。
func orientation(b []byte) int {
	if len(b) < 8 {
		return 1
	}
	var order binary.ByteOrder
	switch string(b[:4]) {
	case "II*\x00":
		order = binary.LittleEndian
	case "MM\x00*":
		order = binary.BigEndian
	default:
		return 1
	}
	start := int64(order.Uint32(b[4:]))
	if start+2 > int64(len(b)) {
		return 1
	}
	entries := b[start+2:]
	for range order.Uint16(b[start:]) {
		if len(entries) < 12 {
			break
		}
		if order.Uint16(entries) == 274 && order.Uint16(entries[2:]) == 3 {
			return int(order.Uint16(entries[8:]))
		}
		entries = entries[12:]
	}
	return 1
}

// withProfile 把色彩描述檔接在 JPEG 開頭之後，每段最多 65,519 位元組。
func withProfile(jpeg, profile []byte) []byte {
	const most = 65535 - 2 - len(iccHeader) - 2
	parts := (len(profile) + most - 1) / most
	if parts == 0 || parts > 255 {
		return jpeg
	}
	out := append([]byte{}, jpeg[:2]...)
	for i := range parts {
		part := profile[i*most : min((i+1)*most, len(profile))]
		out = append(out, 0xff, 0xe2)
		out = binary.BigEndian.AppendUint16(out, uint16(2+len(iccHeader)+2+len(part)))
		out = append(append(out, iccHeader...), byte(i+1), byte(parts))
		out = append(out, part...)
	}
	return append(out, jpeg[2:]...)
}
