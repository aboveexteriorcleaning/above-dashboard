// Turns plan rows into the sheet's columns. Labels match the dashboard's Plans tab.
export const STATUS_LABEL: Record<string, string> = {
  on_schedule: "On schedule",
  booked_late: "Booked late",
  needs_date: "Needs a date",
  not_booked: "Not booked",
  overdue: "Overdue, not booked",
  lapsed: "Lapsed",
  removed: "No longer a plan in Jobber",
};
const HOW: Record<string, string> = { on_site: "On site", pre_job: "Before the job" };

function jobberUrl(encoded: string | null, kind: "Client" | "Job"): string {
  if (!encoded) return "";
  try {
    const m = atob(encoded).match(new RegExp(`/${kind}/(\\d+)$`));
    if (!m) return "";
    return kind === "Client" ? `https://secure.getjobber.com/clients/${m[1]}` : `https://secure.getjobber.com/work_orders/${m[1]}`;
  } catch { return ""; }
}
const d = (v: unknown) => (v == null ? "" : v instanceof Date ? v.toISOString().slice(0, 10) : String(v).slice(0, 10));
const num = (v: unknown) => (v == null ? "" : String(Number(v)));

export const HEADERS = ["Signed up", "Customer", "Phone", "Email", "Address", "City", "Plan", "Visits per year",
  "Visit value", "Yearly value", "Sold by", "How sold", "Visits done", "Last visit", "Next visit", "Due by",
  "Status", "Days overdue", "Customer in Jobber", "Next visit in Jobber", "Value from", "Plan ID"];

export function planLogRows(rows: any[]): string[][] {
  return [HEADERS, ...rows.map((r) => [
    d(r.signed_up), r.customer ?? "", r.phone ?? "", r.email ?? "", r.street ?? "", r.city ?? "", r.plan_name ?? "",
    num(r.services_per_year), num(r.visit_value), num(r.annual_value), r.sold_by ?? "", HOW[r.sale_channel] ?? "",
    num(r.visits_done), d(r.last_visit), d(r.next_visit), d(r.due_date),
    STATUS_LABEL[r.status] ?? r.status ?? "", num(r.days_overdue),
    jobberUrl(r.client_id, "Client"), jobberUrl(r.next_job_id, "Job"), r.value_from ?? "", num(r.plan_id),
  ])];
}

/** RFC 4180 CSV. Text that a spreadsheet would run as a formula (=, +, -, @) is prefixed with ' so it shows as text. */
export function toCsv(rows: string[][]): string {
  const cell = (v: string) => {
    let s = String(v ?? "");
    if (/^[=+\-@\t\r]/.test(s) && !/^-?\d+(\.\d+)?$/.test(s)) s = "'" + s;
    return /[",\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  return rows.map((r) => r.map(cell).join(",")).join("\r\n") + "\r\n";
}
