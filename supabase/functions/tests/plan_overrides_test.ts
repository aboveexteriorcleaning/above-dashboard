import { assert, assertEquals } from "jsr:@std/assert@1";
import { parseOverrides } from "../plan-overrides-sync/parse.ts";

const H = ["Signed up", "Customer", "Status", "Value from", "Plan ID", "Visit value override", "Notes"];
Deno.test("plan overrides: numbers set, blanks clear, text is skipped", () => {
  const r = parseOverrides([{ tab: "Sheet1", rows: [H,
    ["2026-10-01", "A", "On schedule", "Jobber", "1", "$300", ""],
    ["2026-10-02", "B", "On schedule", "Sheet override", "2", "", "back to Jobber"],
    ["2026-10-03", "C", "Not booked", "Jobber", "3", "1,250.5", ""],
    ["2026-10-04", "D", "Not booked", "Jobber", "4", "call first", ""],
    ["", "", "", "", "", "", "a note row"]] }]);
  assert(!("error" in r));
  if ("error" in r) return;
  assertEquals(r.rows, [{ plan_id: 1, value: 300 }, { plan_id: 2, value: null }, { plan_id: 3, value: 1250.5 }]);
  assertEquals(r.skipped, [{ plan_id: 4, text: "call first" }]);
});

Deno.test("plan overrides: a broken import changes nothing", () => {
  const r = parseOverrides([{ tab: "Sheet1", rows: [["#N/A"]] }]);
  assert("error" in r);
  const r2 = parseOverrides([{ tab: "Sheet1", rows: [H] }]);
  assert("error" in r2 && r2.error.includes("Nothing changed"));
  const r3 = parseOverrides([{ tab: "Sheet1", rows: [H.slice(0, 5), ["x", "A", "On schedule", "Jobber", "1"]] }]);
  assert("error" in r3 && r3.error.includes("no override column"));
});
