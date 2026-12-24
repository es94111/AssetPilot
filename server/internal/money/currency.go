package money

import (
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

// iso4217 對應 lib/iso4217.ts 的幣別清單，順序相同。
var iso4217 = strings.Fields(`
	AED AFN ALL AMD ANG AOA ARS AUD AWG AZN
	BAM BBD BDT BGN BHD BIF BMD BND BOB BOV
	BRL BSD BTN BWP BYN BZD CAD CDF CHE CHF
	CHW CLF CLP CNY COP COU CRC CUP CVE CZK
	DJF DKK DOP DZD EGP ERN ETB EUR FJD FKP
	GBP GEL GHS GIP GMD GNF GTQ GYD HKD HNL
	HTG HUF IDR ILS INR IQD IRR ISK JMD JOD
	JPY KES KGS KHR KMF KPW KRW KWD KYD KZT
	LAK LBP LKR LRD LSL LYD MAD MDL MGA MKD
	MMK MNT MOP MRU MUR MVR MWK MXN MXV MYR
	MZN NAD NGN NIO NOK NPR NZD OMR PAB PEN
	PGK PHP PKR PLN PYG QAR RON RSD RUB RWF
	SAR SBD SCR SDG SEK SGD SHP SLE SOS SRD
	SSP STN SVC SYP SZL THB TJS TMT TND TOP
	TRY TTD TWD TZS UAH UGX USD USN UYI UYU
	UYW UZS VED VES VND VUV WST XAF XCD XCG
	XDR XOF XPF XSU XUA YER ZAR ZMW ZWG`)

// ISO4217 回傳全部幣別代碼的副本，順序與 ISO_4217_CODES 相同。
func ISO4217() []string { return slices.Clone(iso4217) }

// ValidCurrency 對應 isValidCurrency，不分大小寫，不去除前後空白。
func ValidCurrency(code string) bool { return slices.Contains(iso4217, textx.Upper(code)) }

// smallestUnits 前半是 SMALLEST_UNIT_BY_CURRENCY，後半是 Node 的 Intl 推測出的小數位數。
// 沒有列出的一律是 100，格式錯誤的代碼也是。
var smallestUnits = func() map[string]int64 {
	m := map[string]int64{}
	for unit, codes := range map[int64]string{
		1: `TWD JPY KRW VND IDR
			ADP AFN ALL BIF BYR CLP COP DJF ESP GNF HUF IQD IRR ISK ITL KMF KPW LAK LBP LUF MGA MGF MMK
			MRO PKR PYG RWF SLL SOS STD SYP TMM TRL UGX UYI VUV XAF XOF XPF YER ZMK ZWD`,
		1000:  "BHD KWD OMR JOD TND LYD",
		10000: "CLF UYW",
	} {
		for _, code := range strings.Fields(codes) {
			m[code] = unit
		}
	}
	return m
}()

// SmallestUnit 對應 getSmallestUnit：原幣一元等於多少最小單位，例如 USD 是 100、JPY 是 1。
func SmallestUnit(currency string) int64 {
	if unit, ok := smallestUnits[textx.Upper(currency)]; ok {
		return unit
	}
	return 100
}

// DefaultExchangeRates 對應 DEFAULT_EXCHANGE_RATES，以台幣計價。
// 每次回傳新的 map，呼叫端修改不會影響其他請求。
func DefaultExchangeRates() map[string]float64 {
	return map[string]float64{"TWD": 1, "USD": 31.5, "JPY": 0.21, "EUR": 34.2, "CNY": 4.35, "HKD": 4.03}
}
