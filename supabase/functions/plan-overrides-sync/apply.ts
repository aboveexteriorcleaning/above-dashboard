import { db } from "../_shared/db.ts";
import type { OverrideRow } from "./parse.ts";

/** Saves the sheet's overrides; returns how many plans changed. Sent as a real JSON list, not text. */
export async function applyOverrides(rows: OverrideRow[]): Promise<number> {
  const sql = db();
  const [{ changed }] = await sql`select app.apply_plan_overrides(${sql.json(rows as never)}) as changed`;
  return Number(changed);
}
