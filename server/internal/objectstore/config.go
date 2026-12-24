package objectstore

import (
	"cmp"
	"errors"
	"regexp"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// Config 對應 S3StorageConfig。
type Config struct {
	AccessKeyID     string
	SecretAccessKey string
	Endpoint        string
	Region          string
	Bucket          string
	Prefix          string
}

// Defaults 是環境變數沒有設定時的值。
type Defaults struct{ Endpoint, Region, Bucket, Prefix string }

// Status 對應 S3ConfigStatus 與 MegaS4ConfigStatus，不含金鑰，可以直接當成回應。
type Status struct {
	Configured bool     `json:"configured"`
	Missing    []string `json:"missing"`
	Endpoint   string   `json:"endpoint"`
	Region     string   `json:"region"`
	Bucket     string   `json:"bucket"`
	Prefix     string   `json:"prefix"`
}

var (
	megaRegions  = []string{"eu-central-1", "eu-central-2", "ca-central-1", "ca-west-1"}
	megaEndpoint = regexp.MustCompile(`^https://s3\.[a-z0-9-]+\.(?:megas4\.com|s4\.mega\.io)/?$`)
	slashes      = regexp.MustCompile(`/{2,}`)
)

// GetStatus 對應 getS3ConfigStatus。envPrefix 例如 "MEGA_S4"。
func GetStatus(env config.Env, envPrefix string, defaults Defaults) Status {
	get := func(name, fallback string) string { return cmp.Or(env.Get(envPrefix+"_"+name), fallback) }
	s := Status{
		Missing:  []string{},
		Endpoint: normalizeEndpoint(get("ENDPOINT", defaults.Endpoint)),
		Region:   textx.Trim(cmp.Or(get("REGION", defaults.Region), "us-east-1")),
		Bucket:   textx.Trim(get("BUCKET", defaults.Bucket)),
		Prefix:   normalizePrefix(get("PREFIX", defaults.Prefix)),
	}
	for _, required := range [][2]string{
		{"ACCESS_KEY_ID", env.Get(envPrefix + "_ACCESS_KEY_ID")},
		{"SECRET_ACCESS_KEY", env.Get(envPrefix + "_SECRET_ACCESS_KEY")},
		{"BUCKET", s.Bucket}, {"ENDPOINT", s.Endpoint},
	} {
		if textx.Trim(required[1]) == "" {
			s.Missing = append(s.Missing, envPrefix+"_"+required[0])
		}
	}
	s.Configured = len(s.Missing) == 0
	return s
}

// GetConfig 對應 getS3Config，缺少設定時回傳錯誤。
func GetConfig(env config.Env, envPrefix string, defaults Defaults) (Config, error) {
	return configFrom(env, envPrefix, GetStatus(env, envPrefix, defaults), "S3 相容物件儲存")
}

func configFrom(env config.Env, envPrefix string, s Status, service string) (Config, error) {
	if !s.Configured {
		return Config{}, errors.New(service + "尚未設定：" + strings.Join(s.Missing, ", "))
	}
	return Config{
		AccessKeyID:     textx.Trim(env.Get(envPrefix + "_ACCESS_KEY_ID")),
		SecretAccessKey: textx.Trim(env.Get(envPrefix + "_SECRET_ACCESS_KEY")),
		Endpoint:        s.Endpoint, Region: s.Region, Bucket: s.Bucket, Prefix: s.Prefix,
	}, nil
}

// MegaStatus 對應 getMegaS4ConfigStatus。
func MegaStatus(env config.Env) Status {
	region := textx.Trim(cmp.Or(env.Get("MEGA_S4_REGION"), megaRegions[0]))
	s := GetStatus(env, "MEGA_S4", Defaults{
		Endpoint: "https://s3." + region + ".s4.mega.io", Region: region, Prefix: "assetpilot",
	})
	s.Region = region
	if !slices.Contains(megaRegions, region) {
		s.Missing = append(s.Missing, "MEGA_S4_REGION")
		s.Configured = false
	}
	return s
}

// IsMegaEndpoint 對應 isMegaS4Endpoint。
func IsMegaEndpoint(endpoint string) bool { return megaEndpoint.MatchString(lowerASCII(endpoint)) }

// JoinKey 對應 joinS3Key。
func JoinKey(prefix, key string) string {
	prefix, key = normalizePrefix(prefix), normalizePrefix(key)
	if prefix == "" || key == "" {
		return prefix + key
	}
	return prefix + "/" + key
}

func normalizeEndpoint(raw string) string {
	endpoint := strings.TrimRight(textx.Trim(raw), "/")
	if textx.Trim(raw) == "" || strings.HasPrefix(textx.Trim(raw), "http://") || strings.HasPrefix(textx.Trim(raw), "https://") {
		return endpoint
	}
	return "https://" + endpoint
}

func normalizePrefix(raw string) string {
	return slashes.ReplaceAllString(strings.Trim(textx.Trim(raw), "/"), "/")
}

// lowerASCII 不動其他文字。strings.ToLower 會把 K（克耳文）變成一般的 k。
func lowerASCII(s string) string {
	return strings.Map(func(r rune) rune {
		if 'A' <= r && r <= 'Z' {
			return r + 'a' - 'A'
		}
		return r
	}, s)
}
