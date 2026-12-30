-- Fabrix: the pretend legacy stock system of Fabrix-Koru Knitwear, a knitwear maker. Yarn comes into the yarn
-- store, is issued to the knitting floor, garments are knitted on flatbed machines, go to the
-- finished goods warehouse, and are despatched to retailers. Old-style table names on purpose;
-- agents read the tidy views in the "reporting" schema. All names are made up.
-- Labs set up before the rename called this database Factory: rename it, keeping its data.
IF DB_ID('Fabrix') IS NULL AND DB_ID('Factory') IS NOT NULL
BEGIN
  ALTER DATABASE Factory SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
  ALTER DATABASE Factory MODIFY NAME = Fabrix;
  ALTER DATABASE Fabrix SET MULTI_USER;
END
GO
IF DB_ID('Fabrix') IS NULL CREATE DATABASE Fabrix;
GO
USE Fabrix;
GO
IF SCHEMA_ID('reporting') IS NULL EXEC('CREATE SCHEMA reporting');
GO
IF SCHEMA_ID('lab') IS NULL EXEC('CREATE SCHEMA lab');
GO
-- A repeatable "random" number from text, so each day's activity is the same if rebuilt.
CREATE OR ALTER FUNCTION lab.h (@s nvarchar(200)) RETURNS int WITH SCHEMABINDING AS
BEGIN
  RETURN CAST(SUBSTRING(HASHBYTES('MD5', @s), 1, 4) AS int) & 2147483647;
END
GO
IF OBJECT_ID('dbo.ITEM_MST') IS NULL
CREATE TABLE dbo.ITEM_MST (
  ITEM_CD varchar(20) PRIMARY KEY, ITEM_DESC varchar(60) NOT NULL, ITEM_TYP char(3) NOT NULL, -- YRN yarn, FG garment, TRM trims
  STYLE_CD varchar(8) NULL, COLOUR varchar(20) NULL, SIZE_CD varchar(4) NULL, UOM char(2) NOT NULL, -- KG or EA
  REORDER_LVL decimal(10, 2) NOT NULL, UNIT_COST decimal(10, 2) NOT NULL, KG_PER_EA decimal(6, 3) NULL);
IF OBJECT_ID('dbo.LOC_MST') IS NULL
CREATE TABLE dbo.LOC_MST (LOC_CD varchar(10) PRIMARY KEY, LOC_DESC varchar(40) NOT NULL);
IF OBJECT_ID('dbo.MACH_MST') IS NULL
CREATE TABLE dbo.MACH_MST (MACH_ID smallint PRIMARY KEY, MACH_NM varchar(20) NOT NULL, GAUGE tinyint NOT NULL, STYLE_CD varchar(8) NOT NULL);
IF OBJECT_ID('dbo.STK_BAL') IS NULL
CREATE TABLE dbo.STK_BAL (ITEM_CD varchar(20) NOT NULL REFERENCES dbo.ITEM_MST, LOC_CD varchar(10) NOT NULL REFERENCES dbo.LOC_MST,
  QTY_OH decimal(12, 2) NOT NULL, LAST_MOVE_DT date NULL, PRIMARY KEY (ITEM_CD, LOC_CD));
IF OBJECT_ID('dbo.STK_TRN') IS NULL
CREATE TABLE dbo.STK_TRN (TRN_ID int IDENTITY PRIMARY KEY, TRN_DT date NOT NULL, ITEM_CD varchar(20) NOT NULL REFERENCES dbo.ITEM_MST,
  LOC_CD varchar(10) NOT NULL REFERENCES dbo.LOC_MST, TRN_TYP char(3) NOT NULL, -- REC ISS PRD DSP ADJ
  QTY decimal(12, 2) NOT NULL, REF_NO varchar(20) NULL);
IF OBJECT_ID('dbo.KNIT_RUN') IS NULL
CREATE TABLE dbo.KNIT_RUN (RUN_ID int IDENTITY PRIMARY KEY, RUN_DT date NOT NULL, MACH_ID smallint NOT NULL REFERENCES dbo.MACH_MST,
  SHIFT_CD char(1) NOT NULL, ITEM_CD varchar(20) NOT NULL REFERENCES dbo.ITEM_MST, QTY_GOOD int NOT NULL, QTY_SECONDS int NOT NULL, YARN_KG decimal(8, 2) NOT NULL);
GO
-- Add precise movement times without changing existing stock or historical movement dates.
IF COL_LENGTH('dbo.STK_TRN', 'TRN_AT') IS NULL
  ALTER TABLE dbo.STK_TRN ADD TRN_AT datetime2(0) NULL;
GO
UPDATE dbo.STK_TRN SET TRN_AT = CONVERT(datetime2(0), TRN_DT) WHERE TRN_AT IS NULL;
GO
IF NOT EXISTS (SELECT 1 FROM dbo.LOC_MST)
INSERT dbo.LOC_MST VALUES ('YRN-STORE', 'Yarn store'), ('KNIT-FLR', 'Knitting floor'), ('FIN-WH', 'Finished goods warehouse'), ('TRIM-STORE', 'Trims store');
IF NOT EXISTS (SELECT 1 FROM dbo.ITEM_MST)
BEGIN
  -- Finished garments: style x colour x size.
  INSERT dbo.ITEM_MST (ITEM_CD, ITEM_DESC, ITEM_TYP, STYLE_CD, COLOUR, SIZE_CD, UOM, REORDER_LVL, UNIT_COST, KG_PER_EA)
  SELECT CONCAT(s.STYLE_CD, '-', c.CODE, '-', z.SIZE_CD), s.DESCR, 'FG', s.STYLE_CD, c.COLOUR, z.SIZE_CD, 'EA', s.REORDER, s.COST, s.KG
  FROM (VALUES ('CRW', 'Merino crew neck jumper', 40, 18.50, 0.320), ('CBL', 'Cable knit cardigan', 25, 31.00, 0.540),
               ('ZIP', 'Lambswool quarter-zip', 20, 26.75, 0.410)) s (STYLE_CD, DESCR, REORDER, COST, KG)
  CROSS JOIN (VALUES ('NVY', 'Navy'), ('OAT', 'Oatmeal'), ('BGN', 'Bottle green'), ('CHR', 'Charcoal')) c (CODE, COLOUR)
  CROSS JOIN (VALUES ('S'), ('M'), ('L'), ('XL')) z (SIZE_CD)
  UNION ALL
  SELECT CONCAT(s.STYLE_CD, '-', c.CODE, '-OS'), s.DESCR, 'FG', s.STYLE_CD, c.COLOUR, 'OS', 'EA', s.REORDER, s.COST, s.KG
  FROM (VALUES ('BNE', 'Ribbed beanie', 60, 4.20, 0.080), ('SCF', 'Lambswool scarf', 30, 9.80, 0.180)) s (STYLE_CD, DESCR, REORDER, COST, KG)
  CROSS JOIN (VALUES ('NVY', 'Navy'), ('MUS', 'Mustard'), ('BUR', 'Burgundy'), ('GRY', 'Grey marl')) c (CODE, COLOUR);
  -- Yarn, by fibre and colour, in kilos.
  INSERT dbo.ITEM_MST (ITEM_CD, ITEM_DESC, ITEM_TYP, STYLE_CD, COLOUR, SIZE_CD, UOM, REORDER_LVL, UNIT_COST, KG_PER_EA)
  SELECT CONCAT('YRN-', f.CODE, '-', c.CODE), CONCAT(f.DESCR, ' yarn'), 'YRN', NULL, c.COLOUR, NULL, 'KG', f.REORDER, f.COST, NULL
  FROM (VALUES ('MER', 'Extra fine merino 2/30', 120, 38.00), ('LMB', 'Lambswool 2/28', 90, 24.50)) f (CODE, DESCR, REORDER, COST)
  CROSS JOIN (VALUES ('NVY', 'Navy'), ('OAT', 'Oatmeal'), ('BGN', 'Bottle green'), ('CHR', 'Charcoal'), ('MUS', 'Mustard'), ('BUR', 'Burgundy'), ('GRY', 'Grey marl')) c (CODE, COLOUR);
  -- Trims.
  INSERT dbo.ITEM_MST (ITEM_CD, ITEM_DESC, ITEM_TYP, STYLE_CD, COLOUR, SIZE_CD, UOM, REORDER_LVL, UNIT_COST, KG_PER_EA)
  VALUES ('TRM-BTN-20', 'Horn effect button 20mm', 'TRM', NULL, NULL, NULL, 'EA', 2000, 0.09, NULL),
         ('TRM-ZIP-18', 'Metal zip 18cm', 'TRM', NULL, NULL, NULL, 'EA', 400, 0.62, NULL),
         ('TRM-LBL-WVN', 'Woven neck label', 'TRM', NULL, NULL, NULL, 'EA', 3000, 0.04, NULL),
         ('TRM-TAG-SWG', 'Swing tag with string', 'TRM', NULL, NULL, NULL, 'EA', 3000, 0.06, NULL),
         ('TRM-BAG-PLY', 'Recycled polybag', 'TRM', NULL, NULL, NULL, 'EA', 2500, 0.05, NULL);
END
IF NOT EXISTS (SELECT 1 FROM dbo.MACH_MST)
INSERT dbo.MACH_MST VALUES (1, 'Flatbed 1', 12, 'CRW'), (2, 'Flatbed 2', 12, 'CRW'), (3, 'Flatbed 3', 7, 'CBL'), (4, 'Flatbed 4', 10, 'ZIP'), (5, 'Flatbed 5', 12, 'BNE'), (6, 'Flatbed 6', 10, 'SCF');
GO
-- Opening stock, the first time only.
INSERT dbo.STK_BAL (ITEM_CD, LOC_CD, QTY_OH, LAST_MOVE_DT)
SELECT i.ITEM_CD,
       CASE i.ITEM_TYP WHEN 'YRN' THEN 'YRN-STORE' WHEN 'TRM' THEN 'TRIM-STORE' ELSE 'FIN-WH' END,
       CASE i.ITEM_TYP WHEN 'YRN' THEN 250 + lab.h(CONCAT('o', i.ITEM_CD)) % 400
                       WHEN 'TRM' THEN 4000 + lab.h(CONCAT('o', i.ITEM_CD)) % 6000
                       ELSE 30 + lab.h(CONCAT('o', i.ITEM_CD)) % 120 END,
       NULL
FROM dbo.ITEM_MST i
WHERE NOT EXISTS (SELECT 1 FROM dbo.STK_BAL b WHERE b.ITEM_CD = i.ITEM_CD);
GO
-- Adds one day's knitting, yarn issues, despatches and deliveries, and updates stock.
-- Same day, same numbers, so it's safe to rerun.
CREATE OR ALTER PROCEDURE lab.AddDay @d date AS
BEGIN
  SET NOCOUNT ON;
  IF DATENAME(weekday, @d) = 'Sunday' OR EXISTS (SELECT 1 FROM dbo.STK_TRN WHERE TRN_DT = @d) RETURN;
  DECLARE @t TABLE (ITEM_CD varchar(20), LOC_CD varchar(10), TRN_TYP char(3), QTY decimal(12, 2), REF_NO varchar(20), TRN_AT datetime2(0));
  DECLARE @ds varchar(10) = CONVERT(varchar(10), @d, 23);

  -- Knitting: each machine, day and night shift (days only on Saturday), one colour and size per shift.
  INSERT dbo.KNIT_RUN (RUN_DT, MACH_ID, SHIFT_CD, ITEM_CD, QTY_GOOD, QTY_SECONDS, YARN_KG)
  SELECT @d, m.MACH_ID, s.SHIFT_CD, i.ITEM_CD, k.GOOD, k.SECONDS, CAST((k.GOOD + k.SECONDS) * i.KG_PER_EA * 1.06 AS decimal(8, 2))
  FROM dbo.MACH_MST m
  CROSS JOIN (VALUES ('D'), ('N')) s (SHIFT_CD)
  CROSS APPLY (SELECT ITEM_CD, KG_PER_EA, ROW_NUMBER() OVER (ORDER BY ITEM_CD) - 1 AS rn, COUNT(*) OVER () AS n
               FROM dbo.ITEM_MST WHERE STYLE_CD = m.STYLE_CD) x
  CROSS APPLY (SELECT x.ITEM_CD, x.KG_PER_EA) i
  CROSS APPLY (SELECT CASE m.STYLE_CD WHEN 'BNE' THEN 140 WHEN 'SCF' THEN 70 WHEN 'CBL' THEN 22 ELSE 34 END
                      * (75 + lab.h(CONCAT('g', @ds, m.MACH_ID, s.SHIFT_CD)) % 30) / 100 AS GOOD,
                      lab.h(CONCAT('x', @ds, m.MACH_ID, s.SHIFT_CD)) % 4 AS SECONDS) k
  WHERE x.rn = lab.h(CONCAT('i', @ds, m.MACH_ID, s.SHIFT_CD)) % x.n
    AND NOT (DATENAME(weekday, @d) = 'Saturday' AND s.SHIFT_CD = 'N');

  -- Knitted garments go into the warehouse; the yarn they used comes out of the yarn store.
  INSERT @t SELECT r.ITEM_CD, 'FIN-WH', 'PRD', SUM(r.QTY_GOOD), CONCAT('KR', FORMAT(@d, 'yyMMdd')),
                   DATEADD(MINUTE, lab.h(CONCAT('prd-time', @ds, r.ITEM_CD)) % 120, DATEADD(HOUR, 13, CONVERT(datetime2(0), @d)))
  FROM dbo.KNIT_RUN r WHERE r.RUN_DT = @d GROUP BY r.ITEM_CD;
  INSERT @t SELECT CONCAT('YRN-', CASE i.STYLE_CD WHEN 'CRW' THEN 'MER' WHEN 'BNE' THEN 'MER' ELSE 'LMB' END, '-', SUBSTRING(i.ITEM_CD, 5, 3)),
                   'YRN-STORE', 'ISS', -SUM(r.YARN_KG), CONCAT('KR', FORMAT(@d, 'yyMMdd')),
                   DATEADD(MINUTE, lab.h(CONCAT('yarn-issue-time', @ds)) % 60, DATEADD(HOUR, 8, CONVERT(datetime2(0), @d)))
  FROM dbo.KNIT_RUN r JOIN dbo.ITEM_MST i ON i.ITEM_CD = r.ITEM_CD WHERE r.RUN_DT = @d
  GROUP BY CONCAT('YRN-', CASE i.STYLE_CD WHEN 'CRW' THEN 'MER' WHEN 'BNE' THEN 'MER' ELSE 'LMB' END, '-', SUBSTRING(i.ITEM_CD, 5, 3));
  -- Trims used: a label, tag and bag per garment; buttons for cardigans, zips for quarter-zips.
  INSERT @t SELECT t.ITEM_CD, 'TRIM-STORE', 'ISS', -SUM(r.QTY_GOOD * t.PER), CONCAT('KR', FORMAT(@d, 'yyMMdd')),
                   DATEADD(MINUTE, lab.h(CONCAT('trim-issue-time', @ds)) % 60, DATEADD(HOUR, 9, CONVERT(datetime2(0), @d)))
  FROM dbo.KNIT_RUN r JOIN dbo.ITEM_MST i ON i.ITEM_CD = r.ITEM_CD
  CROSS APPLY (VALUES ('TRM-LBL-WVN', 1), ('TRM-TAG-SWG', 1), ('TRM-BAG-PLY', 1),
                      ('TRM-BTN-20', CASE i.STYLE_CD WHEN 'CBL' THEN 5 ELSE 0 END), ('TRM-ZIP-18', CASE i.STYLE_CD WHEN 'ZIP' THEN 1 ELSE 0 END)) t (ITEM_CD, PER)
  WHERE r.RUN_DT = @d AND t.PER > 0 GROUP BY t.ITEM_CD;

  -- Despatches to retailers: some garments each day, never more than are in stock.
  INSERT @t SELECT b.ITEM_CD, 'FIN-WH', 'DSP',
                   -CAST(LEAST(b.QTY_OH, CASE i.STYLE_CD WHEN 'BNE' THEN 45 + lab.h(CONCAT('d', @ds, b.ITEM_CD)) % 50 WHEN 'SCF' THEN 22 + lab.h(CONCAT('d', @ds, b.ITEM_CD)) % 25 ELSE 4 + lab.h(CONCAT('d', @ds, b.ITEM_CD)) % 18 END) AS int),
                   CONCAT('DN', FORMAT(@d, 'yyMMdd'), lab.h(CONCAT('o', @ds, b.ITEM_CD)) % 9),
                   DATEADD(MINUTE, lab.h(CONCAT('dispatch-time', @ds, b.ITEM_CD)) % 60, DATEADD(HOUR, 16, CONVERT(datetime2(0), @d)))
  FROM dbo.STK_BAL b JOIN dbo.ITEM_MST i ON i.ITEM_CD = b.ITEM_CD
  WHERE i.ITEM_TYP = 'FG' AND b.QTY_OH > 0 AND (i.STYLE_CD IN ('BNE', 'SCF') OR lab.h(CONCAT('p', @ds, b.ITEM_CD)) % 3 = 0) AND DATENAME(weekday, @d) <> 'Saturday';

  -- Deliveries: yarn and trims below their reorder level arrive a few days later (here: when the day's hash says so).
  INSERT @t SELECT b.ITEM_CD, b.LOC_CD, 'REC',
                   CASE i.ITEM_TYP WHEN 'YRN' THEN 200 + lab.h(CONCAT('q', @ds, b.ITEM_CD)) % 150 ELSE 5000 + lab.h(CONCAT('q', @ds, b.ITEM_CD)) % 3000 END,
                   CONCAT('GRN', FORMAT(@d, 'yyMMdd')),
                   DATEADD(MINUTE, lab.h(CONCAT('receipt-time', @ds, b.ITEM_CD)) % 60, DATEADD(HOUR, 10, CONVERT(datetime2(0), @d)))
  FROM dbo.STK_BAL b JOIN dbo.ITEM_MST i ON i.ITEM_CD = b.ITEM_CD
  WHERE i.ITEM_TYP IN ('YRN', 'TRM') AND b.QTY_OH < i.REORDER_LVL * 1.3 AND lab.h(CONCAT('r', @ds, b.ITEM_CD)) % 3 = 0 AND DATENAME(weekday, @d) <> 'Saturday';

  -- Now and then a stock count finds a difference.
  INSERT @t SELECT TOP (1) b.ITEM_CD, b.LOC_CD, 'ADJ', CASE WHEN lab.h(CONCAT('s', @ds)) % 2 = 0 THEN -1 ELSE 1 END * (1 + lab.h(CONCAT('a', @ds)) % 4),
                   CONCAT('CNT', FORMAT(@d, 'yyMMdd')),
                   DATEADD(MINUTE, lab.h(CONCAT('adjustment-time', @ds)) % 60, DATEADD(HOUR, 18, CONVERT(datetime2(0), @d)))
  FROM dbo.STK_BAL b JOIN dbo.ITEM_MST i ON i.ITEM_CD = b.ITEM_CD
  WHERE i.ITEM_TYP = 'FG' AND b.QTY_OH > 5 AND lab.h(CONCAT('c', @ds)) % 4 = 0
  ORDER BY lab.h(CONCAT(@ds, b.ITEM_CD));

  INSERT dbo.STK_TRN (TRN_DT, TRN_AT, ITEM_CD, LOC_CD, TRN_TYP, QTY, REF_NO)
  SELECT @d, TRN_AT, ITEM_CD, LOC_CD, TRN_TYP, QTY, REF_NO FROM @t WHERE QTY <> 0;
  MERGE dbo.STK_BAL AS b
  USING (SELECT ITEM_CD, LOC_CD, SUM(QTY) AS QTY FROM @t GROUP BY ITEM_CD, LOC_CD) AS m ON b.ITEM_CD = m.ITEM_CD AND b.LOC_CD = m.LOC_CD
  WHEN MATCHED THEN UPDATE SET QTY_OH = CASE WHEN b.QTY_OH + m.QTY < 0 THEN 0 ELSE b.QTY_OH + m.QTY END, LAST_MOVE_DT = @d
  WHEN NOT MATCHED THEN INSERT (ITEM_CD, LOC_CD, QTY_OH, LAST_MOVE_DT) VALUES (m.ITEM_CD, m.LOC_CD, CASE WHEN m.QTY < 0 THEN 0 ELSE m.QTY END, @d);
END
GO
-- Costs are in NZD (New Zealand dollars). Labs set up in pounds convert once.
IF OBJECT_ID('lab.Money') IS NULL CREATE TABLE lab.Money (Currency char(3) NOT NULL);
GO
IF NOT EXISTS (SELECT 1 FROM lab.Money WHERE Currency = 'NZD')
BEGIN
  BEGIN TRAN;
  UPDATE dbo.ITEM_MST SET UNIT_COST = ROUND(UNIT_COST * 2.2, 2);
  DELETE lab.Money; INSERT lab.Money VALUES ('NZD');
  COMMIT;
END
GO
CREATE OR ALTER VIEW reporting.vw_Inventory AS
SELECT i.ITEM_CD AS ItemCode, i.ITEM_DESC AS Description,
       CASE i.ITEM_TYP WHEN 'YRN' THEN 'Yarn' WHEN 'TRM' THEN 'Trims' ELSE 'Finished garment' END AS Category,
       i.COLOUR AS Colour, i.SIZE_CD AS Size, l.LOC_DESC AS Location, b.QTY_OH AS QuantityOnHand,
       CASE i.UOM WHEN 'KG' THEN 'kg' ELSE 'each' END AS Unit, i.REORDER_LVL AS ReorderLevel,
       CASE WHEN b.QTY_OH < i.REORDER_LVL THEN 'Yes' ELSE 'No' END AS BelowReorderLevel,
       CAST(b.QTY_OH * i.UNIT_COST AS decimal(12, 2)) AS StockValueNZD, b.LAST_MOVE_DT AS LastMovement
FROM dbo.STK_BAL b JOIN dbo.ITEM_MST i ON i.ITEM_CD = b.ITEM_CD JOIN dbo.LOC_MST l ON l.LOC_CD = b.LOC_CD;
GO
CREATE OR ALTER VIEW reporting.vw_ReorderNeeded AS
SELECT ItemCode, Description, Category, Colour, Location, QuantityOnHand, Unit, ReorderLevel
FROM reporting.vw_Inventory WHERE BelowReorderLevel = 'Yes';
GO
CREATE OR ALTER VIEW reporting.vw_StockMovements AS
SELECT t.TRN_DT AS MovementDate, t.ITEM_CD AS ItemCode, i.ITEM_DESC AS Description, i.COLOUR AS Colour, i.SIZE_CD AS Size, l.LOC_DESC AS Location,
       CASE t.TRN_TYP WHEN 'REC' THEN 'Received' WHEN 'ISS' THEN 'Issued to knitting' WHEN 'PRD' THEN 'Knitted'
                      WHEN 'DSP' THEN 'Despatched' ELSE 'Stock count adjustment' END AS Movement,
       t.QTY AS Quantity, CASE i.UOM WHEN 'KG' THEN 'kg' ELSE 'each' END AS Unit, t.REF_NO AS Reference,
       t.TRN_AT AS MovementAt
FROM dbo.STK_TRN t JOIN dbo.ITEM_MST i ON i.ITEM_CD = t.ITEM_CD JOIN dbo.LOC_MST l ON l.LOC_CD = t.LOC_CD;
GO
CREATE OR ALTER VIEW reporting.vw_DailyKnitting AS
SELECT r.RUN_DT AS KnitDate, m.MACH_NM AS Machine, CASE r.SHIFT_CD WHEN 'D' THEN 'Day' ELSE 'Night' END AS Shift,
       i.ITEM_DESC AS Style, i.COLOUR AS Colour, i.SIZE_CD AS Size, r.QTY_GOOD AS Garments, r.QTY_SECONDS AS Seconds, r.YARN_KG AS YarnKg
FROM dbo.KNIT_RUN r JOIN dbo.MACH_MST m ON m.MACH_ID = r.MACH_ID JOIN dbo.ITEM_MST i ON i.ITEM_CD = r.ITEM_CD;
GO
CREATE OR ALTER VIEW reporting.vw_ProductStockLevels AS
SELECT i.ITEM_CD AS ItemCode, i.ITEM_DESC AS Description,
       CASE i.ITEM_TYP WHEN 'YRN' THEN 'Yarn' WHEN 'TRM' THEN 'Trims' ELSE 'Finished garment' END AS Category,
       i.STYLE_CD AS Style, i.COLOUR AS Colour, i.SIZE_CD AS Size,
       CASE i.UOM WHEN 'KG' THEN 'kg' ELSE 'each' END AS Unit,
       SUM(b.QTY_OH) AS AvailableQuantity, i.REORDER_LVL AS ReorderLevel,
       CASE WHEN SUM(b.QTY_OH) < i.REORDER_LVL THEN 'Yes' ELSE 'No' END AS BelowReorderLevel,
       CAST(SUM(b.QTY_OH * i.UNIT_COST) AS decimal(12, 2)) AS StockValueNZD,
       COUNT(*) AS LocationCount, MAX(b.LAST_MOVE_DT) AS LastMovementDate
FROM dbo.ITEM_MST i
JOIN dbo.STK_BAL b ON b.ITEM_CD = i.ITEM_CD
GROUP BY i.ITEM_CD, i.ITEM_DESC, i.ITEM_TYP, i.STYLE_CD, i.COLOUR, i.SIZE_CD, i.UOM, i.REORDER_LVL;
GO
CREATE OR ALTER VIEW reporting.vw_DailyStockActivity AS
SELECT t.TRN_DT AS ActivityDate, i.ITEM_CD AS ItemCode, i.ITEM_DESC AS Description,
       CASE i.ITEM_TYP WHEN 'YRN' THEN 'Yarn' WHEN 'TRM' THEN 'Trims' ELSE 'Finished garment' END AS Category,
       i.STYLE_CD AS Style, i.COLOUR AS Colour, i.SIZE_CD AS Size,
       CASE i.UOM WHEN 'KG' THEN 'kg' ELSE 'each' END AS Unit,
       SUM(CASE WHEN t.TRN_TYP = 'PRD' THEN t.QTY ELSE 0 END) AS ProductionAdded,
       SUM(CASE WHEN t.TRN_TYP = 'DSP' THEN -t.QTY ELSE 0 END) AS DispatchDeducted,
       SUM(CASE WHEN t.TRN_TYP = 'REC' THEN t.QTY ELSE 0 END) AS Received,
       SUM(CASE WHEN t.TRN_TYP = 'ISS' THEN -t.QTY ELSE 0 END) AS IssuedToProduction,
       COUNT(*) AS MovementCount, MAX(t.TRN_AT) AS LastMovementAt
FROM dbo.STK_TRN t
JOIN dbo.ITEM_MST i ON i.ITEM_CD = t.ITEM_CD
GROUP BY t.TRN_DT, i.ITEM_CD, i.ITEM_DESC, i.ITEM_TYP, i.STYLE_CD, i.COLOUR, i.SIZE_CD, i.UOM;
GO
