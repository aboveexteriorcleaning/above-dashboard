// Plan sheet -> dashboard: reads the "Visit value override" column of the plan
// Google Sheet (read-only) and uses those values as the plans' visit value.
// A number sets the override, a blank cell removes it, text that isn't a number
// is skipped and reported. Never writes to the sheet or to Jobber.
//   POST ?mode=check -> what it would apply; saves nothing
//   POST             -> apply
// Needs PLAN_SHEET_ID and the read-only Google Sheets login. Requires header x-sync-key.
import { db } from "../_shared/db.ts";
import { readSheet, sheetsConnected } from "../_shared/sheets.ts";
import { markSync } from "../_shared/store.ts";
import { parseOverrides } from "./parse.ts";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body, null, 2), { status, headers: { "Content-Type": "application/json" } });

function syncKeyOk(given: string | null, expected: string | undefined): boolean {
  if (!expected || !given) return false;
  const a = new TextEncoder().encode(given), b = new TextEncoder().encode(expected);
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
  return diff === 0;
}

Deno.serve(async (req) => {
  if (!syncKeyOk(req.headers.get("x-sync-key"), Deno.env.get("SYNC_KEY"))) return json({ error: "forbidden" }, 403);
  const mode = new URL(req.url).searchParams.get("mode") ?? "sync";
  const sheetId = Deno.env.get("PLAN_SHEET_ID");
  if (!sheetId || !(await sheetsConnected())) return json({ ok: true, skipped: "Plan sheet isn't set up yet (set PLAN_SHEET_ID)" });
  try {
    const parsed = parseOverrides(await readSheet(sheetId));
    if ("error" in parsed) throw new Error(parsed.error);
    const overrides = parsed.rows.filter((r) => r.value != null);
    if (mode === "check") {
      return json({ ok: true, tab: parsed.tab, plans_seen: parsed.rows.length, overrides: overrides.length, not_numbers: parsed.skipped });
    }
    const [{ changed }] = await db()`select app.apply_plan_overrides(${JSON.stringify(parsed.rows)}::jsonb) as changed`;
    await markSync("plan_sheet", true);
    return json({ ok: true, done: true, tab: parsed.tab, overrides: overrides.length, changed, not_numbers: parsed.skipped });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    await markSync("plan_sheet", false, msg).catch(() => {});
    return json({ ok: false, error: msg }, 500);
  }
});
