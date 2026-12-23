package backup

import (
	"crypto/cipher"
	"crypto/subtle"
	"encoding/binary"
	"io"
)

// 標準庫的 AES-256-GCM 要整份放進記憶體才能加解密。這裡用標準庫的 CTR 加解密，
// 驗證標籤則把每一段交給標準庫計算，再用下面的乘法接起來，結果和一次算完相同。

const (
	gcmChunk = 64 << 10
	tagBytes = 16
)

// element 是 GCM 使用的 GF(2^128) 元素，[0] 是前 8 個位元組。
type element [2]uint64

func toElement(b []byte) element {
	return element{binary.BigEndian.Uint64(b), binary.BigEndian.Uint64(b[8:])}
}

func (x element) xor(y element) element { return element{x[0] ^ y[0], x[1] ^ y[1]} }

// mul 是 NIST SP 800-38D 的演算法 1。執行時間和內容無關，每 64 KiB 才用到幾次。
func (x element) mul(y element) element {
	var z element
	for i := range 128 {
		mask := -(x[i/64] >> (63 - i%64) & 1)
		z[0] ^= y[0] & mask
		z[1] ^= y[1] & mask
		carry := -(y[1] & 1)
		y[1] = y[1]>>1 | y[0]<<63
		y[0] = y[0]>>1 ^ carry&(0xe1<<56)
	}
	return z
}

func lengths(aad, text int64) element { return element{uint64(aad) * 8, uint64(text) * 8} }

// gcmStream 依序處理一份檔案，nonce 只能用來加密一次。
type gcmStream struct {
	cipher.Stream
	aead  cipher.AEAD
	nonce []byte
	mask  element
	h     element
	// sum 是到目前為止的 GHASH 再乘一次 h。標準庫算出的標籤也多乘一次，兩者才接得起來。
	sum       element
	fullPower element // h 的 gcmChunk/16 次方
	aad, text int64
}

func newGCMStream(block cipher.Block, nonce, aad []byte) (*gcmStream, error) {
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	var zero, first, encrypted [16]byte
	copy(first[:], nonce)
	first[15] = 1
	s := &gcmStream{aead: aead, nonce: nonce, aad: int64(len(aad))}
	block.Encrypt(encrypted[:], zero[:])
	s.h = toElement(encrypted[:])
	block.Encrypt(encrypted[:], first[:])
	s.mask = toElement(encrypted[:])
	first[15] = 2 // 第 1 個計數留給標籤
	s.Stream = cipher.NewCTR(block, first[:])
	s.fullPower = s.power(gcmChunk / 16)
	s.absorb(aad)
	return s, nil
}

func (s *gcmStream) power(n int) element {
	result, base := element{1 << 63}, s.h // 1 << 63 是乘法的單位元素
	for ; n > 0; n >>= 1 {
		if n&1 == 1 {
			result = result.mul(base)
		}
		base = base.mul(base)
	}
	return result
}

// absorb 把一段內容算進標籤。
func (s *gcmStream) absorb(p []byte) {
	power := s.fullPower
	if len(p) != gcmChunk {
		power = s.power((len(p) + 15) / 16)
	}
	part := toElement(s.aead.Seal(nil, s.nonce, nil, p)).xor(s.mask)
	s.sum = s.sum.mul(power).xor(part).xor(lengths(int64(len(p)), 0).mul(s.h))
}

// ciphertext 加入一段密文。只有最後一段可以不是 gcmChunk。
func (s *gcmStream) ciphertext(p []byte) {
	s.absorb(p)
	s.text += int64(len(p))
}

func (s *gcmStream) tag() []byte {
	t := s.sum.xor(lengths(s.aad, s.text).mul(s.h)).xor(s.mask)
	return binary.BigEndian.AppendUint64(binary.BigEndian.AppendUint64(nil, t[0]), t[1])
}

// sealWriter 寫出「檔頭、標籤、密文」。標籤在密文前面卻最後才算得出來，所以要能回頭補寫。
type sealWriter struct {
	dst    io.WriteSeeker
	stream *gcmStream
	header int64
	buf    []byte
}

// newSealWriter 先寫檔頭與標籤的空位。dst 要在檔案開頭。
func newSealWriter(dst io.WriteSeeker, stream *gcmStream, header []byte) (*sealWriter, error) {
	if _, err := dst.Write(append(header[:len(header):len(header)], make([]byte, tagBytes)...)); err != nil {
		return nil, err
	}
	return &sealWriter{dst: dst, stream: stream, header: int64(len(header)), buf: make([]byte, 0, gcmChunk)}, nil
}

func (w *sealWriter) Write(p []byte) (int, error) {
	n := len(p)
	for len(p) > 0 {
		free := min(len(p), gcmChunk-len(w.buf))
		w.buf = append(w.buf, p[:free]...)
		p = p[free:]
		if len(w.buf) == gcmChunk {
			if err := w.flush(); err != nil {
				return 0, err
			}
		}
	}
	return n, nil
}

func (w *sealWriter) flush() error {
	if len(w.buf) == 0 {
		return nil
	}
	w.stream.XORKeyStream(w.buf, w.buf)
	w.stream.ciphertext(w.buf)
	_, err := w.dst.Write(w.buf)
	w.buf = w.buf[:0]
	return err
}

// Close 補上標籤並回到檔案結尾，不會關閉 dst。沒有呼叫就是無效的檔案。
func (w *sealWriter) Close() error {
	if err := w.flush(); err != nil {
		return err
	}
	if _, err := w.dst.Seek(w.header, io.SeekStart); err != nil {
		return err
	}
	if _, err := w.dst.Write(w.stream.tag()); err != nil {
		return err
	}
	_, err := w.dst.Seek(0, io.SeekEnd)
	return err
}

// openSealed 驗證整份檔案，通過後回傳可以重複從頭解密的來源。
// 呼叫端已經確認檔案比檔頭加標籤長。aad 是要驗證的檔頭內容，headerLen 是檔頭長度。
func openSealed(src io.ReaderAt, size int64, block cipher.Block, nonce, aad []byte, headerLen int64) (SQLSource, error) {
	check, err := newGCMStream(block, nonce, aad)
	if err != nil {
		return nil, err
	}
	want := make([]byte, tagBytes)
	if _, err := src.ReadAt(want, headerLen); err != nil {
		return nil, err
	}
	start := headerLen + tagBytes
	body := func() *io.SectionReader { return io.NewSectionReader(src, start, size-start) }
	buf, r := make([]byte, gcmChunk), body()
	for {
		n, err := io.ReadFull(r, buf)
		if n > 0 {
			check.ciphertext(buf[:n])
		}
		if err == io.EOF || err == io.ErrUnexpectedEOF { //nolint:errorlint // io.ReadFull 直接回傳這兩個值
			break
		}
		if err != nil {
			return nil, err
		}
	}
	if subtle.ConstantTimeCompare(check.tag(), want) != 1 {
		return nil, ErrDecryption
	}
	return func() (io.ReadCloser, error) {
		s, err := newGCMStream(block, nonce, aad)
		if err != nil {
			return nil, err
		}
		return io.NopCloser(cipher.StreamReader{S: s.Stream, R: body()}), nil
	}, nil
}
