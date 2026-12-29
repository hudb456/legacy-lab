// The lab worker: sets up the legacy databases, keeps them going with each day's activity,
// and writes nightly CSV exports into ./exports, the way old on-prem systems do.
import sql from "mssql";
import { existsSync, mkdirSync, readdirSync, readFileSync, unlinkSync, writeFileSync } from "node:fs";
import path from "node:path";

const TZ = process.env.LAB_TZ || "Europe/London";
const HISTORY_DAYS = 120;
const KEEP_FILES = 14;
const base = { server: "sql", port: 1433, user: "sa", password: process.env.SA_PASSWORD, options: { encrypt: true, trustServerCertificate: true }, requestTimeout: 120000 };
const log = (...a) => console.log(new Date().toISOString(), ...a);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** YYYY-MM-DD in the lab's time zone, n days from today. */
function day(n = 0) {
  const d = new Date(Date.now() + n * 86400000);
  return new Intl.DateTimeFormat("en-CA", { timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit" }).format(d);
}
const ymd = (d) => d.toISOString().slice(0, 10);
const uk = (d) => `${ymd(d).slice(8, 10)}/${ymd(d).slice(5, 7)}/${ymd(d).slice(0, 4)}`;
const compact = (d) => ymd(d).replaceAll("-", "");
const cell = (v) => (v == null ? "" : /[",\r\n]/.test(String(v)) ? `"${String(v).replaceAll('"', '""')}"` : String(v));
const csv = (head, rows) => [head.join(","), ...rows.map((r) => r.map(cell).join(","))].join("\r\n") + "\r\n";

async function connect(database) {
  for (let i = 0; ; i++) {
    try {
      // One connection per pool, so USE and the batches after it share a session.
      return await new sql.ConnectionPool({ ...base, database, pool: { max: 1, min: 0 } }).connect();
    } catch (e) {
      if (i > 36) throw e;
      log("waiting for SQL Server:", e.message);
      await sleep(5000);
    }
  }
}

/** Restores each backups/*.bak whose database isn't there yet (named after the file). */
async function restoreBackups() {
  if (!existsSync("/backups")) return;
  const files = readdirSync("/backups").filter((f) => /\.bak$/i.test(f)).sort();
  if (!files.length) return;
  const pool = await connect("master");
  try {
    for (const file of files) {
      const db = path.basename(file, path.extname(file)).replace(/[^A-Za-z0-9_]/g, "_");
      if ((await pool.request().input("db", sql.NVarChar, db).query("SELECT DB_ID(@db) AS id")).recordset[0].id) continue;
      const bak = `/var/opt/mssql/backups/${file}`;
      // Move each file in the backup to the server's data folder, under the new name.
      const parts = (await pool.request().input("bak", sql.NVarChar, bak).query("RESTORE FILELISTONLY FROM DISK = @bak")).recordset;
      const moves = parts.map((p, i) => `MOVE N'${p.LogicalName.replaceAll("'", "''")}' TO N'/var/opt/mssql/data/${db}_${i}${p.Type === "L" ? ".ldf" : ".mdf"}'`).join(", ");
      await pool.request().input("bak", sql.NVarChar, bak).batch(`RESTORE DATABASE [${db}] FROM DISK = @bak WITH ${moves}, RECOVERY`);
      log("restored", file, "as", db);
    }
  } finally {
    await pool.close();
  }
}

async function setUp() {
  await restoreBackups();
  for (const file of readdirSync("/sql").filter((f) => f.endsWith(".sql")).sort()) {
    const secret = (name) => (process.env[name] ?? "").replaceAll("'", "''");
    const text = readFileSync(path.join("/sql", file), "utf8")
      .replaceAll("$(READER_PASSWORD)", secret("READER_PASSWORD"))
      .replaceAll("$(ORDERS_PASSWORD)", secret("ORDERS_PASSWORD"));
    const pool = await connect("master");
    try {
      for (const batch of text.split(/^\s*GO\s*$/im)) if (batch.trim()) await pool.request().batch(batch);
    } finally {
      await pool.close();
    }
    log("set up", file);
  }
}

const DBS = ["Fabrix", "Ledger", "People", "Sales", "StockLevel"];

async function addDays(pools, from, to) {
  for (let n = from; n <= to; n++) {
    for (const db of DBS) await pools[db].request().input("d", sql.VarChar(10), day(n)).execute("lab.AddDay");
  }
}

function writeExport(folder, name, text) {
  const dir = path.join("/exports", folder);
  mkdirSync(dir, { recursive: true });
  writeFileSync(path.join(dir, name), text);
  const files = readdirSync(dir).filter((f) => f.endsWith(".csv")).sort();
  for (const old of files.slice(0, Math.max(0, files.length - KEEP_FILES))) unlinkSync(path.join(dir, old));
}

async function exportDay(pools, n) {
  const d = day(n);
  const knit = (await pools.Fabrix.request().input("d", sql.VarChar(10), d)
    .query("SELECT * FROM reporting.vw_DailyKnitting WHERE KnitDate = @d ORDER BY Machine, Shift")).recordset;
  if (knit.length) {
    writeExport("Fabrix", `knitting_${d}.csv`, csv(
      ["Date", "Machine", "Shift", "Style", "Colour", "Size", "Garments", "Seconds", "Yarn kg"],
      knit.map((r) => [uk(r.KnitDate), r.Machine, r.Shift, r.Style, r.Colour, r.Size, r.Garments, r.Seconds, Number(r.YarnKg).toFixed(2)]),
    ));
  }
  const absence = (await pools.People.request().input("d", sql.VarChar(10), d)
    .query("SELECT * FROM reporting.vw_Absence WHERE AbsenceDate = @d ORDER BY EmployeeNo")).recordset;
  if (absence.length) {
    writeExport("People", `absence_${d}.csv`, csv(
      ["Date", "Employee No", "Name", "Department", "Type", "Hours"],
      absence.map((r) => [ymd(r.AbsenceDate), r.EmployeeNo, r.Name, r.Department, r.AbsenceType, r.Hours]),
    ));
  }
}

/** The factory's nightly stock list: every item in every location, in its old export style. */
async function exportInventory(pools) {
  const stock = (await pools.Fabrix.request().query("SELECT * FROM reporting.vw_Inventory ORDER BY Category, ItemCode, Location")).recordset;
  const asAt = day(-1);
  writeExport("Fabrix", `inventory_${asAt}.csv`, csv(
    ["AS_AT", "ITEM_CD", "DESCRIPTION", "CATEGORY", "COLOUR", "SIZE", "LOCATION", "QTY_ON_HAND", "UOM", "REORDER_LVL"],
    // UK dates, thousands separators, blank colour and size for trims: as legacy exports are.
    stock.map((r) => [`${asAt.slice(8, 10)}/${asAt.slice(5, 7)}/${asAt.slice(0, 4)}`, r.ItemCode, r.Description.toUpperCase(), r.Category, r.Colour, r.Size, r.Location,
      Number(r.QuantityOnHand).toLocaleString("en-GB", { maximumFractionDigits: r.Unit === "kg" ? 1 : 0 }), r.Unit === "kg" ? "KG" : "EA", Number(r.ReorderLevel).toLocaleString("en-GB")]),
  ));
}

/** Ledger's nightly "open supplier invoices" snapshot, in its old fixed style. */
async function exportLedger(pools) {
  const open = (await pools.Ledger.request().query("SELECT * FROM reporting.vw_OpenSupplierInvoices ORDER BY DueDate, InvoiceNo")).recordset;
  writeExport("Ledger", `AP_OPEN_${day(0).replaceAll("-", "")}.csv`, csv(
    ["INV_NO", "SUPP_NM", "INV_DT", "DUE_DT", "AMT_NZD", "DAYS_OVERDUE"],
    open.map((r) => [r.InvoiceNo, r.Supplier.toUpperCase(), compact(r.InvoiceDate), compact(r.DueDate), Number(r.AmountNZD).toFixed(2), r.DaysOverdue]),
  ));
}

async function tick(first) {
  const pools = Object.fromEntries(await Promise.all(DBS.map(async (db) => [db, await connect(db)])));
  try {
    // Fill in any days missed while the lab was off (all of history the first time).
    await addDays(pools, first ? -HISTORY_DAYS : -7, -1);
    for (let n = -7; n <= -1; n++) await exportDay(pools, n);
    await exportLedger(pools);
    await exportInventory(pools);
    log("up to date for", day(-1));
  } finally {
    await Promise.all(Object.values(pools).map((p) => p.close()));
  }
}

await setUp();
await tick(true);
writeFileSync("/tmp/ready", day(0));
log("lab ready");
let last = day(0);
for (;;) {
  await sleep(10 * 60 * 1000);
  // Each night just after 2am, the "systems" close the day and write their exports.
  const hour = Number(new Intl.DateTimeFormat("en-GB", { timeZone: TZ, hour: "numeric", hourCycle: "h23" }).format(new Date()));
  if (day(0) !== last && hour >= 2) {
    try {
      await tick(false);
      last = day(0);
    } catch (e) {
      log("nightly run failed, will retry:", e.message);
    }
  }
}
