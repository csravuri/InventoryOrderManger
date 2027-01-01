import { PrismaClient } from "@prisma/client";

let prismaClient: PrismaClient | null = null;

export function getPrisma(): PrismaClient {
  if (prismaClient) {
    return prismaClient;
  }
  prismaClient = new PrismaClient();
  return prismaClient;
}

function camelToSnake(key: string): string {
  return key.replace(/[A-Z]/g, (ch) => `_${ch.toLowerCase()}`);
}

function toJsonValue(value: unknown): unknown {
  if (typeof value === "bigint") {
    return Number(value);
  }
  if (value instanceof Date) {
    return value.toISOString();
  }
  return value;
}

/**
 * Converts a Prisma model row into the snake_case JSON shape expected by
 * Flutter's SQLite sync pull handler while converting BigInt -> Number and
 * Date -> ISO string. Nested JSON columns (e.g. pricingBreakdownJson) keep
 * their inner keys intact.
 */
export function toSnakeRow(row: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(row)) {
    out[camelToSnake(key)] = toJsonValue(value);
  }
  return out;
}

export function toSnakeRows(rows: Array<Record<string, unknown>>): Array<Record<string, unknown>> {
  return rows.map(toSnakeRow);
}
