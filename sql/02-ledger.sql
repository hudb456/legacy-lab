-- Ledger: a pretend on-prem finance system for Fabrix-Koru Knitwear (supplier and customer invoices). All names are made up.
IF DB_ID('Ledger') IS NULL CREATE DATABASE Ledger;
GO
USE Ledger;
GO
IF SCHEMA_ID('reporting') IS NULL EXEC('CREATE SCHEMA reporting');
GO
IF SCHEMA_ID('lab') IS NULL EXEC('CREATE SCHEMA lab');
GO
IF OBJECT_ID('dbo.SUPPLIER') IS NULL
CREATE TABLE dbo.SUPPLIER (SUPP_ID char(6) PRIMARY KEY, SUPP_NM varchar(60) NOT NULL, TERMS_DAYS int NOT NULL);
IF OBJECT_ID('dbo.CUSTOMER') IS NULL
CREATE TABLE dbo.CUSTOMER (CUST_ID char(6) PRIMARY KEY, CUST_NM varchar(60) NOT NULL, TERMS_DAYS int NOT NULL, ACCT_MGR varchar(40));
IF OBJECT_ID('dbo.APINV') IS NULL
CREATE TABLE dbo.APINV (INV_NO varchar(12) PRIMARY KEY, SUPP_ID char(6) NOT NULL REFERENCES dbo.SUPPLIER, INV_DT date NOT NULL, DUE_DT date NOT NULL, AMT_NZD decimal(12, 2) NOT NULL, STATUS char(1) NOT NULL DEFAULT 'O', PAID_DT date NULL);
IF OBJECT_ID('dbo.ARINV') IS NULL
CREATE TABLE dbo.ARINV (INV_NO varchar(12) PRIMARY KEY, CUST_ID char(6) NOT NULL REFERENCES dbo.CUSTOMER, INV_DT date NOT NULL, DUE_DT date NOT NULL, AMT_NZD decimal(12, 2) NOT NULL, PAID_DT date NULL);
GO
-- Amounts are in NZD. Labs set up in pounds convert once and rename the column.
IF COL_LENGTH('dbo.APINV', 'AMT_GBP') IS NOT NULL
BEGIN
  BEGIN TRAN;
  EXEC('UPDATE dbo.APINV SET AMT_GBP = ROUND(AMT_GBP * 2.2, 2)');
  EXEC sp_rename 'dbo.APINV.AMT_GBP', 'AMT_NZD', 'COLUMN';
  COMMIT;
END
IF COL_LENGTH('dbo.ARINV', 'AMT_GBP') IS NOT NULL
BEGIN
  BEGIN TRAN;
  EXEC('UPDATE dbo.ARINV SET AMT_GBP = ROUND(AMT_GBP * 2.2, 2)');
  EXEC sp_rename 'dbo.ARINV.AMT_GBP', 'AMT_NZD', 'COLUMN';
  COMMIT;
END
GO
IF NOT EXISTS (SELECT 1 FROM dbo.SUPPLIER)
INSERT dbo.SUPPLIER VALUES ('S00010', 'Dales Worsted Spinners', 30), ('S00011', 'Borders Lambswool Co', 45), ('S00012', 'Pennine Trims & Labels', 30), ('S00013', 'Aire Valley Carriers', 14), ('S00014', 'Calder Knitting Machine Services', 30);
IF NOT EXISTS (SELECT 1 FROM dbo.CUSTOMER)
INSERT dbo.CUSTOMER VALUES ('C00100', 'Harbour Outfitters', 30, 'Jo Patel'), ('C00101', 'Fellside Country Clothing', 45, 'Jo Patel'), ('C00102', 'Northgate Department Store', 60, 'Dan Reid'), ('C00103', 'Coastline Gift Shops', 30, 'Dan Reid'), ('C00104', 'Heather & Pine Boutique', 30, 'Amira Khan');
GO
CREATE OR ALTER PROCEDURE lab.AddDay @d date AS
BEGIN
  SET NOCOUNT ON;
  IF DATENAME(weekday, @d) IN ('Saturday', 'Sunday') RETURN;
  -- Supplier invoices arrive: 0 to 3 a day.
  INSERT dbo.APINV (INV_NO, SUPP_ID, INV_DT, DUE_DT, AMT_NZD)
  SELECT CONCAT('PI', FORMAT(@d, 'yyMMdd'), g.value), s.SUPP_ID, @d, DATEADD(day, s.TERMS_DAYS, @d),
         260 + ABS(CHECKSUM(CONCAT('a', @d, g.value))) % 19400 + (ABS(CHECKSUM(CONCAT('p', @d, g.value))) % 100) / 100.0
  FROM GENERATE_SERIES(1, ABS(CHECKSUM(CONCAT('n', @d))) % 4) g
  CROSS APPLY (SELECT x.SUPP_ID, x.TERMS_DAYS FROM (SELECT SUPP_ID, TERMS_DAYS, ROW_NUMBER() OVER (ORDER BY SUPP_ID) - 1 AS rn FROM dbo.SUPPLIER) x
              WHERE x.rn = ABS(CHECKSUM(CONCAT('w', @d, g.value))) % 5) s
  WHERE NOT EXISTS (SELECT 1 FROM dbo.APINV a WHERE a.INV_NO = CONCAT('PI', FORMAT(@d, 'yyMMdd'), g.value));
  -- Customer invoices go out: 1 to 4 a day.
  INSERT dbo.ARINV (INV_NO, CUST_ID, INV_DT, DUE_DT, AMT_NZD)
  SELECT CONCAT('SI', FORMAT(@d, 'yyMMdd'), g.value), c.CUST_ID, @d, DATEADD(day, c.TERMS_DAYS, @d),
         990 + ABS(CHECKSUM(CONCAT('b', @d, g.value))) % 52800 + (ABS(CHECKSUM(CONCAT('q', @d, g.value))) % 100) / 100.0
  FROM GENERATE_SERIES(1, 1 + ABS(CHECKSUM(CONCAT('m', @d))) % 4) g
  CROSS APPLY (SELECT x.CUST_ID, x.TERMS_DAYS FROM (SELECT CUST_ID, TERMS_DAYS, ROW_NUMBER() OVER (ORDER BY CUST_ID) - 1 AS rn FROM dbo.CUSTOMER) x
              WHERE x.rn = ABS(CHECKSUM(CONCAT('v', @d, g.value))) % 5) c
  WHERE NOT EXISTS (SELECT 1 FROM dbo.ARINV a WHERE a.INV_NO = CONCAT('SI', FORMAT(@d, 'yyMMdd'), g.value));
  -- Most supplier invoices are paid near their due date; some slip.
  UPDATE dbo.APINV SET STATUS = 'P', PAID_DT = @d
  WHERE STATUS = 'O' AND DUE_DT <= DATEADD(day, 2, @d) AND ABS(CHECKSUM(INV_NO)) % 6 <> 0;
  -- Customers pay around their due date; a few are late.
  UPDATE dbo.ARINV SET PAID_DT = @d
  WHERE PAID_DT IS NULL AND DATEADD(day, ABS(CHECKSUM(INV_NO)) % 25 - 5, DUE_DT) <= @d AND ABS(CHECKSUM(CONCAT('late', INV_NO))) % 7 <> 0;
END
GO
CREATE OR ALTER VIEW reporting.vw_OpenSupplierInvoices AS
SELECT a.INV_NO AS InvoiceNo, s.SUPP_NM AS Supplier, a.INV_DT AS InvoiceDate, a.DUE_DT AS DueDate, a.AMT_NZD AS AmountNZD,
       CASE WHEN a.DUE_DT < CAST(GETDATE() AS date) THEN DATEDIFF(day, a.DUE_DT, CAST(GETDATE() AS date)) ELSE 0 END AS DaysOverdue
FROM dbo.APINV a JOIN dbo.SUPPLIER s ON s.SUPP_ID = a.SUPP_ID WHERE a.STATUS = 'O';
GO
CREATE OR ALTER VIEW reporting.vw_OverdueCustomerInvoices AS
SELECT a.INV_NO AS InvoiceNo, c.CUST_NM AS Customer, c.ACCT_MGR AS AccountManager, a.INV_DT AS InvoiceDate, a.DUE_DT AS DueDate,
       a.AMT_NZD AS AmountNZD, DATEDIFF(day, a.DUE_DT, CAST(GETDATE() AS date)) AS DaysOverdue
FROM dbo.ARINV a JOIN dbo.CUSTOMER c ON c.CUST_ID = a.CUST_ID
WHERE a.PAID_DT IS NULL AND a.DUE_DT < CAST(GETDATE() AS date);
GO
CREATE OR ALTER VIEW reporting.vw_MonthlySpend AS
SELECT DATEFROMPARTS(YEAR(a.INV_DT), MONTH(a.INV_DT), 1) AS MonthStarting, s.SUPP_NM AS Supplier, COUNT(*) AS Invoices, SUM(a.AMT_NZD) AS TotalNZD
FROM dbo.APINV a JOIN dbo.SUPPLIER s ON s.SUPP_ID = a.SUPP_ID
GROUP BY DATEFROMPARTS(YEAR(a.INV_DT), MONTH(a.INV_DT), 1), s.SUPP_NM;
GO
