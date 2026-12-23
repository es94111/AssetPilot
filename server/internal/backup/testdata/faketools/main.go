// Command faketools 扮演 restic 和 pg_dump，給 internal/backup 的測試使用。測試環境沒有這兩個程式。
//
// 執行檔叫什麼名字就當成什麼程式。假的 restic 把快照放在 RESTIC_REPOSITORY 指定的資料夾，
// 會真的複製與還原檔案。
package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

func main() {
	if filepath.Base(os.Args[0]) == "restic" {
		os.Exit(fakeRestic(os.Args[1:]))
	}
	os.Exit(fakePgDump(os.Args[1:]))
}

type fakeSnapshot struct {
	ID    string    `json:"id"`
	Time  time.Time `json:"time"`
	Paths []string  `json:"paths"`
	Tags  []string  `json:"tags"`
}

// fakeRepo 的檔案：log 是每次執行的參數，snapshots 是快照，stop-<指令> 讓該指令停住，
// fail-<指令> 的內容是該指令要回傳的錯誤碼，只用一次。
type fakeRepo string

func (r fakeRepo) path(name string) string { return filepath.Join(string(r), name) }

func (r fakeRepo) locked(fn func() error) error {
	for os.Mkdir(r.path("mutex"), 0o700) != nil {
		time.Sleep(time.Millisecond)
	}
	return errors.Join(fn(), os.Remove(r.path("mutex")))
}

func (r fakeRepo) list() (list []fakeSnapshot) {
	b, err := os.ReadFile(r.path("snapshots"))
	if err == nil {
		err = json.Unmarshal(b, &list)
	}
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		panic(err)
	}
	return list
}

func (r fakeRepo) save(list []fakeSnapshot) error {
	b, err := json.Marshal(list)
	return errors.Join(err, os.WriteFile(r.path("snapshots"), b, 0o600))
}

func (s fakeSnapshot) has(filter string) bool {
	for tag := range strings.SplitSeq(filter, ",") {
		if !slices.Contains(s.Tags, tag) {
			return false
		}
	}
	return true
}

func fakeRestic(args []string) int {
	repo := fakeRepo(os.Getenv("RESTIC_REPOSITORY"))
	if os.Getenv("RESTIC_PASSWORD") != "fixture-restic-password" || os.Getenv("AWS_SECRET_ACCESS_KEY") != "fixture-restic-secret" {
		return 12
	}
	if _, err := os.Stat(string(repo)); err != nil {
		return 10
	}
	flags, tags, rest := map[string]string{}, []string{}, []string{}
	for i := 0; i < len(args); i++ {
		switch a := args[i]; a {
		case "-o", "--retry-lock", "--host", "--target", "--remove", "--add":
			i++
			flags[a] = args[i]
		case "--tag":
			i++
			tags = append(tags, args[i])
		case "--json", "--quiet", "--verify", "--no-cache":
			flags[a] = "true"
		default:
			rest = append(rest, a)
		}
	}
	command, rest := rest[0], rest[1:]
	status := 0
	err := repo.locked(func() error {
		log, err := os.OpenFile(repo.path("log"), os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
		if err != nil {
			return err
		}
		_, err = fmt.Fprintln(log, strings.Join(args, " "))
		if err = errors.Join(err, log.Close()); err != nil {
			return err
		}
		if code, err := os.ReadFile(repo.path("fail-" + command)); err == nil {
			_, _ = fmt.Sscan(string(code), &status)
			return os.Remove(repo.path("fail-" + command))
		}
		return repo.apply(command, flags, tags, rest)
	})
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}
	if status != 0 {
		return status
	}
	// 停在上傳之後、程式還沒收到結果以前，模擬途中被中斷。
	if _, err := os.Stat(repo.path("stop-" + command)); err == nil {
		_ = os.WriteFile(repo.path("stopped-"+command), nil, 0o600)
		time.Sleep(time.Minute)
	}
	return 0
}

func (r fakeRepo) apply(command string, flags map[string]string, tags, rest []string) error {
	list := r.list()
	switch command {
	case "snapshots":
		found := slices.DeleteFunc(slices.Clone(list), func(s fakeSnapshot) bool { return len(tags) > 0 && !s.has(tags[0]) })
		return json.NewEncoder(os.Stdout).Encode(found)
	case "backup":
		sum := sha256.Sum256(fmt.Append(nil, rest[0], len(list), time.Now()))
		s := fakeSnapshot{ID: hex.EncodeToString(sum[:]), Time: time.Now(), Paths: rest, Tags: tags}
		if err := os.CopyFS(filepath.Join(r.path("data"), s.ID, rest[0]), os.DirFS(rest[0])); err != nil {
			return err
		}
		fmt.Printf("{\"message_type\":\"status\"}\n{\"message_type\":\"summary\",\"snapshot_id\":%q}\n", s.ID[:8])
		return r.save(append(list, s))
	case "restore":
		return os.CopyFS(flags["--target"], os.DirFS(filepath.Join(r.path("data"), rest[0])))
	case "dump":
		b, err := os.ReadFile(filepath.Join(r.path("data"), rest[0], rest[1]))
		if err != nil {
			return err
		}
		_, err = os.Stdout.Write(b)
		return err
	case "tag":
		for i, s := range list {
			if slices.Contains(rest, s.ID) {
				kept := slices.DeleteFunc(slices.Clone(s.Tags), func(t string) bool { return t == flags["--remove"] })
				list[i].Tags = append(kept, flags["--add"])
			}
		}
		return r.save(list)
	case "forget":
		return r.save(slices.DeleteFunc(list, func(s fakeSnapshot) bool { return slices.Contains(rest, s.ID) }))
	case "check", "prune", "unlock":
		return nil
	}
	return fmt.Errorf("沒有模擬的指令 %s", command)
}

// fakePgDump 只用環境變數連線並套用指定的快照，確認程式給的連線資訊真的可以用。
func fakePgDump(args []string) int {
	flag := func(name string) string {
		if i := slices.Index(args, name); i >= 0 {
			return args[i+1]
		}
		return ""
	}
	err := func() error {
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		conn, err := pgx.Connect(ctx, "")
		if err != nil {
			return err
		}
		defer func() { _ = conn.Close(ctx) }()
		if strings.Contains(strings.Join(args, " "), os.Getenv("PGPASSWORD")+"@") || os.Getenv("PGPASSWORD") == "" {
			return errors.New("密碼要從環境變數傳入")
		}
		tx, err := conn.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, "SET TRANSACTION SNAPSHOT '"+flag("--snapshot")+"'"); err != nil {
			return err
		}
		var rows int
		if err := tx.QueryRow(ctx, "SELECT count(*) FROM public.transaction_attachments").Scan(&rows); err != nil {
			return err
		}
		return os.WriteFile(flag("--file"), fmt.Appendf(nil, "PGDMP attachments=%d", rows), 0o600)
	}()
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}
	return 0
}
