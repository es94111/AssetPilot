package attachments

import (
	"bytes"
	"image"
	"image/color"
	"image/draw"
	"image/gif"
	"image/jpeg"
	"image/png"
	"math"

	xdraw "golang.org/x/image/draw"
	"golang.org/x/image/tiff"
	"golang.org/x/image/webp"
)

// 和網頁、App 上傳前的壓縮相同。
const (
	maxEdge     = 1600
	jpegQuality = 82
	// 和 sharp 的 limitInputPixels 預設值相同，擋下解開後會用光記憶體的圖片。
	maxPixels = 0x3FFF * 0x3FFF
)

const (
	errImageFormat nodeError = "Input buffer contains unsupported image format"
	errImagePixels nodeError = "Input image exceeds pixel limit"
)

type codec struct {
	config func([]byte) (image.Config, error)
	decode func([]byte) (image.Image, error)
}

var codecs = map[string]codec{
	"image/jpeg": {
		func(b []byte) (image.Config, error) { return jpeg.DecodeConfig(bytes.NewReader(b)) },
		func(b []byte) (image.Image, error) { return jpeg.Decode(bytes.NewReader(b)) },
	},
	"image/png": {
		func(b []byte) (image.Config, error) { return png.DecodeConfig(bytes.NewReader(b)) },
		func(b []byte) (image.Image, error) { return png.Decode(bytes.NewReader(b)) },
	},
	"image/gif": { // 動畫只取第一格，和 sharp 相同
		func(b []byte) (image.Config, error) { return gif.DecodeConfig(bytes.NewReader(b)) },
		func(b []byte) (image.Image, error) { return gif.Decode(bytes.NewReader(b)) },
	},
	"image/webp": {
		func(b []byte) (image.Config, error) { return webp.DecodeConfig(bytes.NewReader(b)) },
		func(b []byte) (image.Image, error) { return webp.Decode(bytes.NewReader(b)) },
	},
	"image/tiff": {
		func(b []byte) (image.Config, error) { return tiff.DecodeConfig(bytes.NewReader(b)) },
		func(b []byte) (image.Image, error) { return tiff.Decode(bytes.NewReader(b)) },
	},
}

// recompress 對應 recompressPhoto：依 EXIF 轉正、最長邊縮到 1600，再存成 JPEG 82。
// 沒有變小就回傳 nil，表示原檔已經壓縮過。
//
// 標準庫與 x/image 不能解 AVIF 和動畫 WebP。這兩種本來就很小，視為已經壓縮。
func recompress(body []byte) ([]byte, error) {
	mimeType, err := detectImage(body)
	if bytes.HasPrefix(body, []byte("II*\x00")) || bytes.HasPrefix(body, []byte("MM\x00*")) {
		mimeType, err = "image/tiff", nil // 早期可以上傳 TIFF
	}
	if mimeType == "image/avif" || mimeType == "image/webp" && animatedWebP(body) {
		return nil, nil
	}
	c, ok := codecs[mimeType]
	if err != nil || !ok {
		return nil, errImageFormat
	}
	config, err := c.config(body)
	if err != nil {
		return nil, err
	}
	if config.Width <= 0 || config.Height <= 0 || int64(config.Width)*int64(config.Height) > maxPixels {
		return nil, errImagePixels
	}
	if config.ColorModel == color.CMYKModel {
		return nil, nil // 標準庫不會套用印刷用的色彩描述檔，覆寫後顏色就救不回來
	}
	source, err := c.decode(body)
	if err != nil {
		return nil, err
	}
	if mimeType == "image/webp" {
		expandRange(source)
	}
	meta := readMetadata(body, mimeType)
	pixels := shrink(source, config.Width, config.Height)
	var out bytes.Buffer
	if err := jpeg.Encode(&out, orient(pixels, meta.orientation), &jpeg.Options{Quality: jpegQuality}); err != nil {
		return nil, err
	}
	compressed := withProfile(out.Bytes(), meta.profile)
	if len(compressed) >= len(body) {
		return nil, nil
	}
	return compressed, nil
}

// expandRange 修正有損 WebP 的顏色。它的亮度只用 16 到 235，x/image 卻原樣放進
// 用滿 0 到 255 的 image.YCbCr，不換算的話整張圖會變淡。
func expandRange(source image.Image) {
	var planes *image.YCbCr
	switch img := source.(type) {
	case *image.YCbCr:
		planes = img
	case *image.NYCbCrA:
		planes = &img.YCbCr
	default: // 無損 WebP 直接存 RGB
		return
	}
	stretch := func(plane []byte, zero, width, out float64) {
		var table [256]byte
		for i := range table {
			table[i] = byte(math.Round(min(255, max(0, (float64(i)-zero)*255/width+out))))
		}
		for i, v := range plane {
			plane[i] = table[v]
		}
	}
	stretch(planes.Y, 16, 219, 0)
	stretch(planes.Cb, 128, 224, 128)
	stretch(planes.Cr, 128, 224, 128)
}

// fit 對應 sharp 的 fit: "inside" 與 withoutEnlargement。
func fit(w, h int) (int, int) {
	longest := max(w, h)
	if longest <= maxEdge {
		return w, h
	}
	scale := func(n int) int { return max(1, int(math.Round(float64(n)*maxEdge/float64(longest)))) }
	return scale(w), scale(h)
}

// lanczos3 是 sharp 縮圖預設的演算法。
var lanczos3 = xdraw.Kernel{Support: 3, At: func(t float64) float64 {
	if t == 0 {
		return 1
	}
	x := math.Pi * t
	return 3 * math.Sin(x) * math.Sin(x/3) / (x * x)
}}

// shrink 把圖片畫到 w × h 的畫布後縮小。結果的顏色已乘上透明度，
// JPEG 不看透明度，所以透明的地方會變成黑色，和 sharp 相同。
//
// 先縮寬、再縮高，而且一次只處理一小條。套件直接縮小時，每個暫存的像素要用
// 32 位元組，手機的 4,800 萬像素照片就要 300 MB。
func shrink(source image.Image, w, h int) *image.RGBA {
	const strip = 64
	b := source.Bounds()
	tw, th := fit(w, h)
	if tw == w && th == h || b.Dx() != w || b.Dy() != h {
		// GIF 的第一格可能比畫布小，要照原本的位置放好。其他格式的範圍都從原點開始。
		canvas := image.NewRGBA(image.Rect(0, 0, w, h))
		draw.Draw(canvas, b, source, b.Min, draw.Src)
		if tw == w && th == h {
			return canvas
		}
		source, b = canvas, canvas.Bounds()
	}
	narrow := image.NewRGBA(image.Rect(0, 0, tw, h))
	for y := 0; y < h; y += strip {
		end := min(y+strip, h)
		lanczos3.Scale(narrow, image.Rect(0, y, tw, end), source, image.Rect(b.Min.X, b.Min.Y+y, b.Max.X, b.Min.Y+end), draw.Src, nil)
	}
	out := image.NewRGBA(image.Rect(0, 0, tw, th))
	for x := 0; x < tw; x += strip {
		end := min(x+strip, tw)
		lanczos3.Scale(out, image.Rect(x, 0, end, th), narrow, image.Rect(x, 0, end, h), draw.Src, nil)
	}
	return out
}

// orient 依 EXIF 的方向（1 到 8）轉正。
func orient(src *image.RGBA, orientation int) *image.RGBA {
	if orientation < 2 || orientation > 8 {
		return src
	}
	w, h := src.Rect.Dx(), src.Rect.Dy()
	size := image.Rect(0, 0, w, h)
	if orientation >= 5 {
		size = image.Rect(0, 0, h, w)
	}
	out := image.NewRGBA(size)
	for y := range h {
		for x := range w {
			var tx, ty int
			switch orientation {
			case 2: // 左右相反
				tx, ty = w-1-x, y
			case 3: // 轉 180 度
				tx, ty = w-1-x, h-1-y
			case 4: // 上下相反
				tx, ty = x, h-1-y
			case 5: // 沿左上到右下的對角線翻轉
				tx, ty = y, x
			case 6: // 順時針 90 度
				tx, ty = h-1-y, x
			case 7: // 沿右上到左下的對角線翻轉
				tx, ty = h-1-y, w-1-x
			case 8: // 逆時針 90 度
				tx, ty = y, w-1-x
			}
			copy(out.Pix[out.PixOffset(tx, ty):][:4], src.Pix[src.PixOffset(x, y):][:4])
		}
	}
	return out
}
