-- Sales: early orders for Autumn/Winter 2027, so the open orders cover the whole range, and every
-- order's line items in one view. Each line is one style, colour and size; an order has many.
-- Safe to rerun: the season and the early orders are only added once.
USE Sales;
GO
-- Autumn/Winter 2027. Its ordering window opens in January, as usual. The lab's daily orders move on
-- to it then, instead of stopping when spring/summer ordering closes.
IF NOT EXISTS (SELECT 1 FROM dbo.SEASON_MST WHERE SEASON_CD = 'AW27')
INSERT dbo.SEASON_MST VALUES ('AW27', 'Autumn/Winter 2027', 'AW', 5, '2027-01-04', '2027-04-30', '2027-07-01');
EXEC lab.SeedSeasonPrices @season = 'AW27';
GO
-- Key accounts (department stores, export and online) order Autumn/Winter 2027 early, at the
-- autumn preview: on Tuesdays and Thursdays from mid-September. Their order numbers end 51, 52...
-- so they never clash with the day's ordinary orders.
CREATE OR ALTER PROCEDURE lab.AddPreviewDay @d date AS
BEGIN
  SET NOCOUNT ON;
  IF DATENAME(weekday, @d) NOT IN ('Tuesday', 'Thursday') OR @d >= CAST(GETDATE() AS date)
     OR EXISTS (SELECT 1 FROM dbo.ORD_HDR WHERE ORD_NO LIKE CONCAT('SO', FORMAT(@d, 'yyMMdd'), '5%')) RETURN;
  DECLARE @ds varchar(10) = CONVERT(varchar(10), @d, 23);
  DECLARE @new TABLE (ORD_NO varchar(14), CUST_CD char(6));

  INSERT dbo.ORD_HDR (ORD_NO, ORD_DT, CUST_CD, SEASON_CD, CANC_FLG)
  OUTPUT inserted.ORD_NO, inserted.CUST_CD INTO @new
  SELECT CONCAT('SO', FORMAT(@d, 'yyMMdd'), 5, ROW_NUMBER() OVER (ORDER BY c.CUST_CD)), @d, c.CUST_CD, 'AW27', 'N'
  FROM dbo.CUST_MST c
  WHERE c.CUST_TYP IN ('Department store', 'Export', 'Online') AND c.SINCE <= @d AND (c.UNTIL IS NULL OR c.UNTIL >= @d)
    AND lab.h(CONCAT('p', @ds, c.CUST_CD)) % 1000 < 170;

  -- The same kind of order as the daily ones: the styles this customer goes for, a few colours each, a run of sizes.
  INSERT dbo.ORD_LIN (ORD_NO, LIN_NO, STYLE_CD, COLOUR, SIZE_CD, QTY, UNIT_PRC)
  SELECT n.ORD_NO, ROW_NUMBER() OVER (PARTITION BY n.ORD_NO ORDER BY s.STYLE_CD, k.COLOUR, z.SEQ), s.STYLE_CD, k.COLOUR, z.SIZE_CD,
         z.CURVE * c.PACK * (1 + lab.h(CONCAT('q', n.ORD_NO, s.STYLE_CD, k.COLOUR)) % 2),
         CAST(price.SALE_PRC * (100 - c.DISC_PCT) / 100 AS decimal(8, 2))
  FROM @new n
  JOIN dbo.CUST_MST c ON c.CUST_CD = n.CUST_CD
  JOIN dbo.CUST_PREF p ON p.CUST_CD = c.CUST_CD
  JOIN dbo.STYLE_MST s ON s.GRP_CD = p.GRP_CD AND s.SEASON_TYP IN ('AW', 'ALL')
  JOIN dbo.STYLE_COL k ON k.STYLE_CD = s.STYLE_CD
  JOIN dbo.STYLE_SEASON price ON price.SEASON_CD = 'AW27' AND price.STYLE_CD = s.STYLE_CD AND price.COLOUR = k.COLOUR
  JOIN dbo.SIZE_MST z ON (s.ONE_SIZE = 1 AND z.SIZE_CD = 'OS') OR (s.ONE_SIZE = 0 AND z.SIZE_CD <> 'OS')
  WHERE lab.h(CONCAT('s', n.ORD_NO, s.STYLE_CD)) % 100 < p.PCT
    AND lab.h(CONCAT('c', n.ORD_NO, s.STYLE_CD, k.COLOUR)) % 100 < 40;

  DELETE h FROM dbo.ORD_HDR h JOIN @new n ON n.ORD_NO = h.ORD_NO WHERE NOT EXISTS (SELECT 1 FROM dbo.ORD_LIN l WHERE l.ORD_NO = h.ORD_NO);
END
GO
DECLARE @d date = '2026-09-15';
WHILE @d <= '2026-12-10'
BEGIN
  EXEC lab.AddPreviewDay @d;
  SET @d = DATEADD(day, 1, @d);
END
GO
-- Every order's line items, one row each: what to make, how many, and when it's wanted. "Wanted by"
-- is the date the customer asked for on orders that came in through the order intake, otherwise
-- the day the season starts shipping.
CREATE OR ALTER VIEW reporting.vw_OrderLines AS
SELECT h.ORD_NO AS OrderNo, l.LIN_NO AS LineNumber, h.ORD_DT AS OrderDate, h.SEASON_CD AS Season,
       c.CUST_CD AS CustomerCode, c.CUST_NM AS Customer,
       CONCAT(h.SEASON_CD, '-', l.STYLE_CD, '-', UPPER(REPLACE(l.COLOUR, ' ', '-')), '-', l.SIZE_CD) AS ProductCode,
       g.GRP_DESC AS ProductGroup, s.STYLE_CD AS Style, s.STYLE_DESC AS Product, s.STYLE_DESC AS StyleName, l.COLOUR AS Colour, l.SIZE_CD AS Size,
       l.QTY AS Quantity, l.UNIT_PRC AS UnitPriceNZD, CAST(l.QTY * l.UNIT_PRC AS decimal(12, 2)) AS ValueNZD,
       price.COST_PRC AS CostPriceNZD, price.SALE_PRC AS SalePriceNZD,
       COALESCE(w.DELIV_DT, se.SHIP_FROM) AS WantedBy,
       CASE WHEN h.CANC_FLG = 'Y' THEN 'Cancelled' WHEN se.SHIP_FROM <= CAST(GETDATE() AS date) THEN 'Shipped' ELSE 'Open' END AS OrderStatus
FROM dbo.ORD_LIN l
JOIN dbo.ORD_HDR h ON h.ORD_NO = l.ORD_NO
JOIN dbo.SEASON_MST se ON se.SEASON_CD = h.SEASON_CD
JOIN dbo.CUST_MST c ON c.CUST_CD = h.CUST_CD
JOIN dbo.STYLE_MST s ON s.STYLE_CD = l.STYLE_CD
JOIN dbo.GRP_MST g ON g.GRP_CD = s.GRP_CD
JOIN dbo.STYLE_SEASON price ON price.SEASON_CD = h.SEASON_CD AND price.STYLE_CD = l.STYLE_CD AND price.COLOUR = l.COLOUR
LEFT JOIN intake.WEB_ORD w ON w.ORD_NO = h.ORD_NO;
GO
