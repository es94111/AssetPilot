import { getDB, queryAll } from './db';

// A restore drops and recreates every table, which also drops the grants, row
// level security and policies the operator configured. On Supabase those are
// what keeps public tables out of the public Data API, so they are read before
// the restore and applied again in the same transaction. The Go server does the
// same in server/internal/backup/access.go.

interface TableAccess {
  owner: string;
  rls: boolean;
  force: boolean;
  grants: Map<string, { target: string; grantee: string; grantable: boolean }>;
  policies: string[];
}

/** Every identifier in the result is already quoted for use in a statement. */
export function readTableAccess(): Map<string, TableAccess> {
  const tables = new Map<string, TableAccess>();
  for (const row of queryAll(`
    SELECT c.relname::text AS name, quote_ident(pg_get_userbyid(c.relowner)) AS owner, c.relrowsecurity::int AS rls, c.relforcerowsecurity::int AS force
    FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p')`)) {
    tables.set(String(row.name), { owner: String(row.owner), rls: row.rls === 1, force: row.force === 1, grants: new Map(), policies: [] });
  }
  for (const row of queryAll(`
    SELECT x.relname::text AS name, x.attname AS column_name, a.privilege_type AS privilege, a.is_grantable::int AS grantable,
      CASE a.grantee WHEN 0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(a.grantee)) END AS grantee
    FROM (
      SELECT c.relname, '' AS attname, coalesce(c.relacl, acldefault('r', c.relowner)) AS acl
      FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p')
      UNION ALL
      SELECT c.relname, quote_ident(t.attname), t.attacl
      FROM pg_class c JOIN pg_attribute t ON t.attrelid = c.oid
      WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') AND t.attacl IS NOT NULL AND NOT t.attisdropped
    ) x, aclexplode(x.acl) a`)) {
    const target = row.column_name ? `${row.privilege} (${row.column_name})` : String(row.privilege);
    const grant = { target, grantee: String(row.grantee), grantable: row.grantable === 1 };
    tables.get(String(row.name))?.grants.set(JSON.stringify(grant), grant);
  }
  for (const row of queryAll(`
    SELECT c.relname::text AS name, format('CREATE POLICY %I ON public.%I AS %s FOR %s TO %s', p.polname, c.relname,
        CASE WHEN p.polpermissive THEN 'PERMISSIVE' ELSE 'RESTRICTIVE' END,
        CASE p.polcmd WHEN 'r' THEN 'SELECT' WHEN 'a' THEN 'INSERT' WHEN 'w' THEN 'UPDATE' WHEN 'd' THEN 'DELETE' ELSE 'ALL' END,
        (SELECT string_agg(CASE r WHEN 0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(r)) END, ', ') FROM unnest(p.polroles) r))
      || coalesce(' USING (' || pg_get_expr(p.polqual, p.polrelid) || ')', '')
      || coalesce(' WITH CHECK (' || pg_get_expr(p.polwithcheck, p.polrelid) || ')', '') AS command
    FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid
    WHERE c.relnamespace = 'public'::regnamespace ORDER BY c.relname, p.polname`)) {
    tables.get(String(row.name))?.policies.push(String(row.command));
  }
  return tables;
}

const sameKeys = (a: Map<string, unknown>, b: Map<string, unknown>) =>
  a.size === b.size && [...a.keys()].every((key) => b.has(key));

/** Tables whose access is unchanged run no statement, so plain deployments are unaffected. */
export function applyTableAccess(before: Map<string, TableAccess>): void {
  const after = readTableAccess();
  const db = getDB();
  for (const [name, old] of before) {
    const now = after.get(name);
    if (!now) continue;
    const table = `public."${name.replace(/"/g, '""')}"`;
    if (now.owner !== old.owner) db.runPostgresSql(`ALTER TABLE ${table} OWNER TO ${old.owner}`);
    if (!sameKeys(now.grants, old.grants)) {
      // Revoke first: the database's default privileges may grant more than the table had.
      const grantees = new Set([old.owner, ...[...now.grants.values()].map((grant) => grant.grantee)]);
      for (const grantee of grantees) db.runPostgresSql(`REVOKE ALL ON ${table} FROM ${grantee}`);
      for (const grant of old.grants.values()) {
        db.runPostgresSql(`GRANT ${grant.target} ON ${table} TO ${grant.grantee}${grant.grantable ? ' WITH GRANT OPTION' : ''}`);
      }
    }
    // A recreated table has no policies, and one the backup left alone still has all of them.
    if (now.policies.length === 0) for (const policy of old.policies) db.runPostgresSql(policy);
    if (old.rls && !now.rls) db.runPostgresSql(`ALTER TABLE ${table} ENABLE ROW LEVEL SECURITY`);
    if (old.force && !now.force) db.runPostgresSql(`ALTER TABLE ${table} FORCE ROW LEVEL SECURITY`);
  }
}
