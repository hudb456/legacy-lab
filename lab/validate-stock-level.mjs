import sql from "mssql";
import { readFileSync } from "node:fs";

const connection = new sql.ConnectionPool({
  server: "sql",
  port: 1433,
  user: "sa",
  password: process.env.SA_PASSWORD,
  database: "master",
  pool: { max: 1, min: 0 },
  options: { encrypt: true, trustServerCertificate: true },
  requestTimeout: 120000,
});

const seed = readFileSync("/sql/07-stock-level.sql", "utf8");

async function runSeed(pool) {
  for (const batch of seed.split(/^\s*GO\s*$/im)) {
    if (batch.trim()) await pool.request().batch(batch);
  }
}

async function snapshot(pool) {
  const products = (await pool.request().query(`
    SELECT p.ProductCode, p.ProductName, p.ProductCategory, p.ReorderLevel, p.UnitCostNZD,
           l.LocationCode, b.AvailableQuantity, b.LastMovementAt
    FROM StockLevel.dbo.Product p
    JOIN StockLevel.dbo.InventoryBalance b ON b.ProductID = p.ProductID
    JOIN StockLevel.dbo.Location l ON l.LocationID = b.LocationID
    ORDER BY p.ProductCode, l.LocationCode
  `)).recordset;
  const movements = (await pool.request().query(`
    SELECT COUNT(*) AS MovementCount, SUM(Quantity) AS NetMovement
    FROM StockLevel.dbo.StockMovement
  `)).recordset[0];
  return { products, movements };
}

try {
  await connection.connect();
  const before = await snapshot(connection);
  await runSeed(connection);
  const once = await snapshot(connection);
  await runSeed(connection);
  const twice = await snapshot(connection);

  if (JSON.stringify(before) !== JSON.stringify(once)) {
    throw new Error(`StockLevel seed changed existing data: ${JSON.stringify({ before, once })}`);
  }
  if (JSON.stringify(once) !== JSON.stringify(twice)) {
    throw new Error(`StockLevel seed changed existing data on rerun: ${JSON.stringify({ once, twice })}`);
  }

  const invalid = (await connection.request().query(`
    SELECT p.ProductCode, SUM(b.AvailableQuantity) AS AvailableQuantity
    FROM StockLevel.dbo.Product p
    LEFT JOIN StockLevel.dbo.InventoryBalance b ON b.ProductID = p.ProductID
    GROUP BY p.ProductCode
    HAVING SUM(b.AvailableQuantity) IS NULL OR SUM(b.AvailableQuantity) < 0
  `)).recordset;
  if (invalid.length) throw new Error(`Products without nonnegative available stock: ${JSON.stringify(invalid)}`);
  if (new Set(once.products.map((product) => product.ProductCode)).size < 20
      || new Set(once.products.map((product) => product.LocationCode)).size < 7) {
    throw new Error(`StockLevel sample is incomplete: ${JSON.stringify(once)}`);
  }
  await connection.request().batch(`
    BEGIN TRY
      BEGIN TRANSACTION;
      EXEC StockLevel.lab.AddDay @d = '2099-01-01';
      DECLARE @firstCount int = (SELECT COUNT(*) FROM StockLevel.dbo.StockMovement WHERE ActivityDate = '2099-01-01');
      EXEC StockLevel.lab.AddDay @d = '2099-01-01';
      IF @firstCount <> (SELECT COUNT(*) FROM StockLevel.dbo.StockMovement WHERE ActivityDate = '2099-01-01')
        THROW 51002, 'Daily stock activity was duplicated on rerun.', 1;
      IF @firstCount < 40 THROW 51003, 'Daily stock activity did not cover every product.', 1;
      IF EXISTS (
        SELECT p.ProductID FROM StockLevel.dbo.Product p
        LEFT JOIN StockLevel.dbo.InventoryBalance b ON b.ProductID = p.ProductID
        GROUP BY p.ProductID HAVING SUM(b.AvailableQuantity) IS NULL OR SUM(b.AvailableQuantity) < 0
      ) THROW 51004, 'A product has no available quantity or a negative balance.', 1;
      ROLLBACK TRANSACTION;
    END TRY
    BEGIN CATCH
      IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
      THROW;
    END CATCH
  `);
  console.log(`StockLevel seed is rerunnable; ${new Set(once.products.map((product) => product.ProductCode)).size} products have nonnegative available stock. Daily activity is idempotent.`);
  if (before.products.length !== once.products.length) {
    console.log(`Seed added ${once.products.length - before.products.length} product-location balances.`);
  }
} finally {
  await connection.close();
}
