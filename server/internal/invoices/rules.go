package invoices

import (
	"math"
	"regexp"
)

var period = regexp.MustCompile(`^\d{3}(02|04|06|08|10|12)$`)

// validPeriod 對應 isInvoicePeriod，民國年加雙數月份，例如 11512。
func validPeriod(s string) bool { return period.MatchString(s) }

// allocationMethod 對應 isInvoiceAllocationMethod。
func allocationMethod(s string) bool { return s == proportional || s == manual }

// twdAmount 對應 isTwdAmount：不是負數、JavaScript 能精確表示的整數。
func twdAmount(n float64) bool { return n >= 0 && n <= maxSafe && n == math.Trunc(n) }
