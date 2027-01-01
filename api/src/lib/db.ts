import pg, { type PoolClient, type QueryResult, type QueryResultRow } from "pg";
import { getConfig } from "../config.js";

// Parse PostgreSQL BIGINT (OID 20) as JS safe integer so paise/qty serialize as numbers.
pg.types.setTypeParser(20, (val: string) => Number(val));

let pool: pg.Pool | null = null;

/**
 * Strips Prisma-style `?schema=public` query param (unsupported by node-postgres)
 * and extracts the schema name if provided.
 */
function parseDatabaseUrl(rawUrl: string): { connectionString: string; schema: string; useSsl: boolean } {
  const url = new URL(rawUrl);
  const schema = url.searchParams.get("schema") || "public";
  url.searchParams.delete("schema");

  const sslMode = url.searchParams.get("sslmode");
  const isLocal = url.hostname === "localhost" || url.hostname === "127.0.0.1";
  const isSupabase =
    url.hostname.endsWith(".supabase.co") || url.hostname.endsWith(".pooler.supabase.com");
  const useSsl = sslMode === "require" || (!isLocal && isSupabase);

  return {
    connectionString: url.toString(),
    schema: /^[a-zA-Z_][a-zA-Z0-9_]*$/.test(schema) ? schema : "public",
    useSsl,
  };
}

export function getPool(): pg.Pool {
  if (pool) {
    return pool;
  }
  const config = getConfig();
  const parsed = parseDatabaseUrl(config.DATABASE_URL);

  pool = new pg.Pool({
    connectionString: parsed.connectionString,
    ssl: parsed.useSsl ? { rejectUnauthorized: false } : undefined,
    max: 10,
  });

  if (parsed.schema !== "public") {
    const schemaName = parsed.schema;
    pool.on("connect", (client) => {
      void client.query(`SET search_path TO "${schemaName}", public`);
    });
  }

  return pool;
}

export async function query<T extends QueryResultRow = QueryResultRow>(
  text: string,
  params?: unknown[],
): Promise<QueryResult<T>> {
  return getPool().query<T>(text, params);
}

/**
 * Runs `fn` inside a real PostgreSQL transaction (BEGIN / COMMIT / ROLLBACK).
 * Compatible with Supabase Transaction Pooler (no named prepared statements).
 */
export async function withTransaction<T>(fn: (client: PoolClient) => Promise<T>): Promise<T> {
  const client = await getPool().connect();
  try {
    await client.query("BEGIN");
    const result = await fn(client);
    await client.query("COMMIT");
    return result;
  } catch (err) {
    await client.query("ROLLBACK");
    throw err;
  } finally {
    client.release();
  }
}
