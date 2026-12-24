package smartassist

import (
	"math"
	"math/big"
	"time"

	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// 每過 180 天，一筆紀錄的參考價值減半。
const halfLifeDays = 180

// daysBetween 對應同名函式，任一日期無效時 ok 為 false。
func daysBetween(from, to string) (days int, ok bool) {
	a, okA := dayNumber(from)
	b, okB := dayNumber(to)
	return b - a, okA && okB
}

// dayNumber 是 1970-01-01 起算的天數。
func dayNumber(date string) (int, bool) {
	if !usertime.ValidDate(date) {
		return 0, false
	}
	d, err := time.Parse(time.DateOnly, date)
	return int(d.Unix() / 86400), err == nil
}

// decay 記住算過的權重，鍵是天數。
type decay map[int]float64

// weight 對應 recencyWeight。日期無效時不衰減。
func (d decay) weight(date, today string) float64 {
	age, ok := daysBetween(date, today)
	if !ok || age <= 0 {
		return 1
	}
	w, ok := d[age]
	if !ok {
		w = halve(float64(age) / halfLifeDays)
		d[age] = w
	}
	return w
}

var ln2, _ = new(big.Float).SetPrec(decayPrec).SetString("0.693147180559945309417232121458176568075500134360255254120680009493393621969694716")

const decayPrec = 160

// halve 對應 0.5 ** y，y 不是負數，結果是最接近的 float64。
//
// 不能用 math.Pow：最後一位常和 Node 不同。相似度相同、日期不同的兩個分類，
// 平均後只差最後一位，順序就會跟著不同。
func halve(y float64) float64 {
	whole, fraction := math.Modf(y)
	x := new(big.Float).SetPrec(decayPrec).SetFloat64(-fraction)
	x.Mul(x, ln2)
	// e^x 的泰勒級數。|x| < 0.7，40 項後的誤差遠小於 float64 的精度。
	sum := new(big.Float).SetPrec(decayPrec).SetInt64(1)
	term := new(big.Float).SetPrec(decayPrec).SetInt64(1)
	for n := int64(1); n <= 40; n++ {
		term.Mul(term, x)
		term.Quo(term, new(big.Float).SetInt64(n))
		sum.Add(sum, term)
	}
	w, _ := sum.Float64()
	return math.Ldexp(w, -int(whole))
}
