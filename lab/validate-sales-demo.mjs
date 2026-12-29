import sql from "mssql";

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

try {
  await connection.connect();
  const summary = (await connection.request().query(`
    SELECT
      (SELECT COUNT(*) FROM Sales.reporting.vw_SeasonalProductRange) AS RangeRows,
      (SELECT COUNT(DISTINCT Season) FROM Sales.reporting.vw_SeasonalProductRange) AS Seasons,
      (SELECT COUNT(*) FROM Sales.reporting.vw_SeasonalProductRange WHERE Category = 'Gloves') AS GloveRows,
      (SELECT COUNT(*) FROM Sales.reporting.vw_OrderLines) AS OrderLines,
      (SELECT COUNT(*) FROM Sales.reporting.vw_OrderLines WHERE Customer IS NOT NULL AND ProductCode IS NOT NULL AND Quantity > 0) AS CompleteOrderLines,
      (SELECT COUNT(*) FROM (
        SELECT OrderNo FROM Sales.reporting.vw_OrderLines GROUP BY OrderNo HAVING COUNT(*) > 1
      ) multi_line_orders) AS MultiLineOrders,
      (SELECT COUNT(*) FROM (
        SELECT OrderNo FROM Sales.reporting.vw_OrderLines GROUP BY OrderNo HAVING COUNT(DISTINCT CustomerCode) > 1
      ) mixed_customer_orders) AS MixedCustomerOrders,
      (SELECT COUNT(*) FROM (
        SELECT Style, Colour FROM Sales.reporting.vw_SeasonalProductRange
        GROUP BY Style, Colour HAVING COUNT(DISTINCT Season) > 1 AND MIN(SalePriceNZD) < MAX(SalePriceNZD)
      ) seasonally_priced_products) AS PriceChangesBySeason,
      (SELECT COUNT(*) FROM Sales.dbo.STYLE_SEASON WHERE COST_PRC > 0 AND SALE_PRC > COST_PRC) AS ValidPrices,
      (SELECT COUNT(DISTINCT SEASON_CD) FROM Sales.dbo.STYLE_SEASON) AS PricedSeasons,
      (SELECT COUNT(*) FROM Sales.reporting.vw_StyleCatalogue) AS LegacyCatalogueRows,
      (SELECT COUNT(*) FROM Sales.reporting.vw_Customers) AS LegacyCustomerRows,
      (SELECT COUNT(*) FROM Sales.reporting.vw_CustomerSales) AS LegacySalesRows,
      (SELECT COUNT(*) FROM Sales.reporting.vw_CustomerStyles) AS LegacyCustomerStyleRows,
      (SELECT COUNT(*) FROM Sales.reporting.vw_StyleSalesBySeason) AS LegacySeasonSalesRows
  `)).recordset[0];
  if (summary.RangeRows === 0 || summary.Seasons < 3 || summary.GloveRows === 0) {
    throw new Error(`The seasonal range is incomplete: ${JSON.stringify(summary)}`);
  }
  if (summary.OrderLines === 0 || summary.OrderLines !== summary.CompleteOrderLines || summary.MultiLineOrders === 0) {
    throw new Error(`Sales orders do not have complete multi-line product data: ${JSON.stringify(summary)}`);
  }
  if (summary.MixedCustomerOrders !== 0) {
    throw new Error(`A sales order contains lines for more than one customer: ${JSON.stringify(summary)}`);
  }
  if (summary.ValidPrices !== summary.RangeRows || summary.PricedSeasons < 3 || summary.PriceChangesBySeason === 0) {
    throw new Error(`Seasonal cost and sale prices are incomplete: ${JSON.stringify(summary)}`);
  }
  if ([summary.LegacyCatalogueRows, summary.LegacyCustomerRows, summary.LegacySalesRows,
    summary.LegacyCustomerStyleRows, summary.LegacySeasonSalesRows].some((count) => count === 0)) {
    throw new Error(`A legacy Sales reporting view is empty or unavailable: ${JSON.stringify(summary)}`);
  }

  const fabrixViews = (await connection.request().query(`
    SELECT
      OBJECT_ID('Fabrix.reporting.vw_Inventory', 'V') AS Inventory,
      OBJECT_ID('Fabrix.reporting.vw_ReorderNeeded', 'V') AS ReorderNeeded,
      OBJECT_ID('Fabrix.reporting.vw_StockMovements', 'V') AS StockMovements,
      OBJECT_ID('Fabrix.reporting.vw_DailyKnitting', 'V') AS DailyKnitting
  `)).recordset[0];
  if (Object.values(fabrixViews).some((id) => id == null)) {
    throw new Error(`A Fabrix reporting view is unavailable: ${JSON.stringify(fabrixViews)}`);
  }
  console.log(`Sales demo has ${summary.RangeRows} seasonal products, ${summary.OrderLines} complete lines, and ${summary.MultiLineOrders} multi-line orders; Fabrix views remain available.`);
} finally {
  await connection.close();
}
