# Legacy lab

A pretend on-prem server on your own computer, for building and testing agents that take data from old business systems. It runs in Docker and only this computer can reach it.

## What's in it

One SQL Server (2022 Developer edition) running four made-up legacy systems for Fabrix-Koru Knitwear, the example knitwear maker used throughout Bridge's demos. Its stock and knitting system is called Fabrix; the others have plain names (Ledger, People, Sales). You can add your own databases alongside them. Each has old-style tables (`PRD_RUN`, `APINV`, `EMP`…) and tidy read-only views in a `reporting` schema, the way a customer's IT team would usually expose data.

| System | Database | What it holds | Views for agents |
|---|---|---|---|
| Fabrix (stock and knitting) | `Fabrix` | Yarn, trims and finished garments by location, stock movements with timestamps, knitting by machine and shift | `reporting.vw_Inventory`, `reporting.vw_ProductStockLevels`, `reporting.vw_ReorderNeeded`, `reporting.vw_StockMovements`, `reporting.vw_DailyStockActivity`, `reporting.vw_DailyKnitting` |
| Ledger (finance) | `Ledger` | Supplier invoices (yarn spinners, trims) and customer invoices (retailers) | `reporting.vw_OpenSupplierInvoices`, `reporting.vw_OverdueCustomerInvoices`, `reporting.vw_MonthlySpend` |
| People (HR) | `People` | Staff in knitting, linking, warehouse, finance and maintenance; absence; training | `reporting.vw_Headcount`, `reporting.vw_Absence`, `reporting.vw_TrainingDue` |
| Sales (wholesale orders) | `Sales` | Retail customers ordering knitwear by category, style, colour, size and season (AW25 to AW27); per-season cost, sale and retail prices; multi-line orders | `reporting.vw_CustomerSales`, `reporting.vw_CustomerStyles`, `reporting.vw_StyleSalesBySeason`, `reporting.vw_Customers`, `reporting.vw_StyleCatalogue` (customer portal), `reporting.vw_SeasonalProductRange` (one seasonal style and colour with prices), `reporting.vw_OrderLines` (one customer, product and quantity per line) |

- **It has history and keeps going.** The first start fills in 120 days. After that, each night just after 2am, the systems "close the day": new production, stock receipts and issues, dispatches, invoices, payments and absences appear, and fresh CSV exports are written. Fabrix stock activity uses the existing yarn, trim, style, colour and size products; setup only adds missing opening balances and preserves existing stock.
- **Nightly exports**, in the messy formats legacy systems really produce, go to `legacy-lab/exports/`:
  - `Fabrix/inventory_YYYY-MM-DD.csv`: the full stock list, with UK dates, `1,250`-style numbers, and blank colour and size for trims
  - `Fabrix/knitting_YYYY-MM-DD.csv`: garments knitted by machine and shift
  - `Ledger/AP_OPEN_YYYYMMDD.csv`: upper-case names and `yyyymmdd` dates
  - `People/absence_YYYY-MM-DD.csv`
  
  The last 14 files of each are kept.
- **A read-only login, `point_reader`,** can read the `reporting` views and nothing else, like the login you'd ask a customer's IT team for. Fabrix exposes quantities by item and location, totals by product/style/colour/size, reorder exceptions, timestamped movement history, and daily production/dispatch summaries.
- **An order intake in Sales:** `intake.usp_AddOrder` adds a wholesale order the way the sales system's own screens would (orders numbered `WEB` + date + a running number), checks the customer, styles, colours and sizes, and adds an order once per sender's reference. A login, `point_orders` (password `ORDERS_PASSWORD` in `.env`), may run that procedure and nothing else: it can't read or change any table. See `sql/05-order-intake.sql`.
- **A colour- and season-specific knitwear range:** `Sales.dbo.STYLE_SEASON` stores each available style and colour by season with cost, wholesale sale and retail prices in NZD. `reporting.vw_SeasonalProductRange` makes those fields easy to demo; its cost figures are illustrative sample values. The range includes jumpers, cardigans, accessories and merino fingerless gloves. `sql/04-sales.sql` seeds the base range and prices; `sql/06-order-lines.sql` adds AW27 pricing and its early orders.
- **Orders with multiple products:** `ORD_HDR` identifies one customer and season for an order; each `ORD_LIN` references one style, colour and size and stores its quantity and agreed line price. `reporting.vw_OrderLines` shows the customer and complete product for every line, with cost and standard seasonal sale prices alongside the agreed price. Lines are constrained to colours offered by their style, and the intake checks that a product is available in the order's season.
- **Early orders for the next autumn season:** `sql/06-order-lines.sql` adds about 30 early AW27 orders from department store, export and online customers, placed on Tuesdays and Thursdays from mid-September to early December 2026, covering the autumn range over a spread of order dates.
- **Extra customer and order history:** `sql/07-sample-customer-orders.sql` adds five wholesale customers and 20 fixed, repeatable orders across AW25, SS26, AW26 and SS27. The existing Sales reporting views include their customers and lines automatically.

## Using it

You need Docker Desktop installed and running.

```powershell
powershell -ExecutionPolicy Bypass -File legacy-lab\start.ps1
```

- **The first time,** it asks you to accept the SQL Server Developer license. It makes its own passwords and keeps them in `legacy-lab\.env`, which git ignores. Setting up takes a few minutes.
- **Validating Fabrix stock:** with the lab running, run `docker compose exec -T lab npm run test:fabrix-stock`. It reruns Fabrix setup, confirms existing quantities and movement totals remain unchanged, checks every item has a nonnegative quantity, and exercises an idempotent daily close inside a rolled-back test transaction.
- **Validating the knitwear sales demo:** with the lab running, run `docker compose exec -T lab npm run test:sales-demo`. It checks the seasonal range, prices, multi-line order reporting, the existing Sales views, and the four Fabrix view names used by current connections.
- **Letting Bridge add orders to Sales:** on the Sales connection's page, under **Adding orders**, enter procedure `intake.usp_AddOrder`, login `point_orders` and `ORDERS_PASSWORD` from `legacy-lab\.env`. Labs made before the order intake get the password the next time `start.ps1` runs.
- **Connecting it:** in Point, open Configuration → **Connections → Connect a system → A database**. Server `localhost,14333`, tick "Trust the server's own certificate" (the lab makes its own), the database (`Fabrix`, `Sales`, `Ledger` or `People`), login `point_reader` with `READER_PASSWORD` from `legacy-lab\.env`. Bridge tests it and lists the `reporting` views to tick. The script prints these details when it finishes.
- **One connection per database,** as at a real customer. Point running on this computer can reach `localhost` directly; in InLine's cloud the same lab would need a relay, which the setup offers when it can't connect.
- **Export files:** choose "Report files a system exports" and give the folders under `legacy-lab\exports\`. Bridge sets up a relay for them; download its settings into `bridge\` and run `node point-bridge.mjs` there.
- **`stop.ps1`** stops the lab and keeps its data. **`reset.ps1`** deletes its data, so the next start builds it afresh.
- **Looking inside** with a database tool (SQL Server Management Studio, Azure Data Studio, VS Code's mssql extension): connect to `localhost,14333`, user `sa`, with the password from `legacy-lab\.env`.

## Adding your own databases

There are two ways, and you can use both. The lab picks up new ones each time it starts, so after adding run `start.ps1` again, or `docker compose restart lab`.

- **A backup (`.bak`)**, which is how real legacy databases usually arrive. Put it in `legacy-lab\backups\`. It's restored once and named after the file, so `Sales.bak` becomes the `Sales` database. Backup files stay out of git.
- **A SQL script (`.sql`)** that creates tables and fills them. Put it in `legacy-lab\sql\` with a number between the lab's own files and `99-reader.sql`, for example `10-sales.sql`. Separate batches with `GO`, and make it safe to run again (`IF OBJECT_ID(...) IS NULL CREATE TABLE ...`), because every start runs it.

To let agents read a database, give it a `reporting` schema with views over the tables they should see:

```sql
CREATE SCHEMA reporting;
GO
CREATE VIEW reporting.vw_Orders AS SELECT OrderNo, Customer, OrderDate, Total FROM dbo.ORDERS;
```

The read-only login `point_reader` gets read access to the `reporting` schema in every database that has one, and nothing else. Then connect that database on Configuration → Connections and tick its views.

## Two connections

The demos use two connections, one per database: Fabrix (stock and knitting) and Sales. Connect each as above.

Questions to try on Bridge → Ask, Sales connection: "Which customers have bought the cable cardigan?", "Who were our top 10 customers this season?", "Which customers bought in AW25 but not AW26?", or "Show the gloves and jumpers with their colour, season, cost and sale price." Select `reporting.vw_SeasonalProductRange` for seasonal price questions.

For the Fabrix connection, try "How many navy medium cable cardigans are available?", "Which yarns or trims are below reorder level?", or "Show yesterday's knitting, receipts and despatches." Select `reporting.vw_ProductStockLevels`, `reporting.vw_Inventory` and the other relevant Fabrix reporting views.

## Customer ordering to try

On Bridge → **Bridges**, **Fabrix-Koru Knitwear ordering** is the prebuilt example, reading stock from the Sample Fabrix connection and the range from the Sales connection. To build another, use **Build a bridge**, which walks through the same choices. Open its order desk, make a link for a customer (say Harbour Outfitters), open the link, and place a request. Back on the order desk, the request shows stock for each line from Fabrix and the customer's past orders from Sales. The example also brings each request into Bridge (Bridges → Fabrix-Koru Knitwear in the menu), where it can be reviewed in the same way, and adds each accepted order to Sales through the order intake: the request shows the new order's number, and the customer's order history shows it straight away. Customer names must match the sales system's (a link for a customer Sales doesn't have shows why the order couldn't be added). Use **Branding** on the bridge to give both portals the business's logo and colours.

The example also turns each line of every open order in Sales into a line to make (Bridges → Fabrix-Koru Knitwear → **To make** in the menu), from `reporting.vw_OrderLines`, so tick that view when you connect Sales. About 74 open orders and 1,700 lines come through at first. An order accepted in Bridge comes through straight away, and an order keyed straight into Sales comes through at the next check, within about five minutes.

All money in the lab is in NZD. Labs first set up in pounds convert once when the lab worker next starts (`lab.Money` records it), keeping each customer's discount on past orders.

## Agents to try

- "Every weekday at 6am, add the factory's stock list to the Stock levels list in SharePoint." Reads `reporting.vw_Inventory` over SQL, or the nightly inventory export.
- "Every morning, report available quantities by product and warehouse." Reads `Fabrix.reporting.vw_Inventory` or `Fabrix.reporting.vw_ProductStockLevels`; `point_reader` can read the views but not the underlying tables.
- "Every morning, add anything below its reorder level to the Reorder list." Reads `reporting.vw_ReorderNeeded`.
- "Each Monday, put last week's garments knitted by style into the Knitting table in Reports/Fabrix.xlsx." Reads `reporting.vw_DailyKnitting`.
- "Every Friday, list customer invoices more than 14 days overdue in the Credit control list." Needs a Ledger connection.
