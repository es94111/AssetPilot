package store

import (
	"cmp"
	"strconv"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// PgDumpEnv 對應 buildPgDumpEnvironment，讓 pg_dump 用和 OpenDirect 相同的資料庫、帳號
// 與憑證檢查。cfg 是 OpenDirect 連線的 Config()。
//
// 回傳值含密碼，只能當作子程序的環境變數，不能寫進紀錄。
func PgDumpEnv(cfg *pgx.ConnConfig, env config.Env) []string {
	_, raw := maintenanceURL(env)
	params := connParams(raw)
	mode := "verify-full"
	switch tls := cfg.TLSConfig; {
	case tls == nil:
		mode = "disable"
	case tls.InsecureSkipVerify && tls.VerifyPeerCertificate == nil:
		mode = "require"
	case tls.InsecureSkipVerify:
		mode = "verify-ca" // pgx 自行驗證憑證鏈，只略過主機名稱
	}
	result := []string{
		"PGPORT=" + strconv.Itoa(int(cfg.Port)),
		"PGCONNECT_TIMEOUT=10",
		"PGAPPNAME=assetpilot-restic",
		"PGSSLMODE=" + mode,
	}
	for _, v := range [][2]string{
		{"PATH", env.Get("PATH")}, {"HOME", env.Get("HOME")},
		{"PGHOST", cfg.Host}, {"PGUSER", cfg.User}, {"PGPASSWORD", cfg.Password}, {"PGDATABASE", cfg.Database},
		{"PGSSLNEGOTIATION", cmp.Or(params["sslnegotiation"], env.Get("PGSSLNEGOTIATION"))},
		// 只用連線字串指定的憑證檔，和建立連線時的規則相同。
		{"PGSSLROOTCERT", params["sslrootcert"]}, {"PGSSLCERT", params["sslcert"]}, {"PGSSLKEY", params["sslkey"]},
		{"PGSSLPASSWORD", params["sslpassword"]}, {"PGSSLCRL", params["sslcrl"]},
	} {
		if v[1] != "" {
			result = append(result, v[0]+"="+v[1])
		}
	}
	return result
}
