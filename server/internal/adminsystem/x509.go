package adminsystem

import (
	"crypto/sha256"
	"crypto/x509"
	"encoding/asn1"
	"encoding/base64"
	"errors"
	"fmt"
	"strings"
	"unicode/utf16"
)

// certInfo 對應 getCertInfo，文字格式和 Node 的 X509Certificate 相同。
type certInfo struct {
	Subject        string `json:"subject"`
	Issuer         string `json:"issuer"`
	ValidFrom      string `json:"validFrom"`
	ValidTo        string `json:"validTo"`
	Fingerprint256 string `json:"fingerprint256"`
}

// 這些是 OpenSSL 的錯誤文字，後台會直接顯示。
var (
	errNoStart    = errors.New("error:0480006C:PEM routines::no start line")
	errEndLine    = errors.New("error:04800066:PEM routines::bad end line")
	errBase64     = errors.New("error:04800064:PEM routines::bad base64 decode")
	errWrongTag   = errors.New("error:068000A8:asn1 encoding routines::wrong tag")
	errTooLong    = errors.New("error:0680009B:asn1 encoding routines::too long")
	errHeaderLong = errors.New("error:0680007B:asn1 encoding routines::header too long")
)

// describe 解析 PEM 裡的第一張憑證。
func describe(text string) (certInfo, error) {
	der, err := firstCert(text)
	if err != nil {
		return certInfo{}, err
	}
	size, err := element(der)
	if err != nil {
		return certInfo{}, err
	}
	if rest := der[size:]; len(rest) > 0 {
		if _, err := element(rest); err != nil {
			return certInfo{}, err
		}
	}
	cert, err := x509.ParseCertificate(der[:size])
	if err != nil {
		return certInfo{}, errWrongTag
	}
	const layout = "Jan _2 15:04:05 2006 GMT"
	info := certInfo{ValidFrom: cert.NotBefore.UTC().Format(layout), ValidTo: cert.NotAfter.UTC().Format(layout)}
	sum := sha256.Sum256(cert.Raw)
	info.Fingerprint256 = strings.ReplaceAll(fmt.Sprintf("% X", sum[:]), " ", ":")
	if info.Subject, err = formatName(cert.RawSubject); err != nil {
		return certInfo{}, errWrongTag
	}
	if info.Issuer, err = formatName(cert.RawIssuer); err != nil {
		return certInfo{}, errWrongTag
	}
	return info, nil
}

// firstCert 照 OpenSSL 的規則找出第一段 CERTIFICATE。encoding/pem 會略過壞掉的區段，
// 用它會把 OpenSSL 拒絕的檔案當成正確。
func firstCert(text string) ([]byte, error) {
	lines := strings.Split(text, "\n")
	for i := range lines {
		lines[i] = strings.TrimRightFunc(lines[i], func(r rune) bool { return r <= ' ' })
	}
	for i := 0; i < len(lines); i++ {
		kind, ok := strings.CutPrefix(lines[i], "-----BEGIN ")
		if !ok || len(lines[i]) > 254 { // OpenSSL 一次只讀 254 個字元，整份擠在同一行時找不到開頭
			continue
		}
		if kind, ok = strings.CutSuffix(kind, "-----"); !ok {
			continue
		}
		var body strings.Builder
		for i++; i < len(lines) && !strings.HasPrefix(lines[i], "-----END "); i++ {
			body.WriteString(lines[i])
		}
		if i >= len(lines) || lines[i] != "-----END "+kind+"-----" {
			return nil, errEndLine
		}
		der, err := base64.StdEncoding.DecodeString(body.String())
		if err != nil {
			return nil, errBase64
		}
		if kind == "CERTIFICATE" || kind == "X509 CERTIFICATE" || kind == "TRUSTED CERTIFICATE" {
			return der, nil
		}
	}
	return nil, errNoStart
}

// element 檢查開頭是不是一個完整的 SEQUENCE，回傳它的長度。
func element(der []byte) (int, error) {
	if len(der) == 0 {
		return 0, errWrongTag
	}
	if len(der) < 2 {
		return 0, errHeaderLong
	}
	size, header := int(der[1]), 2
	if size >= 0x80 {
		count := size & 0x7f
		if count > 4 || len(der) < 2+count {
			return 0, errHeaderLong
		}
		size, header = 0, 2+count
		for _, b := range der[2:header] {
			size = size<<8 | int(b)
		}
	}
	switch {
	case size > len(der)-header:
		return 0, errTooLong
	case der[0] != 0x30:
		return 0, errWrongTag
	}
	return header + size, nil
}

// shortNames 是 OpenSSL 對憑證名稱欄位的縮寫，沒有列出的顯示數字代碼。
var shortNames = map[string]string{
	"2.5.4.3": "CN", "2.5.4.4": "SN", "2.5.4.5": "serialNumber", "2.5.4.6": "C", "2.5.4.7": "L", "2.5.4.8": "ST", "2.5.4.9": "street",
	"2.5.4.10": "O", "2.5.4.11": "OU", "2.5.4.12": "title", "2.5.4.13": "description", "2.5.4.15": "businessCategory", "2.5.4.16": "postalAddress",
	"2.5.4.17": "postalCode", "2.5.4.18": "postOfficeBox", "2.5.4.20": "telephoneNumber", "2.5.4.41": "name", "2.5.4.42": "GN", "2.5.4.43": "initials",
	"2.5.4.44": "generationQualifier", "2.5.4.45": "x500UniqueIdentifier", "2.5.4.46": "dnQualifier", "2.5.4.65": "pseudonym",
	"2.5.4.97": "organizationIdentifier", "1.2.840.113549.1.9.1": "emailAddress", "1.2.840.113549.1.9.2": "unstructuredName",
	"0.9.2342.19200300.100.1.1": "UID", "0.9.2342.19200300.100.1.25": "DC",
	"1.3.6.1.4.1.311.60.2.1.1": "jurisdictionL", "1.3.6.1.4.1.311.60.2.1.2": "jurisdictionST", "1.3.6.1.4.1.311.60.2.1.3": "jurisdictionC",
}

type nameAttribute struct {
	Type  asn1.ObjectIdentifier
	Value asn1.RawValue
}

type attributeSET []nameAttribute // 名稱以 SET 結尾，encoding/asn1 才會當成集合

// formatName 每一項一行，同一項有多個值時用 + 連接。
func formatName(raw []byte) (string, error) {
	var name []attributeSET
	if _, err := asn1.Unmarshal(raw, &name); err != nil {
		return "", err
	}
	lines := make([]string, len(name))
	for i, set := range name {
		parts := make([]string, len(set))
		for j, a := range set {
			label := a.Type.String()
			if short, ok := shortNames[label]; ok {
				label = short
			}
			parts[j] = label + "=" + escapeName(decodeText(a.Value))
		}
		lines[i] = strings.Join(parts, " + ")
	}
	return strings.Join(lines, "\n"), nil
}

func decodeText(v asn1.RawValue) string {
	switch v.Tag {
	case asn1.TagT61String:
		runes := make([]rune, len(v.Bytes))
		for i, b := range v.Bytes {
			runes[i] = rune(b)
		}
		return string(runes)
	case asn1.TagBMPString:
		units := make([]uint16, len(v.Bytes)/2)
		for i := range units {
			units[i] = uint16(v.Bytes[2*i])<<8 | uint16(v.Bytes[2*i+1])
		}
		return string(utf16.Decode(units))
	}
	return string(v.Bytes)
}

// escapeName 對應 RFC 2253 的跳脫，控制字元寫成十六進位。
func escapeName(s string) string {
	var b strings.Builder
	for i := range len(s) {
		c := s[i]
		switch {
		case c < ' ' || c == 0x7f:
			fmt.Fprintf(&b, `\%02X`, c)
			continue
		case strings.IndexByte(`,+"\<>;`, c) >= 0, c == ' ' && (i == 0 || i == len(s)-1), c == '#' && i == 0 && len(s) > 1:
			b.WriteByte('\\')
		}
		b.WriteByte(c)
	}
	return b.String()
}
