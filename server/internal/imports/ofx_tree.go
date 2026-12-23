package imports

import (
	"errors"
	"iter"
	"math"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf16"
	"unicode/utf8"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type ofxNode struct {
	name, value string
	children    []*ofxNode
}

var (
	ofxXML      = regexp.MustCompile(`(?i)<\?xml|xmlns[^>]*ofx\.(net|org)|</?[a-z0-9_]+:[a-z]`)
	ofxPrefix   = regexp.MustCompile(`^[A-Z0-9_]+:`)
	ofxTag      = regexp.MustCompile(`^[A-Z0-9._-]{1,64}$`)
	ofxCode     = regexp.MustCompile(`(?:&#[0-9]+;)+`)
	ofxEndName  = regexp.MustCompile(`^[A-Za-z0-9_.:-]+`)
	ofxEntities = strings.NewReplacer("&lt;", "<", "&gt;", ">", "&quot;", "\"", "&apos;", "'")
)

func ofxName(s string) string {
	name := strings.ToUpper(s)
	if prefix := ofxPrefix.FindString(name); prefix != "" {
		return name[len(prefix):]
	}
	return name
}

// 1.x 的葉節點可以省略結尾。先找出文件中有結尾標籤的名稱，再決定下一個標籤是否為同層。
func closedOFXTags(text string) map[string]bool {
	names := make(map[string]bool)
	for {
		_, rest, found := strings.Cut(text, "<")
		if !found {
			return names
		}
		text = rest
		raw, closing := strings.CutPrefix(strings.TrimLeftFunc(rest, jsin.IsSpace), "/")
		if !closing {
			continue
		}
		name := ofxEndName.FindString(strings.TrimLeftFunc(raw, jsin.IsSpace))
		if name != "" {
			names[ofxName(name)] = true
		}
	}
}

// 連續數字實體可能是一對 UTF-16 代理碼，要一起還原。
func decodeOFXCodes(seq string) (string, error) {
	var units []uint16
	for seq != "" {
		digits, tail, _ := strings.Cut(seq[2:], ";")
		// nosemgrep: trailofbits.go.string-to-int-signedness-cast.string-to-int-signedness-cast -- 下方確認 code <= 0xffff 才轉成 uint16
		code, err := strconv.ParseUint(digits, 10, 32)
		if err != nil || code > utf8.MaxRune {
			v := jsin.Number(digits)
			// String.fromCodePoint 的例外訊息使用 JavaScript 數字格式。
			label := jsin.String(v)
			if math.IsInf(v, 1) {
				label = "Infinity"
			}
			return "", errors.New("Invalid code point " + label)
		}
		if code <= 0xffff {
			units = append(units, uint16(code))
		} else {
			units = utf16.AppendRune(units, rune(code))
		}
		seq = tail
	}
	return string(utf16.Decode(units)), nil
}

func (n *ofxNode) appendText(chunk string, xml bool) error {
	value := jsin.Trim(chunk)
	if value == "" {
		return nil
	}
	if xml && strings.Contains(value, "&") {
		value = ofxEntities.Replace(value)
		var err error
		value = ofxCode.ReplaceAllStringFunc(value, func(seq string) string {
			if err != nil {
				return ""
			}
			var decoded string
			decoded, err = decodeOFXCodes(seq)
			return decoded
		})
		if err != nil {
			return err
		}
		// &amp; 最後解一次，避免把 &amp;lt; 變成 <。
		value = strings.ReplaceAll(value, "&amp;", "&")
	}
	if len(n.value) < 4096 || textx.Len(n.value) < 4096 {
		n.value = textx.Slice(n.value+value, 4096)
	}
	return nil
}

// 只處理 OFX 的文字與標籤。註解、宣告和處理指令都不載入。
func parseOFXTree(text string, xml bool) (*ofxNode, error) {
	root := &ofxNode{}
	stack := []*ofxNode{root}
	closed := closedOFXTags(text)
	for text != "" {
		chunk, rest, found := strings.Cut(text, "<")
		if err := stack[len(stack)-1].appendText(chunk, xml); err != nil {
			return nil, err
		}
		if !found {
			break
		}
		if body, ok := strings.CutPrefix(rest, "!--"); ok {
			_, text, _ = strings.Cut(body, "-->")
			continue
		}
		raw, tail, ok := strings.Cut(rest, ">")
		if !ok {
			break
		}
		text = tail
		if strings.HasPrefix(raw, "?") || strings.HasPrefix(raw, "!") {
			continue
		}
		raw = jsin.Trim(raw)
		if end, closing := strings.CutPrefix(raw, "/"); closing {
			name := ofxName(jsin.Trim(end))
			for i := len(stack) - 1; i > 0; i-- {
				if stack[i].name == name {
					stack = stack[:i]
					break
				}
			}
			continue
		}
		body, selfClosing := strings.CutSuffix(raw, "/")
		if i := strings.IndexFunc(body, func(r rune) bool { return r == '/' || jsin.IsSpace(r) }); i >= 0 {
			body = body[:i]
		}
		name := ofxName(body)
		if !ofxTag.MatchString(name) {
			continue
		}
		for len(stack) > 1 && !closed[stack[len(stack)-1].name] {
			stack = stack[:len(stack)-1]
		}
		for len(stack) > 1 && stack[len(stack)-1].name == name {
			stack = stack[:len(stack)-1]
		}
		node := &ofxNode{name: name}
		parent := stack[len(stack)-1]
		parent.children = append(parent.children, node)
		if !selfClosing {
			stack = append(stack, node)
		}
	}
	return root, nil
}

func (n *ofxNode) child(names ...string) *ofxNode {
	if n != nil {
		for _, name := range names {
			for _, child := range n.children {
				if child.name == name {
					return child
				}
			}
		}
	}
	return nil
}

func (n *ofxNode) field(name string) string {
	if c := n.child(name); c != nil {
		return jsin.Trim(c.value)
	}
	return ""
}

// 按文件順序深度優先，只保留每一層未讀的兄弟節點。
func (n *ofxNode) descendants(name string) iter.Seq[*ofxNode] {
	return func(yield func(*ofxNode) bool) {
		stack := [][]*ofxNode{n.children}
		for len(stack) > 0 {
			i := len(stack) - 1
			if len(stack[i]) == 0 {
				stack = stack[:i]
				continue
			}
			c := stack[i][0]
			stack[i] = stack[i][1:]
			if c.name == name && !yield(c) {
				return
			}
			if len(c.children) > 0 {
				stack = append(stack, c.children)
			}
		}
	}
}

func (n *ofxNode) deepField(name string) string {
	for c := range n.descendants(name) {
		return jsin.Trim(c.value)
	}
	return ""
}
