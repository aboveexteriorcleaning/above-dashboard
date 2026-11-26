// Plan sign-up log as CSV, for a Google Sheet:  =IMPORTDATA("<project>/functions/v1/plan-sheet?key=<PLAN_SHEET_KEY>")
// It only reads the dashboard's plan data (and gives new plans their permanent row number). Returns nothing unless the
// PLAN_SHEET_KEY secret is set and the link carries it. Anyone holding the link can
// see customer names and phones, so keep the sheet private to owners.
import { db } from "../_shared/db.ts";
import { toCsv, planLogRows } from "./csv.ts";

function keyOk(given: string | null, expected: string | undefined): boolean {
  if (!expected || expected.length < 24 || !given) return false;
  const a = new TextEncoder().encode(given), b = new TextEncoder().encode(expected);
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
  return diff === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "GET") return new Response("not found", { status: 404 });
  if (!keyOk(new URL(req.url).searchParams.get("key"), Deno.env.get("PLAN_SHEET_KEY"))) return new Response("not found", { status: 404 });
  try {
    await db()`select app.register_plan_sheet_rows()`;   // new plans get the next row; existing rows never move
    const rows = await db()`select * from app.plan_log()`;
    return new Response(toCsv(planLogRows(rows as any[])), {
      headers: { "Content-Type": "text/csv; charset=utf-8", "Cache-Control": "no-store", "X-Robots-Tag": "noindex" },
    });
  } catch (e) {
    return new Response(`error: ${e instanceof Error ? e.message : String(e)}`, { status: 500 });
  }
});
