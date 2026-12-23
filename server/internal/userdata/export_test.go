package userdata

import (
	"slices"
	"strings"
)

// 只給測試使用。

func BundleTables() (out []string) {
	for _, t := range slices.Concat(dataTables, legacyTables) {
		out = append(out, t.name)
	}
	return out
}

// KnownIDs 列出已經決定怎麼核對的欄位，格式是「表.欄位」。
func KnownIDs() (out []string) {
	for table, refs := range references {
		for _, ref := range refs {
			out = append(out, table+"."+ref.column)
		}
	}
	for column := range otherIDs {
		out = append(out, column)
	}
	return out
}

// CheckRestoreOrder 確認每張表都會還原，而且被指到的表排在前面。
func CheckRestoreOrder() string {
	tables := BundleTables()
	if a, b := slices.Sorted(slices.Values(tables)), slices.Sorted(slices.Values(restoreOrder)); !slices.Equal(a, b) {
		return "restoreOrder 和資料包的表不同：" + strings.Join(restoreOrder, ",")
	}
	for table, refs := range references {
		for _, ref := range refs {
			if table != attachmentsTable && slices.Index(restoreOrder, ref.table) > slices.Index(restoreOrder, table) {
				return table + " 指向的 " + ref.table + " 要先還原"
			}
		}
	}
	return ""
}
