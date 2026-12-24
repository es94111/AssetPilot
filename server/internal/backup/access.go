package backup

import (
	"context"
	"fmt"
	"slices"

	"github.com/jackc/pgx/v5"
)

// 還原會刪掉再重建資料表，部署者另外設定的權限、資料列安全性（RLS）和相依物件都會跟著消失。
// Supabase 的 public 資料表預設可以從公開的 Data API 讀取，靠這些設定擋住，所以要在同一個交易裡重新套用。

// tableAccess 是一張資料表的擁有者、權限與資料列安全性。
type tableAccess struct {
	owner         string
	enable, force bool
	grants        []grant
	policies      []string // 建立政策的指令
}

type grant struct {
	grantee, privilege, column string // column 是空字串代表整張資料表
	grantable                  bool
}

func queryAll[T any](ctx context.Context, tx pgx.Tx, sql string, args ...any) ([]T, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowToStructByPos[T])
}

// readAccess 讀出 public 每張資料表的設定。名稱都已經加好引號，可以直接放進指令。
func readAccess(ctx context.Context, tx pgx.Tx) (map[string]*tableAccess, error) {
	tables, err := queryAll[struct {
		Name, Owner   string
		Enable, Force bool
	}](ctx, tx, `
		SELECT c.relname::text, quote_ident(pg_get_userbyid(c.relowner)), c.relrowsecurity, c.relforcerowsecurity
		FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p')`)
	if err != nil {
		return nil, err
	}
	access := make(map[string]*tableAccess, len(tables))
	for _, t := range tables {
		access[t.Name] = &tableAccess{owner: t.Owner, enable: t.Enable, force: t.Force}
	}
	grants, err := queryAll[struct {
		Table, Column, Grantee, Privilege string
		Grantable                         bool
	}](ctx, tx, `
		SELECT x.relname::text, x.attname, CASE a.grantee WHEN 0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(a.grantee)) END, a.privilege_type, a.is_grantable
		FROM (
		  SELECT c.relname, '' AS attname, coalesce(c.relacl, acldefault('r', c.relowner)) AS acl
		  FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p')
		  UNION ALL
		  SELECT c.relname, quote_ident(t.attname), t.attacl
		  FROM pg_class c JOIN pg_attribute t ON t.attrelid = c.oid
		  WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') AND t.attacl IS NOT NULL AND NOT t.attisdropped
		) x, aclexplode(x.acl) a`)
	if err != nil {
		return nil, err
	}
	for _, g := range grants {
		if t := access[g.Table]; t != nil {
			t.grants = append(t.grants, grant{g.Grantee, g.Privilege, g.Column, g.Grantable})
		}
	}
	policies, err := queryAll[struct{ Table, Command string }](ctx, tx, `
		SELECT c.relname::text, format('CREATE POLICY %I ON public.%I AS %s FOR %s TO %s', p.polname, c.relname,
		    CASE WHEN p.polpermissive THEN 'PERMISSIVE' ELSE 'RESTRICTIVE' END,
		    CASE p.polcmd WHEN 'r' THEN 'SELECT' WHEN 'a' THEN 'INSERT' WHEN 'w' THEN 'UPDATE' WHEN 'd' THEN 'DELETE' ELSE 'ALL' END,
		    (SELECT string_agg(CASE r WHEN 0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(r)) END, ', ') FROM unnest(p.polroles) r))
		  || coalesce(' USING (' || pg_get_expr(p.polqual, p.polrelid) || ')', '')
		  || coalesce(' WITH CHECK (' || pg_get_expr(p.polwithcheck, p.polrelid) || ')', '')
		FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid
		WHERE c.relnamespace = 'public'::regnamespace ORDER BY c.relname, p.polname`)
	if err != nil {
		return nil, err
	}
	for _, p := range policies {
		if t := access[p.Table]; t != nil {
			t.policies = append(t.policies, p.Command)
		}
	}
	return access, nil
}

// restoreAccess 把還原前的設定套用到重建後的同名資料表。設定相同的資料表不會執行任何指令，
// 所以沒有另外設定過的部署不受影響。還原後才出現的資料表沿用資料庫的預設權限。
func restoreAccess(ctx context.Context, tx pgx.Tx, before map[string]*tableAccess) error {
	after, err := readAccess(ctx, tx)
	if err != nil {
		return err
	}
	var commands []string
	for name, old := range before {
		if now := after[name]; now != nil {
			commands = append(commands, now.changes(name, old)...)
		}
	}
	for _, command := range commands {
		if _, err := tx.Exec(ctx, command); err != nil {
			return fmt.Errorf("重新套用資料表權限: %w", err)
		}
	}
	return nil
}

// changes 是把 now 改成 old 要執行的指令。
func (now *tableAccess) changes(name string, old *tableAccess) (commands []string) {
	table := "public." + ident(name)
	if now.owner != old.owner {
		commands = append(commands, "ALTER TABLE "+table+" OWNER TO "+old.owner)
	}
	if !sameSet(now.grants, old.grants) {
		// 先全部收回再照原樣授予，資料庫的預設權限才不會多給。
		grantees := map[string]bool{old.owner: true}
		for _, g := range now.grants {
			grantees[g.grantee] = true
		}
		for grantee := range grantees {
			commands = append(commands, "REVOKE ALL ON "+table+" FROM "+grantee)
		}
		for _, g := range old.grants {
			target, suffix := g.privilege, ""
			if g.column != "" {
				target += " (" + g.column + ")"
			}
			if g.grantable {
				suffix = " WITH GRANT OPTION"
			}
			commands = append(commands, "GRANT "+target+" ON "+table+" TO "+g.grantee+suffix)
		}
	}
	if !sameSet(now.policies, old.policies) { // 重建的資料表沒有政策，不必先刪除
		commands = append(commands, old.policies...)
	}
	if old.enable && !now.enable {
		commands = append(commands, "ALTER TABLE "+table+" ENABLE ROW LEVEL SECURITY")
	}
	if old.force && !now.force {
		commands = append(commands, "ALTER TABLE "+table+" FORCE ROW LEVEL SECURITY")
	}
	return commands
}

func sameSet[T comparable](a, b []T) bool {
	inA, inB := map[T]bool{}, map[T]bool{}
	for _, v := range a {
		inA[v] = true
	}
	for _, v := range b {
		inB[v] = true
		if !inA[v] {
			return false
		}
	}
	return len(inA) == len(inB)
}

// dependent 是部署者自己加、會隨著資料表一起被刪掉的東西：檢視表、觸發器，以及別的資料表的外部鍵與政策。
type dependent struct {
	Label string
	Table string // 外部鍵所在的 public 資料表，其他種類是空字串
}

func dependents(ctx context.Context, tx pgx.Tx) ([]dependent, error) {
	return queryAll[dependent](ctx, tx, `
		SELECT DISTINCT '檢視表 ' || format('%I.%I', n.nspname, v.relname), ''
		FROM pg_depend d JOIN pg_rewrite r ON r.oid = d.objid JOIN pg_class v ON v.oid = r.ev_class JOIN pg_namespace n ON n.oid = v.relnamespace
		  JOIN pg_class c ON c.oid = d.refobjid
		WHERE d.classid = 'pg_rewrite'::regclass AND d.refclassid = 'pg_class'::regclass AND v.relkind IN ('v', 'm')
		  AND c.relkind IN ('r', 'p') AND c.relnamespace = 'public'::regnamespace
		UNION ALL
		SELECT '觸發器 ' || format('%I（資料表 %I）', t.tgname, c.relname), '' FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
		WHERE NOT t.tgisinternal AND c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p')
		UNION ALL
		SELECT '外部鍵 ' || format('%I（資料表 %I.%I）', k.conname, n.nspname, c.relname), CASE n.nspname WHEN 'public' THEN c.relname::text ELSE '' END
		FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace JOIN pg_class p ON p.oid = k.confrelid
		WHERE k.contype = 'f' AND k.conparentid = 0 AND p.relnamespace = 'public'::regnamespace
		UNION ALL
		SELECT '政策 ' || format('%I（資料表 %I.%I）', p.polname, n.nspname, c.relname), ''
		FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid JOIN pg_namespace n ON n.oid = c.relnamespace`)
}

// lostDependents 比較還原前後，找出消失的相依物件。
// 備份重建的資料表有哪些外部鍵由備份決定，不算消失。
func lostDependents(ctx context.Context, tx pgx.Tx, before []dependent, rebuilt []string) (lost []string, err error) {
	after, err := dependents(ctx, tx)
	if err != nil {
		return nil, err
	}
	for _, d := range before {
		if !slices.Contains(after, d) && !slices.Contains(rebuilt, d.Table) {
			lost = append(lost, d.Label)
		}
	}
	return lost, nil
}
