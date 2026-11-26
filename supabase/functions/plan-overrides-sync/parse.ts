// Reads the "Visit value override" column of the plan sheet. Pure, so it can be tested.
export type OverrideRow = { plan_id: number; value: number | null };
export type ParseResult = { tab: string; rows: OverrideRow[]; skipped: { plan_id: number; text: string }[] } | { error: string };

const norm = (s: unknown) => String(s ?? "").trim().toLowerCase();

/** Finds the tab with the imported "Plan ID" column and a typed header containing "override". */
export function parseOverrides(tabs: { tab: string; rows: string[][] }[]): ParseResult {
  for (const t of tabs) {
    const h = (t.rows[0] ?? []).map(norm);
    const idCol = h.indexOf("plan id");
    const valCol = h.findIndex((c, i) => i !== idCol && c.includes("override"));
    if (idCol < 0) continue;
    if (valCol < 0) return { error: `Tab "${t.tab}" has Plan ID but no override column. Type "Visit value override" in the header cell right of Plan ID.` };
    const rows: OverrideRow[] = [], skipped: { plan_id: number; text: string }[] = [];
    for (const r of t.rows.slice(1)) {
      const id = Number(String(r[idCol] ?? "").trim());
      if (!Number.isInteger(id) || id <= 0) continue;
      const raw = String(r[valCol] ?? "").trim();
      if (raw === "") { rows.push({ plan_id: id, value: null }); continue; }
      const v = Number(raw.replace(/[$,\s]/g, ""));
      if (!Number.isFinite(v) || v < 0 || v >= 100000) { skipped.push({ plan_id: id, text: raw }); continue; }
      rows.push({ plan_id: id, value: Math.round(v * 100) / 100 });
    }
    // If the import is broken (#N/A, empty), there are no Plan IDs: change nothing rather than clear every override.
    if (rows.length + skipped.length === 0) return { error: `Tab "${t.tab}" has no Plan IDs right now (is the import showing an error?). Nothing changed.` };
    return { tab: t.tab, rows, skipped };
  }
  return { error: 'No tab has a "Plan ID" column. Check the IMPORTDATA formula is in cell A1.' };
}
