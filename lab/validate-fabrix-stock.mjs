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

const seed = readFileSync("/sql/01-fabrix.sql", "utf8");

async function runSeed(pool) {
  for (const batch of seed.split(/^\s*GO\s*$/im)) {
    if (batch.trim()) await pool.request().batch(batch);
  }
}

async function snapshot(pool) {
  const balances = (await pool.request().query(`
    SELECT i.ITEM_CD, i.ITEM_DESC, i.STYLE_CD, i.COLOUR, i.SIZE_CD, i.REORDER_LVL, i.UNIT_COST,
           b.LOC_CD, b.QTY_OH, b.LAST_MOVE_DT
    FROM Fabrix.dbo.ITEM_MST i
    LEFT JOIN Fabrix.dbo.STK_BAL b ON b.ITEM_CD = i.ITEM_CD
    ORDER BY i.ITEM_CD, b.LOC_CD
  `)).recordset;
  const movements = (await pool.request().query(`
    SELECT COUNT(*) AS MovementCount, SUM(QTY) AS NetMovement
    FROM Fabrix.dbo.STK_TRN
  `)).recordset[0];
  return { balances, movements };
}

try {
  await connection.connect();
  const before = await snapshot(connection);
  await runSeed(connection);
  const once = await snapshot(connection);
  await runSeed(connection);
  const twice = await snapshot(connection);

  if (JSON.stringify(before) !== JSON.stringify(once)) {
    throw new Error(`Fabrix setup changed existing stock data: ${JSON.stringify({ before, once })}`);
  }
  if (JSON.stringify(once) !== JSON.stringify(twice)) {
    throw new Error(`Fabrix setup changed stock data on rerun: ${JSON.stringify({ once, twice })}`);
  }

  const invalid = (await connection.request().query(`
    SELECT i.ITEM_CD, SUM(b.QTY_OH) AS AvailableQuantity
    FROM Fabrix.dbo.ITEM_MST i
    LEFT JOIN Fabrix.dbo.STK_BAL b ON b.ITEM_CD = i.ITEM_CD
    GROUP BY i.ITEM_CD
    HAVING COUNT(b.ITEM_CD) = 0 OR SUM(b.QTY_OH) IS NULL OR SUM(b.QTY_OH) < 0 OR MIN(b.QTY_OH) < 0
  `)).recordset;
  if (invalid.length) throw new Error(`Items without nonnegative available stock: ${JSON.stringify(invalid)}`);

  const views = (await connection.request().query(`
    SELECT
      (SELECT COUNT(*) FROM Fabrix.dbo.ITEM_MST) AS ProductCount,
      (SELECT COUNT(*) FROM Fabrix.reporting.vw_ProductStockLevels) AS ReportedProductCount
  `)).recordset[0];
  if (views.ProductCount < 1 || views.ProductCount !== views.ReportedProductCount) {
    throw new Error(`Product stock view omits items: ${JSON.stringify(views)}`);
  }

  await connection.request().batch(`
    BEGIN TRY
      BEGIN TRANSACTION;
      EXEC Fabrix.lab.AddDay @d = '2099-01-05';
      DECLARE @firstCount int = (SELECT COUNT(*) FROM Fabrix.dbo.STK_TRN WHERE TRN_DT = '2099-01-05');
      EXEC Fabrix.lab.AddDay @d = '2099-01-05';
      IF @firstCount <> (SELECT COUNT(*) FROM Fabrix.dbo.STK_TRN WHERE TRN_DT = '2099-01-05')
        THROW 51002, 'Daily Fabrix stock activity was duplicated on rerun.', 1;
      IF @firstCount = 0 THROW 51003, 'Daily Fabrix stock activity was not generated.', 1;
      IF EXISTS (
        SELECT 1 FROM Fabrix.dbo.STK_TRN
        WHERE TRN_DT = '2099-01-05' AND (TRN_AT IS NULL OR CONVERT(date, TRN_AT) <> TRN_DT)
      ) THROW 51004, 'Daily stock movements have missing or invalid timestamps.', 1;
      IF EXISTS (
        SELECT i.ITEM_CD FROM Fabrix.dbo.ITEM_MST i
        LEFT JOIN Fabrix.dbo.STK_BAL b ON b.ITEM_CD = i.ITEM_CD
        GROUP BY i.ITEM_CD HAVING COUNT(b.ITEM_CD) = 0 OR MIN(b.QTY_OH) < 0
      ) THROW 51005, 'A Fabrix item has no stock balance or a negative location balance.', 1;
      ROLLBACK TRANSACTION;
    END TRY
    BEGIN CATCH
      IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
      THROW;
    END CATCH
  `);
  console.log(`Fabrix setup is rerunnable; ${views.ProductCount} products have nonnegative stock and daily activity is idempotent.`);
} finally {
  await connection.close();
}
