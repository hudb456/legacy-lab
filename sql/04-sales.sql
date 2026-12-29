-- Sales: a pretend on-prem wholesale order system for Fabrix-Koru Knitwear. Retailers order
-- styles by colour and size for each season (Autumn/Winter, Spring/Summer). Old-style table
-- names on purpose; agents read the tidy views in the "reporting" schema. All names are made up.
IF DB_ID('Sales') IS NULL CREATE DATABASE Sales;
GO
USE Sales;
GO
IF SCHEMA_ID('reporting') IS NULL EXEC('CREATE SCHEMA reporting');
GO
IF SCHEMA_ID('lab') IS NULL EXEC('CREATE SCHEMA lab');
GO
CREATE OR ALTER FUNCTION lab.h (@s nvarchar(200)) RETURNS int WITH SCHEMABINDING AS
BEGIN
  RETURN CAST(SUBSTRING(HASHBYTES('MD5', @s), 1, 4) AS int) & 2147483647;
END
GO
IF OBJECT_ID('dbo.SEASON_MST') IS NULL
CREATE TABLE dbo.SEASON_MST (SEASON_CD char(4) PRIMARY KEY, SEASON_DESC varchar(30) NOT NULL, SEASON_TYP char(2) NOT NULL, SEQ tinyint NOT NULL,
  ORD_FROM date NOT NULL, ORD_TO date NOT NULL, SHIP_FROM date NOT NULL);
IF OBJECT_ID('dbo.GRP_MST') IS NULL
CREATE TABLE dbo.GRP_MST (GRP_CD char(3) PRIMARY KEY, GRP_DESC varchar(30) NOT NULL);
IF OBJECT_ID('dbo.STYLE_MST') IS NULL
CREATE TABLE dbo.STYLE_MST (STYLE_CD char(3) PRIMARY KEY, STYLE_DESC varchar(40) NOT NULL, GRP_CD char(3) NOT NULL REFERENCES dbo.GRP_MST,
  SEASON_TYP char(3) NOT NULL, -- AW, SS or ALL
  ONE_SIZE bit NOT NULL, WSP decimal(8, 2) NOT NULL, RRP decimal(8, 2) NOT NULL);
IF OBJECT_ID('dbo.STYLE_COL') IS NULL
CREATE TABLE dbo.STYLE_COL (STYLE_CD char(3) NOT NULL REFERENCES dbo.STYLE_MST, COLOUR varchar(20) NOT NULL, PRIMARY KEY (STYLE_CD, COLOUR));
IF OBJECT_ID('dbo.SIZE_MST') IS NULL
CREATE TABLE dbo.SIZE_MST (SIZE_CD varchar(3) PRIMARY KEY, SEQ tinyint NOT NULL, CURVE tinyint NOT NULL);
IF OBJECT_ID('dbo.CUST_MST') IS NULL
CREATE TABLE dbo.CUST_MST (CUST_CD char(6) PRIMARY KEY, CUST_NM varchar(50) NOT NULL, CUST_TYP varchar(20) NOT NULL, COUNTRY varchar(20) NOT NULL,
  REGION varchar(20) NOT NULL, REP_NM varchar(30) NOT NULL, SINCE date NOT NULL, UNTIL date NULL,
  ORD_RATE smallint NOT NULL, -- chance of an order on a weekday in the ordering window, per thousand
  PACK tinyint NOT NULL, DISC_PCT decimal(4, 1) NOT NULL);
IF OBJECT_ID('dbo.CUST_PREF') IS NULL
CREATE TABLE dbo.CUST_PREF (CUST_CD char(6) NOT NULL REFERENCES dbo.CUST_MST, GRP_CD char(3) NOT NULL REFERENCES dbo.GRP_MST, PCT tinyint NOT NULL,
  PRIMARY KEY (CUST_CD, GRP_CD));
IF OBJECT_ID('dbo.ORD_HDR') IS NULL
CREATE TABLE dbo.ORD_HDR (ORD_NO varchar(14) PRIMARY KEY, ORD_DT date NOT NULL, CUST_CD char(6) NOT NULL REFERENCES dbo.CUST_MST,
  SEASON_CD char(4) NOT NULL REFERENCES dbo.SEASON_MST, CANC_FLG char(1) NOT NULL DEFAULT 'N');
IF OBJECT_ID('dbo.ORD_LIN') IS NULL
CREATE TABLE dbo.ORD_LIN (ORD_NO varchar(14) NOT NULL REFERENCES dbo.ORD_HDR, LIN_NO smallint NOT NULL, STYLE_CD char(3) NOT NULL REFERENCES dbo.STYLE_MST,
  COLOUR varchar(20) NOT NULL, SIZE_CD varchar(3) NOT NULL REFERENCES dbo.SIZE_MST, QTY int NOT NULL, UNIT_PRC decimal(8, 2) NOT NULL, PRIMARY KEY (ORD_NO, LIN_NO));
GO
IF NOT EXISTS (SELECT 1 FROM dbo.SEASON_MST)
INSERT dbo.SEASON_MST VALUES
  ('AW25', 'Autumn/Winter 2025', 'AW', 1, '2025-01-06', '2025-04-30', '2025-07-01'),
  ('SS26', 'Spring/Summer 2026', 'SS', 2, '2025-07-01', '2025-10-31', '2026-01-12'),
  ('AW26', 'Autumn/Winter 2026', 'AW', 3, '2026-01-05', '2026-04-30', '2026-07-01'),
  ('SS27', 'Spring/Summer 2027', 'SS', 4, '2026-07-01', '2026-12-31', '2027-01-11');
IF NOT EXISTS (SELECT 1 FROM dbo.GRP_MST)
INSERT dbo.GRP_MST VALUES ('JMP', 'Jumpers'), ('CRD', 'Cardigans'), ('ACC', 'Accessories'), ('LWT', 'Lightweight knits');
INSERT dbo.GRP_MST (GRP_CD, GRP_DESC)
SELECT 'GLV', 'Gloves' WHERE NOT EXISTS (SELECT 1 FROM dbo.GRP_MST WHERE GRP_CD = 'GLV');
IF NOT EXISTS (SELECT 1 FROM dbo.STYLE_MST)
INSERT dbo.STYLE_MST VALUES
  ('CRW', 'Merino crew neck jumper', 'JMP', 'ALL', 0, 38.00, 85.00), ('VNK', 'Merino V-neck jumper', 'JMP', 'ALL', 0, 38.00, 85.00),
  ('ZIP', 'Lambswool quarter-zip', 'JMP', 'AW', 0, 44.00, 99.00), ('FIS', 'Fair Isle yoke jumper', 'JMP', 'AW', 0, 58.00, 135.00),
  ('GNS', 'Guernsey jumper', 'JMP', 'AW', 0, 52.00, 120.00), ('CBL', 'Cable knit cardigan', 'CRD', 'AW', 0, 55.00, 125.00),
  ('SHW', 'Shawl collar cardigan', 'CRD', 'AW', 0, 62.00, 145.00), ('CTC', 'Cotton cardigan', 'CRD', 'SS', 0, 40.00, 89.00),
  ('BNE', 'Ribbed beanie', 'ACC', 'AW', 1, 9.00, 22.00), ('SCF', 'Lambswool scarf', 'ACC', 'AW', 1, 16.00, 39.00),
  ('MIT', 'Fingerless mitts', 'ACC', 'AW', 1, 8.00, 19.00), ('CTN', 'Cotton crew neck jumper', 'LWT', 'SS', 0, 32.00, 69.00),
  ('LIN', 'Linen blend knitted tee', 'LWT', 'SS', 0, 28.00, 59.00), ('BTN', 'Breton stripe jumper', 'LWT', 'SS', 0, 36.00, 79.00);
INSERT dbo.STYLE_MST (STYLE_CD, STYLE_DESC, GRP_CD, SEASON_TYP, ONE_SIZE, WSP, RRP)
SELECT 'GLO', 'Merino fingerless gloves', 'GLV', 'AW', 1, 26.00, 59.00
WHERE NOT EXISTS (SELECT 1 FROM dbo.STYLE_MST WHERE STYLE_CD = 'GLO');
IF NOT EXISTS (SELECT 1 FROM dbo.STYLE_COL)
INSERT dbo.STYLE_COL (STYLE_CD, COLOUR)
SELECT s.STYLE_CD, c.value FROM (VALUES
  ('CRW', 'Navy,Oatmeal,Bottle green,Charcoal,Burgundy'), ('VNK', 'Navy,Charcoal,Grey marl'), ('ZIP', 'Navy,Oatmeal,Bottle green,Charcoal'),
  ('FIS', 'Oatmeal,Navy,Grey marl'), ('GNS', 'Navy,Ecru'), ('CBL', 'Navy,Oatmeal,Bottle green,Charcoal'), ('SHW', 'Oatmeal,Charcoal,Burgundy'),
  ('CTC', 'Ecru,Sky blue,Navy'), ('BNE', 'Navy,Mustard,Burgundy,Grey marl'), ('SCF', 'Navy,Mustard,Burgundy,Grey marl'), ('MIT', 'Navy,Grey marl,Mustard'),
  ('CTN', 'Ecru,Sky blue,Navy,Sage'), ('LIN', 'Ecru,Sage,Sky blue'), ('BTN', 'Navy/Ecru,Red/Ecru')) s (STYLE_CD, COLS)
CROSS APPLY STRING_SPLIT(s.COLS, ',') c;
INSERT dbo.STYLE_COL (STYLE_CD, COLOUR)
SELECT 'GLO', c.COLOUR
FROM (VALUES ('Navy'), ('Oatmeal'), ('Burgundy')) c (COLOUR)
WHERE NOT EXISTS (SELECT 1 FROM dbo.STYLE_COL x WHERE x.STYLE_CD = 'GLO' AND x.COLOUR = c.COLOUR);
IF NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = 'FK_ORD_LIN_STYLE_COLOUR' AND parent_object_id = OBJECT_ID('dbo.ORD_LIN'))
  ALTER TABLE dbo.ORD_LIN WITH CHECK ADD CONSTRAINT FK_ORD_LIN_STYLE_COLOUR
    FOREIGN KEY (STYLE_CD, COLOUR) REFERENCES dbo.STYLE_COL (STYLE_CD, COLOUR);
IF NOT EXISTS (SELECT 1 FROM dbo.SIZE_MST)
INSERT dbo.SIZE_MST VALUES ('S', 1, 2), ('M', 2, 4), ('L', 3, 4), ('XL', 4, 2), ('OS', 9, 12);
IF NOT EXISTS (SELECT 1 FROM dbo.CUST_MST)
INSERT dbo.CUST_MST VALUES
  ('C00100', 'Harbour Outfitters', 'Independent', 'UK', 'South West', 'Jo Patel', '2019-03-01', NULL, 22, 1, 0),
  ('C00101', 'Fellside Country Clothing', 'Independent', 'UK', 'North West', 'Jo Patel', '2018-09-01', NULL, 25, 1, 0),
  ('C00102', 'Northgate Department Store', 'Department store', 'UK', 'North East', 'Dan Reid', '2016-01-01', NULL, 35, 4, 12.5),
  ('C00103', 'Coastline Gift Shops', 'Gift shops', 'UK', 'South West', 'Dan Reid', '2020-02-01', NULL, 20, 2, 5),
  ('C00104', 'Heather & Pine Boutique', 'Independent', 'UK', 'Scotland', 'Amira Khan', '2021-05-01', NULL, 18, 1, 0),
  ('C00105', 'Tweedale Menswear', 'Independent', 'UK', 'Scotland', 'Amira Khan', '2017-08-01', NULL, 18, 1, 0),
  ('C00106', 'Marlowe & Finch', 'Department store', 'UK', 'London', 'Dan Reid', '2015-01-01', NULL, 30, 3, 10),
  ('C00107', 'Woolpack Rooms', 'Independent', 'UK', 'Yorkshire', 'Jo Patel', '2019-10-01', NULL, 20, 1, 0),
  ('C00108', 'Anchor & Fern', 'Online', 'UK', 'Online', 'Amira Khan', '2022-01-01', NULL, 40, 2, 7.5),
  ('C00109', 'Brook & Bramble', 'Online', 'UK', 'Online', 'Amira Khan', '2023-03-01', NULL, 30, 2, 5),
  ('C00110', 'Seaview Golf Club Shop', 'Golf and leisure', 'UK', 'South East', 'Dan Reid', '2020-06-01', NULL, 15, 1, 0),
  ('C00111', 'Ridgeway Farm Shops', 'Farm shops', 'UK', 'Midlands', 'Jo Patel', '2021-09-01', NULL, 15, 1, 0),
  ('C00112', 'Kiso Trading', 'Export', 'Japan', 'Export', 'Amira Khan', '2018-02-01', NULL, 12, 4, 15),
  ('C00113', 'Nordlys Living', 'Export', 'Norway', 'Export', 'Amira Khan', '2022-08-01', NULL, 14, 3, 12.5),
  ('C00114', 'Atelier Laine', 'Export', 'France', 'Export', 'Amira Khan', '2024-01-01', NULL, 12, 2, 10),
  ('C00115', 'Peakland Outdoor', 'Independent', 'UK', 'Midlands', 'Jo Patel', '2020-01-01', NULL, 20, 1, 0),
  ('C00116', 'Lakeside Hotel Boutiques', 'Hotel shops', 'UK', 'North West', 'Jo Patel', '2026-02-01', NULL, 18, 1, 0),
  ('C00117', 'Halden & Co', 'Department store', 'UK', 'Midlands', 'Dan Reid', '2014-05-01', '2025-12-31', 28, 3, 10);
IF NOT EXISTS (SELECT 1 FROM dbo.CUST_PREF)
INSERT dbo.CUST_PREF (CUST_CD, GRP_CD, PCT)
SELECT p.CUST_CD, g.GRP_CD, CASE g.GRP_CD WHEN 'JMP' THEN p.J WHEN 'CRD' THEN p.C WHEN 'ACC' THEN p.A WHEN 'GLV' THEN 40 ELSE p.L END
FROM (VALUES ('C00100', 60, 30, 40, 50), ('C00101', 70, 50, 60, 20), ('C00102', 70, 60, 60, 60), ('C00103', 20, 0, 90, 30), ('C00104', 50, 70, 40, 40),
             ('C00105', 80, 30, 30, 30), ('C00106', 60, 60, 50, 70), ('C00107', 60, 60, 70, 20), ('C00108', 60, 40, 50, 60), ('C00109', 40, 50, 60, 50),
             ('C00110', 90, 10, 30, 40), ('C00111', 20, 20, 80, 10), ('C00112', 70, 60, 30, 40), ('C00113', 80, 50, 60, 10), ('C00114', 50, 70, 30, 50),
             ('C00115', 60, 20, 70, 30), ('C00116', 30, 30, 60, 30), ('C00117', 60, 50, 50, 50)) p (CUST_CD, J, C, A, L)
CROSS JOIN dbo.GRP_MST g;
INSERT dbo.CUST_PREF (CUST_CD, GRP_CD, PCT)
SELECT c.CUST_CD, 'GLV', 40
FROM dbo.CUST_MST c
WHERE NOT EXISTS (SELECT 1 FROM dbo.CUST_PREF p WHERE p.CUST_CD = c.CUST_CD AND p.GRP_CD = 'GLV');
GO
-- Adds one weekday's orders: customers order during each season's ordering window. Same day,
-- same orders, so it's safe to rerun.
-- Prices are in NZD, at New Zealand price points. Labs set up in pounds convert once; past
-- orders keep each customer's discount.
IF OBJECT_ID('lab.Money') IS NULL CREATE TABLE lab.Money (Currency char(3) NOT NULL);
GO
IF NOT EXISTS (SELECT 1 FROM lab.Money WHERE Currency = 'NZD')
BEGIN
  BEGIN TRAN;
  DECLARE @nzd TABLE (STYLE_CD char(3) PRIMARY KEY, WSP decimal(8, 2), RRP decimal(8, 2));
  INSERT @nzd VALUES ('CRW', 85, 189), ('VNK', 85, 189), ('ZIP', 98, 219), ('FIS', 129, 299), ('GNS', 115, 269), ('CBL', 122, 279), ('SHW', 138, 319),
    ('CTC', 89, 199), ('BNE', 20, 49), ('SCF', 36, 89), ('MIT', 18, 42), ('CTN', 71, 155), ('LIN', 62, 129), ('BTN', 80, 175), ('GLO', 26, 59);
  UPDATE l SET UNIT_PRC = ROUND(l.UNIT_PRC * n.WSP / s.WSP, 2)
  FROM dbo.ORD_LIN l JOIN dbo.STYLE_MST s ON s.STYLE_CD = l.STYLE_CD JOIN @nzd n ON n.STYLE_CD = l.STYLE_CD;
  UPDATE s SET WSP = n.WSP, RRP = n.RRP FROM dbo.STYLE_MST s JOIN @nzd n ON n.STYLE_CD = s.STYLE_CD;
  DELETE lab.Money; INSERT lab.Money VALUES ('NZD');
  COMMIT;
END
GO
IF OBJECT_ID('dbo.STYLE_SEASON') IS NULL
CREATE TABLE dbo.STYLE_SEASON (
  SEASON_CD char(4) NOT NULL REFERENCES dbo.SEASON_MST,
  STYLE_CD char(3) NOT NULL,
  COLOUR varchar(20) NOT NULL,
  COST_PRC decimal(8, 2) NOT NULL,
  SALE_PRC decimal(8, 2) NOT NULL,
  RRP decimal(8, 2) NOT NULL,
  CONSTRAINT PK_STYLE_SEASON PRIMARY KEY (SEASON_CD, STYLE_CD, COLOUR),
  CONSTRAINT FK_STYLE_SEASON_STYLE_COLOUR FOREIGN KEY (STYLE_CD, COLOUR) REFERENCES dbo.STYLE_COL (STYLE_CD, COLOUR)
);
GO
CREATE OR ALTER PROCEDURE lab.SeedSeasonPrices @season char(4) AS
BEGIN
  SET NOCOUNT ON;
  INSERT dbo.STYLE_SEASON (SEASON_CD, STYLE_CD, COLOUR, COST_PRC, SALE_PRC, RRP)
  SELECT se.SEASON_CD, sty.STYLE_CD, col.COLOUR,
         CAST(ROUND(sty.WSP * (1 + (se.SEQ - 1) * 0.025) * 0.44, 2) AS decimal(8, 2)),
         CAST(ROUND(sty.WSP * (1 + (se.SEQ - 1) * 0.025), 2) AS decimal(8, 2)),
         CAST(ROUND(sty.RRP * (1 + (se.SEQ - 1) * 0.025), 2) AS decimal(8, 2))
  FROM dbo.SEASON_MST se
  JOIN dbo.STYLE_MST sty ON sty.SEASON_TYP IN (se.SEASON_TYP, 'ALL')
  JOIN dbo.STYLE_COL col ON col.STYLE_CD = sty.STYLE_CD
  WHERE se.SEASON_CD = @season
    AND NOT EXISTS (
      SELECT 1 FROM dbo.STYLE_SEASON p
      WHERE p.SEASON_CD = se.SEASON_CD AND p.STYLE_CD = sty.STYLE_CD AND p.COLOUR = col.COLOUR
    );
END
GO
DECLARE season_cursor CURSOR LOCAL FAST_FORWARD FOR SELECT SEASON_CD FROM dbo.SEASON_MST ORDER BY SEQ;
DECLARE @season_cd char(4);
OPEN season_cursor;
FETCH NEXT FROM season_cursor INTO @season_cd;
WHILE @@FETCH_STATUS = 0
BEGIN
  EXEC lab.SeedSeasonPrices @season = @season_cd;
  FETCH NEXT FROM season_cursor INTO @season_cd;
END
CLOSE season_cursor;
DEALLOCATE season_cursor;
GO
CREATE OR ALTER PROCEDURE lab.AddDay @d date AS
BEGIN
  SET NOCOUNT ON;
  IF DATENAME(weekday, @d) IN ('Saturday', 'Sunday') OR EXISTS (SELECT 1 FROM dbo.ORD_HDR WHERE ORD_DT = @d) RETURN;
  DECLARE @season char(4) = (SELECT TOP 1 SEASON_CD FROM dbo.SEASON_MST WHERE @d BETWEEN ORD_FROM AND ORD_TO ORDER BY SEQ DESC);
  IF @season IS NULL RETURN;
  DECLARE @typ char(2) = (SELECT SEASON_TYP FROM dbo.SEASON_MST WHERE SEASON_CD = @season);
  DECLARE @ds varchar(10) = CONVERT(varchar(10), @d, 23);
  DECLARE @new TABLE (ORD_NO varchar(14), CUST_CD char(6));

  INSERT dbo.ORD_HDR (ORD_NO, ORD_DT, CUST_CD, SEASON_CD, CANC_FLG)
  OUTPUT inserted.ORD_NO, inserted.CUST_CD INTO @new
  SELECT CONCAT('SO', FORMAT(@d, 'yyMMdd'), RIGHT(CONCAT('0', ROW_NUMBER() OVER (ORDER BY c.CUST_CD)), 2)), @d, c.CUST_CD, @season,
         CASE WHEN lab.h(CONCAT('x', @ds, c.CUST_CD)) % 40 = 0 THEN 'Y' ELSE 'N' END
  FROM dbo.CUST_MST c
  WHERE c.SINCE <= @d AND (c.UNTIL IS NULL OR c.UNTIL >= @d) AND lab.h(CONCAT('o', @ds, c.CUST_CD)) % 1000 < c.ORD_RATE;

  -- Each order: the styles this customer goes for this season, a few colours each, a run of sizes.
  INSERT dbo.ORD_LIN (ORD_NO, LIN_NO, STYLE_CD, COLOUR, SIZE_CD, QTY, UNIT_PRC)
  SELECT n.ORD_NO, ROW_NUMBER() OVER (PARTITION BY n.ORD_NO ORDER BY s.STYLE_CD, k.COLOUR, z.SEQ), s.STYLE_CD, k.COLOUR, z.SIZE_CD,
         z.CURVE * c.PACK * (1 + lab.h(CONCAT('q', n.ORD_NO, s.STYLE_CD, k.COLOUR)) % 2),
         CAST(price.SALE_PRC * (100 - c.DISC_PCT) / 100 AS decimal(8, 2))
  FROM @new n
  JOIN dbo.CUST_MST c ON c.CUST_CD = n.CUST_CD
  JOIN dbo.CUST_PREF p ON p.CUST_CD = c.CUST_CD
  JOIN dbo.STYLE_MST s ON s.GRP_CD = p.GRP_CD AND s.SEASON_TYP IN (@typ, 'ALL')
  JOIN dbo.STYLE_COL k ON k.STYLE_CD = s.STYLE_CD
  JOIN dbo.STYLE_SEASON price ON price.SEASON_CD = @season AND price.STYLE_CD = s.STYLE_CD AND price.COLOUR = k.COLOUR
  JOIN dbo.SIZE_MST z ON (s.ONE_SIZE = 1 AND z.SIZE_CD = 'OS') OR (s.ONE_SIZE = 0 AND z.SIZE_CD <> 'OS')
  WHERE lab.h(CONCAT('s', n.ORD_NO, s.STYLE_CD)) % 100 < p.PCT
    AND lab.h(CONCAT('c', n.ORD_NO, s.STYLE_CD, k.COLOUR)) % 100 < 50;

  -- An order that ended up with no lines isn't an order.
  DELETE h FROM dbo.ORD_HDR h JOIN @new n ON n.ORD_NO = h.ORD_NO WHERE NOT EXISTS (SELECT 1 FROM dbo.ORD_LIN l WHERE l.ORD_NO = h.ORD_NO);
END
GO
CREATE OR ALTER VIEW reporting.vw_CustomerSales AS
SELECT h.ORD_NO AS OrderNo, h.ORD_DT AS OrderDate, h.SEASON_CD AS Season, se.SEASON_DESC AS SeasonName,
       c.CUST_NM AS Customer, c.CUST_TYP AS CustomerType, c.COUNTRY AS Country, c.REP_NM AS SalesRep,
       g.GRP_DESC AS ProductGroup, s.STYLE_CD AS Style, s.STYLE_DESC AS StyleName, l.COLOUR AS Colour, l.SIZE_CD AS Size,
       l.QTY AS Quantity, l.UNIT_PRC AS UnitPriceNZD, CAST(l.QTY * l.UNIT_PRC AS decimal(12, 2)) AS ValueNZD,
       CASE WHEN h.CANC_FLG = 'Y' THEN 'Cancelled' WHEN se.SHIP_FROM <= CAST(GETDATE() AS date) THEN 'Shipped' ELSE 'Open' END AS OrderStatus
FROM dbo.ORD_LIN l
JOIN dbo.ORD_HDR h ON h.ORD_NO = l.ORD_NO
JOIN dbo.SEASON_MST se ON se.SEASON_CD = h.SEASON_CD
JOIN dbo.CUST_MST c ON c.CUST_CD = h.CUST_CD
JOIN dbo.STYLE_MST s ON s.STYLE_CD = l.STYLE_CD
JOIN dbo.GRP_MST g ON g.GRP_CD = s.GRP_CD;
GO
CREATE OR ALTER VIEW reporting.vw_CustomerStyles AS
SELECT c.CUST_NM AS Customer, c.CUST_TYP AS CustomerType, c.COUNTRY AS Country, g.GRP_DESC AS ProductGroup, s.STYLE_CD AS Style, s.STYLE_DESC AS StyleName,
       COUNT(DISTINCT h.SEASON_CD) AS SeasonsBought,
       (SELECT SEASON_CD FROM dbo.SEASON_MST WHERE SEQ = MIN(se.SEQ)) AS FirstSeason,
       (SELECT SEASON_CD FROM dbo.SEASON_MST WHERE SEQ = MAX(se.SEQ)) AS LastSeason,
       SUM(l.QTY) AS Units, CAST(SUM(l.QTY * l.UNIT_PRC) AS decimal(12, 2)) AS ValueNZD
FROM dbo.ORD_LIN l
JOIN dbo.ORD_HDR h ON h.ORD_NO = l.ORD_NO AND h.CANC_FLG = 'N'
JOIN dbo.SEASON_MST se ON se.SEASON_CD = h.SEASON_CD
JOIN dbo.CUST_MST c ON c.CUST_CD = h.CUST_CD
JOIN dbo.STYLE_MST s ON s.STYLE_CD = l.STYLE_CD
JOIN dbo.GRP_MST g ON g.GRP_CD = s.GRP_CD
GROUP BY c.CUST_NM, c.CUST_TYP, c.COUNTRY, g.GRP_DESC, s.STYLE_CD, s.STYLE_DESC;
GO
CREATE OR ALTER VIEW reporting.vw_StyleSalesBySeason AS
SELECT h.SEASON_CD AS Season, g.GRP_DESC AS ProductGroup, s.STYLE_CD AS Style, s.STYLE_DESC AS StyleName,
       COUNT(DISTINCT h.CUST_CD) AS Customers, COUNT(DISTINCT h.ORD_NO) AS Orders, SUM(l.QTY) AS Units,
       CAST(SUM(l.QTY * l.UNIT_PRC) AS decimal(12, 2)) AS ValueNZD
FROM dbo.ORD_LIN l
JOIN dbo.ORD_HDR h ON h.ORD_NO = l.ORD_NO AND h.CANC_FLG = 'N'
JOIN dbo.STYLE_MST s ON s.STYLE_CD = l.STYLE_CD
JOIN dbo.GRP_MST g ON g.GRP_CD = s.GRP_CD
GROUP BY h.SEASON_CD, g.GRP_DESC, s.STYLE_CD, s.STYLE_DESC;
GO
CREATE OR ALTER VIEW reporting.vw_Customers AS
SELECT c.CUST_CD AS CustomerCode, c.CUST_NM AS Customer, c.CUST_TYP AS CustomerType, c.COUNTRY AS Country, c.REGION AS Region, c.REP_NM AS SalesRep,
       c.SINCE AS CustomerSince, MIN(h.ORD_DT) AS FirstOrder, MAX(h.ORD_DT) AS LastOrder, COUNT(DISTINCT h.ORD_NO) AS Orders,
       CAST(ISNULL(SUM(l.QTY * l.UNIT_PRC), 0) AS decimal(12, 2)) AS ValueNZD
FROM dbo.CUST_MST c
LEFT JOIN dbo.ORD_HDR h ON h.CUST_CD = c.CUST_CD AND h.CANC_FLG = 'N'
LEFT JOIN dbo.ORD_LIN l ON l.ORD_NO = h.ORD_NO
GROUP BY c.CUST_CD, c.CUST_NM, c.CUST_TYP, c.COUNTRY, c.REGION, c.REP_NM, c.SINCE;
GO
-- The range customers can order from, for the customer portal's gallery.
CREATE OR ALTER VIEW reporting.vw_StyleCatalogue AS
SELECT s.STYLE_CD AS Style, s.STYLE_DESC AS StyleName, g.GRP_DESC AS ProductGroup,
       CASE s.SEASON_TYP WHEN 'AW' THEN 'Autumn/Winter' WHEN 'SS' THEN 'Spring/Summer' ELSE 'All year' END AS SeasonType,
       (SELECT STRING_AGG(c.COLOUR, ', ') WITHIN GROUP (ORDER BY c.COLOUR) FROM dbo.STYLE_COL c WHERE c.STYLE_CD = s.STYLE_CD) AS Colours,
       CASE s.ONE_SIZE WHEN 1 THEN 'OS' ELSE 'S, M, L, XL' END AS Sizes,
       s.WSP AS WholesalePriceNZD, s.RRP AS RetailPriceNZD
FROM dbo.STYLE_MST s JOIN dbo.GRP_MST g ON g.GRP_CD = s.GRP_CD;
GO
CREATE OR ALTER VIEW reporting.vw_SeasonalProductRange AS
SELECT CONCAT(p.SEASON_CD, '-', p.STYLE_CD, '-', UPPER(REPLACE(p.COLOUR, ' ', '-'))) AS ProductCode,
       p.SEASON_CD AS Season, se.SEASON_DESC AS SeasonName, p.STYLE_CD AS Style, s.STYLE_DESC AS Product,
       g.GRP_DESC AS Category, p.COLOUR AS Colour,
       CAST(p.COST_PRC AS decimal(8, 2)) AS CostPriceNZD,
       CAST(p.SALE_PRC AS decimal(8, 2)) AS SalePriceNZD,
       CAST(p.RRP AS decimal(8, 2)) AS RetailPriceNZD,
       CASE s.ONE_SIZE WHEN 1 THEN 'OS' ELSE 'S, M, L, XL' END AS Sizes
FROM dbo.STYLE_SEASON p
JOIN dbo.SEASON_MST se ON se.SEASON_CD = p.SEASON_CD
JOIN dbo.STYLE_MST s ON s.STYLE_CD = p.STYLE_CD
JOIN dbo.GRP_MST g ON g.GRP_CD = s.GRP_CD;
GO
-- Two years of orders the first time (later runs skip days already there).
DECLARE @d date = '2025-01-06';
WHILE @d < CAST(GETDATE() AS date)
BEGIN
  EXEC lab.AddDay @d;
  SET @d = DATEADD(day, 1, @d);
END
GO
