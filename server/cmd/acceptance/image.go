package main

import (
	"archive/tar"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os/exec"
	"path"
	"regexp"
	"slices"
	"strings"
)

// allowed 是執行環境可以有的執行檔。其他的一律視為不該出現。
var (
	allowed = []string{
		"/usr/local/bin/assetpilot", "/usr/local/bin/restic", "/usr/local/bin/pg_dump", "/usr/local/bin/pg_restore",
		"/usr/local/bin/pg_dump-19", "/usr/local/bin/pg_restore-19",
		"/usr/bin/ldconfig", // 基底的函式庫索引工具
	}
	library = regexp.MustCompile(`^/usr/(local/)?lib/(.+/)?[^/]+\.so(\.[0-9.]+)?$`)
	// 基底留下的一小段設定程式，沒有 shell 不會執行。
	inert = regexp.MustCompile(`^/etc/(apk/commit_hooks|profile)\.d/`)
	// 原始碼、套件資訊與設定檔。
	source = regexp.MustCompile(`(^|/)(node_modules|package(-lock)?\.json|go\.(mod|sum)|\.git|\.npmrc|\.env[^/]*)(/|$)|\.(go|tsx?|jsx|mjs|cjs|map|sh)$`)
	owned  = map[string]string{"/app/data": "1001:1001", "/app/data/SSL": "1001:1001", "/app/data/SSL/Origin Certificates": "1001:1001", "/app/uploads": "1001:1001"}
)

type imageConfig struct {
	Architecture string `json:"Architecture"`
	Size         int64  `json:"Size"`
	Config       struct {
		User        string            `json:"User"`
		StopSignal  string            `json:"StopSignal"`
		WorkingDir  string            `json:"WorkingDir"`
		Env         []string          `json:"Env"`
		Labels      map[string]string `json:"Labels"`
		Volumes     map[string]any    `json:"Volumes"`
		Healthcheck struct {
			Test []string `json:"Test"`
		} `json:"Healthcheck"`
	} `json:"Config"`
}

func checkImage(l *lab) {
	var configs []imageConfig
	l.must(json.Unmarshal([]byte(l.docker("image", "inspect", l.image)), &configs), "讀取映像設定")
	c := configs[0]
	l.check("linux/"+c.Architecture == l.platform, "架構是 %s，應為 %s", c.Architecture, l.platform)
	l.check(c.Config.User == "1001:1001" && c.Config.StopSignal == "SIGTERM" && c.Config.WorkingDir == "/app", "帳號、停止訊號或工作目錄不對：%+v", c.Config)
	_, volume := c.Config.Volumes["/app/data"]
	l.check(volume && len(c.Config.Healthcheck.Test) > 0, "缺少資料磁碟區或健康檢查：%+v", c.Config)
	l.say("映像 %.1f MB，環境變數 %s", float64(c.Size)/1e6, strings.Join(c.Config.Env, " "))

	version := l.readImage()
	label := c.Config.Labels["org.opencontainers.image.version"]
	l.check(version != "" && (label == "" || label == version), "changelog.json 的版本是 %q，標籤是 %q", version, label)
	l.say("版本 %s，標籤 %q", version, label)

	for _, tool := range []struct{ name, flag, want string }{
		{"restic", "version", "restic 0.20.0"},
		{"pg_dump", "--version", "pg_dump (PostgreSQL) 17."}, {"pg_restore", "--version", "pg_restore (PostgreSQL) 17."},
		{"pg_dump-19", "--version", "pg_dump (PostgreSQL) 19."}, {"pg_restore-19", "--version", "pg_restore (PostgreSQL) 19."},
	} {
		out := l.docker("run", "--rm", "--network", "none", "--platform", l.platform, "--entrypoint", tool.name, l.image, tool.flag)
		l.check(strings.HasPrefix(out, tool.want), "%s 的版本是 %q", tool.name, out)
		l.say("%s", out)
	}
}

// readImage 逐一檢查映像裡的檔案，回傳 changelog.json 的版本。
func (l *lab) readImage() (version string) {
	id := l.docker("create", "--network", "none", "--platform", l.platform, l.image)
	defer func() { l.docker("rm", "--volumes", id) }()
	cmd := exec.CommandContext(l.ctx, "docker", "export", id)
	out, err := cmd.StdoutPipe()
	l.must(err, "匯出映像")
	l.must(cmd.Start(), "匯出映像")
	var programs, unexpected []string
	links, found := map[string]string{}, map[string]bool{}
	for files := tar.NewReader(out); ; {
		h, err := files.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		l.must(err, "讀取映像的檔案")
		name := path.Clean("/" + h.Name)
		found[name] = true
		if want, ok := owned[name]; ok {
			l.check(owner(h) == want && h.Mode&0o777 == 0o755, "%s 的擁有者是 %s，權限 %o", name, owner(h), h.Mode)
		} else if h.Typeflag != tar.TypeSymlink && (strings.HasPrefix(name, "/app") || strings.HasPrefix(name, "/usr/local/")) {
			l.check(owner(h) == "0:0" && h.Mode&0o022 == 0, "%s 不該讓一般帳號修改：%s %o", name, owner(h), h.Mode)
		}
		switch {
		case h.Typeflag == tar.TypeSymlink:
			links[name] = h.Linkname
		case name == "/app/changelog.json":
			var v struct {
				CurrentVersion string `json:"currentVersion"`
			}
			b, err := io.ReadAll(files)
			l.must(errors.Join(err, json.Unmarshal(b, &v)), "讀取 changelog.json")
			version = v.CurrentVersion
		case h.Typeflag == tar.TypeReg && h.Size > 0 && h.Mode&0o111 != 0:
			programs = append(programs, name)
			if !slices.Contains(allowed, name) && !library.MatchString(name) && !inert.MatchString(name) {
				unexpected = append(unexpected, name)
			}
		}
		if source.MatchString(name) && !inert.MatchString(name) {
			unexpected = append(unexpected, name)
		}
	}
	l.must(cmd.Wait(), "匯出映像")
	for _, name := range []string{"node", "nodejs", "npm", "npx", "yarn", "sh", "bash", "ash", "dash", "busybox", "apk", "apt-get", "dpkg", "curl", "wget"} {
		for _, dir := range []string{"/bin", "/sbin", "/usr/bin", "/usr/sbin", "/usr/local/bin", "/usr/local/sbin"} {
			if found[dir+"/"+name] {
				unexpected = append(unexpected, dir+"/"+name+" → "+links[dir+"/"+name])
			}
		}
	}
	l.check(len(unexpected) == 0, "映像裡有不該出現的檔案：%s", strings.Join(unexpected, "、"))
	for _, name := range []string{"/app/web/index.html", "/app/web/login.html", "/usr/share/zoneinfo/Asia/Taipei", "/etc/ssl/certs/ca-certificates.crt"} {
		l.check(found[name], "缺少 %s", name)
	}
	commands := slices.DeleteFunc(programs, func(name string) bool { return library.MatchString(name) })
	l.say("可執行檔（另有函式庫 *.so）：%s", strings.Join(commands, " "))
	return version
}

func owner(h *tar.Header) string { return fmt.Sprintf("%d:%d", h.Uid, h.Gid) }
