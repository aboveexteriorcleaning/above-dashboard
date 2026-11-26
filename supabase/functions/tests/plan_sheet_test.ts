import { assert, assertEquals } from "jsr:@std/assert@1";
import { HEADERS, planLogRows, toCsv } from "../plan-sheet/csv.ts";

Deno.test("plan sheet: columns, labels and Jobber links", () => {
  const [h, r] = planLogRows([{
    signed_up: new Date("2026-10-26T12:00:00Z"), client_id: btoa("gid://Jobber/Client/155513051"), customer: "Denny Hoffer",
    phone: "+13605551234", email: null, street: "718 Linwood Ave SW", city: "Tumwater", plan_name: "Biannual Gutter Plan",
    services_per_year: 2, visit_value: "300.00", annual_value: "600.00", sold_by: "Sage Montarbo", sale_channel: "on_site",
    visits_done: 1, last_visit: "2026-10-26", next_visit: "2027-04-20", due_date: "2027-04-25", status: "on_schedule",
    days_overdue: 0, next_job_id: btoa("gid://Jobber/Job/160057857"), value_from: "Sheet override", plan_id: 12,
  }]);
  assertEquals(h, HEADERS);
  assertEquals(r[0], "2026-10-26");
  assertEquals(r[HEADERS.indexOf("Status")], "On schedule");
  assertEquals(r[HEADERS.indexOf("How sold")], "On site");
  assertEquals(r[HEADERS.indexOf("Yearly value")], "600");
  assertEquals(r[HEADERS.indexOf("Customer in Jobber")], "https://secure.getjobber.com/clients/155513051");
  assertEquals(r[HEADERS.indexOf("Next visit in Jobber")], "https://secure.getjobber.com/work_orders/160057857");
  assertEquals(HEADERS.slice(-2), ["Value from", "Plan ID"], "Plan ID is the last imported column; the override is typed right after it");
  assertEquals(r.slice(-2), ["Sheet override", "12"]);
});

Deno.test("plan sheet: CSV quoting and no formulas from customer text", () => {
  const csv = toCsv([["a,b", 'say "hi"', "=HYPERLINK(\"x\")", "-5", "+1 360", "@x", "plain"]]);
  assertEquals(csv, `"a,b","say ""hi""","'=HYPERLINK(""x"")",-5,'+1 360,'@x,plain\r\n`);
  assert(!csv.includes(",=") && !csv.startsWith("="));
});
