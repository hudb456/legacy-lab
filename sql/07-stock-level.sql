-- StockLevel: a separate, current manufacturing stock sample for Point/Bridge.
IF DB_ID('StockLevel') IS NULL CREATE DATABASE StockLevel;
GO
USE StockLevel;
GO
IF SCHEMA_ID('reporting') IS NULL EXEC('CREATE SCHEMA reporting');
GO
IF SCHEMA_ID('lab') IS NULL EXEC('CREATE SCHEMA lab');
GO
IF OBJECT_ID('dbo.Location') IS NULL
CREATE TABLE dbo.Location (
  LocationID int IDENTITY PRIMARY KEY,
  LocationCode varchar(20) NOT NULL UNIQUE,
  LocationName varchar(80) NOT NULL,
  LocationType varchar(30) NOT NULL
);
IF OBJECT_ID('dbo.Product') IS NULL
CREATE TABLE dbo.Product (
  ProductID int IDENTITY PRIMARY KEY,
  ProductCode varchar(30) NOT NULL UNIQUE,
  ProductName varchar(100) NOT NULL,
  ProductCategory varchar(30) NOT NULL,
  UnitOfMeasure varchar(10) NOT NULL,
  ReorderLevel decimal(12, 2) NOT NULL,
  UnitCostNZD decimal(12, 2) NOT NULL,
  PrimaryLocationID int NOT NULL REFERENCES dbo.Location(LocationID),
  SecondaryLocationID int NOT NULL REFERENCES dbo.Location(LocationID)
);
IF OBJECT_ID('dbo.InventoryBalance') IS NULL
CREATE TABLE dbo.InventoryBalance (
  ProductID int NOT NULL REFERENCES dbo.Product(ProductID),
  LocationID int NOT NULL REFERENCES dbo.Location(LocationID),
  AvailableQuantity decimal(12, 2) NOT NULL CHECK (AvailableQuantity >= 0),
  LastMovementAt datetime2(0) NULL,
  CONSTRAINT PK_InventoryBalance PRIMARY KEY (ProductID, LocationID)
);
IF OBJECT_ID('dbo.StockMovement') IS NULL
CREATE TABLE dbo.StockMovement (
  MovementID bigint IDENTITY PRIMARY KEY,
  ActivityDate date NOT NULL,
  MovementAt datetime2(0) NOT NULL,
  ProductID int NOT NULL REFERENCES dbo.Product(ProductID),
  LocationID int NOT NULL REFERENCES dbo.Location(LocationID),
  MovementType varchar(40) NOT NULL,
  Quantity decimal(12, 2) NOT NULL,
  ReferenceNo varchar(30) NOT NULL,
  ActivityKey varchar(80) NOT NULL UNIQUE
);
GO
CREATE OR ALTER FUNCTION lab.Hash (@value nvarchar(200)) RETURNS int WITH SCHEMABINDING AS
BEGIN
  RETURN CAST(SUBSTRING(HASHBYTES('MD5', @value), 1, 4) AS int) & 2147483647;
END
GO
INSERT dbo.Location (LocationCode, LocationName, LocationType)
SELECT v.LocationCode, v.LocationName, v.LocationType
FROM (VALUES ('RM-WH', 'Raw materials warehouse', 'Warehouse'),
             ('MACH-CELL', 'Machining cell', 'Production'),
             ('ELEC-CELL', 'Electrical assembly cell', 'Production'),
             ('WIP-BAY', 'Work-in-progress bay', 'Work in progress'),
             ('ASSY', 'Final assembly line', 'Production'),
             ('FG-WH', 'Finished goods warehouse', 'Warehouse'),
             ('DISPATCH', 'Dispatch staging area', 'Dispatch')) v (LocationCode, LocationName, LocationType)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Location l WHERE l.LocationCode = v.LocationCode);
GO
INSERT dbo.Product (ProductCode, ProductName, ProductCategory, UnitOfMeasure, ReorderLevel, UnitCostNZD, PrimaryLocationID, SecondaryLocationID)
SELECT v.ProductCode, v.ProductName, v.ProductCategory, v.UnitOfMeasure, v.ReorderLevel, v.UnitCostNZD, p.LocationID, s.LocationID
FROM (VALUES
    ('CMP-STEEL-SHT', 'Mild steel sheet 2mm', 'Component', 'sheet', 180, 18.50, 'RM-WH', 'MACH-CELL'),
    ('CMP-ALU-6061', 'Aluminium bar 6061', 'Component', 'length', 120, 24.00, 'RM-WH', 'MACH-CELL'),
    ('CMP-BOLT-M8', 'Hex bolt M8 stainless', 'Component', 'each', 1400, 0.18, 'RM-WH', 'ASSY'),
    ('CMP-COPPER-WIRE', 'Copper wire 1.5mm', 'Component', 'metre', 900, 1.20, 'RM-WH', 'ELEC-CELL'),
    ('CMP-RESIN-ABS', 'ABS moulding resin', 'Component', 'kg', 250, 5.80, 'RM-WH', 'MACH-CELL'),
    ('CMP-BEARING-6204', 'Deep groove bearing 6204', 'Component', 'each', 350, 7.90, 'RM-WH', 'ASSY'),
    ('CMP-SEAL-NBR', 'NBR shaft seal 20mm', 'Component', 'each', 500, 1.65, 'RM-WH', 'ASSY'),
    ('WIP-BASE-PLATE', 'Machined pump base plate', 'Work in progress', 'each', 45, 31.00, 'WIP-BAY', 'ASSY'),
    ('WIP-MOTOR-HOUSING', 'Cast motor housing', 'Work in progress', 'each', 35, 42.00, 'WIP-BAY', 'ASSY'),
    ('WIP-CTRL-BOARD', 'Populated control board', 'Work in progress', 'each', 30, 58.00, 'WIP-BAY', 'ELEC-CELL'),
    ('WIP-PUMP-ASSEMBLY', 'Pre-tested pump assembly', 'Work in progress', 'each', 25, 96.00, 'WIP-BAY', 'ASSY'),
    ('WIP-VALVE-BODY', 'Machined three-way valve body', 'Work in progress', 'each', 40, 27.50, 'WIP-BAY', 'MACH-CELL'),
    ('FG-HYD-PUMP-40', 'Hydraulic pump 40L/min', 'Finished good', 'each', 24, 285.00, 'FG-WH', 'DISPATCH'),
    ('FG-HYD-PUMP-60', 'Hydraulic pump 60L/min', 'Finished good', 'each', 18, 365.00, 'FG-WH', 'DISPATCH'),
    ('FG-CONTROL-UNIT', 'Variable speed control unit', 'Finished good', 'each', 20, 425.00, 'FG-WH', 'DISPATCH'),
    ('FG-CONVEYOR-DRV', 'Conveyor drive module', 'Finished good', 'each', 16, 510.00, 'FG-WH', 'DISPATCH'),
    ('FG-VALVE-3W', 'Three-way hydraulic valve', 'Finished good', 'each', 28, 168.00, 'FG-WH', 'DISPATCH'),
    ('FG-MOTOR-075', 'Electric motor 0.75kW', 'Finished good', 'each', 22, 198.00, 'FG-WH', 'DISPATCH'),
    ('FG-MOTOR-150', 'Electric motor 1.5kW', 'Finished good', 'each', 18, 274.00, 'FG-WH', 'DISPATCH'),
    ('FG-ACTUATOR-24V', 'Linear actuator 24V', 'Finished good', 'each', 20, 236.00, 'FG-WH', 'DISPATCH')
  ) v (ProductCode, ProductName, ProductCategory, UnitOfMeasure, ReorderLevel, UnitCostNZD, PrimaryCode, SecondaryCode)
JOIN dbo.Location p ON p.LocationCode = v.PrimaryCode
JOIN dbo.Location s ON s.LocationCode = v.SecondaryCode
WHERE NOT EXISTS (SELECT 1 FROM dbo.Product existing WHERE existing.ProductCode = v.ProductCode);
GO
-- Add opening balances only where absent; a later setup never resets live quantities.
INSERT dbo.InventoryBalance (ProductID, LocationID, AvailableQuantity, LastMovementAt)
SELECT p.ProductID, x.LocationID,
       CASE WHEN x.IsPrimary = 1
            THEN CASE p.ProductCategory WHEN 'Component' THEN 500 + lab.Hash(CONCAT('opening:', p.ProductCode)) % 900
                                        WHEN 'Work in progress' THEN 70 + lab.Hash(CONCAT('opening:', p.ProductCode)) % 140
                                        ELSE 45 + lab.Hash(CONCAT('opening:', p.ProductCode)) % 100 END
            ELSE 5 + lab.Hash(CONCAT('secondary:', p.ProductCode)) % 35 END,
       NULL
FROM dbo.Product p
CROSS APPLY (VALUES (p.PrimaryLocationID, 1), (p.SecondaryLocationID, 0)) x (LocationID, IsPrimary)
WHERE NOT EXISTS (SELECT 1 FROM dbo.InventoryBalance b WHERE b.ProductID = p.ProductID AND b.LocationID = x.LocationID);
GO
-- One deterministic close-of-day per date. Seeded hashes make backfills reproducible.
CREATE OR ALTER PROCEDURE lab.AddDay @d date AS
BEGIN
  SET NOCOUNT ON;
  SET XACT_ABORT ON;
  BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @lockResult int;
    EXEC @lockResult = sys.sp_getapplock @Resource = 'StockLevel.lab.AddDay', @LockMode = 'Exclusive', @LockOwner = 'Transaction';
    IF @lockResult < 0 THROW 51001, 'Could not lock StockLevel daily activity.', 1;
    IF EXISTS (SELECT 1 FROM dbo.StockMovement WHERE ActivityDate = @d)
    BEGIN
      COMMIT TRANSACTION;
      RETURN;
    END

    DECLARE @events table (
      ProductID int NOT NULL, LocationID int NOT NULL, MovementType varchar(40) NOT NULL,
      Quantity decimal(12, 2) NOT NULL, ReferenceNo varchar(30) NOT NULL,
      ActivityKey varchar(80) NOT NULL PRIMARY KEY, MovementAt datetime2(0) NOT NULL
    );
    DECLARE @dateKey char(8) = CONVERT(char(8), @d, 112);

    -- Components are received then issued; WIP and finished goods are produced then consumed/dispatched.
    INSERT @events
    SELECT p.ProductID, p.PrimaryLocationID,
           CASE p.ProductCategory WHEN 'Component' THEN 'Receipt' ELSE 'Production' END,
           CASE p.ProductCategory WHEN 'Component' THEN 30 + lab.Hash(CONCAT('receipt:', @dateKey, ':', p.ProductCode)) % 90
                                 WHEN 'Work in progress' THEN 8 + lab.Hash(CONCAT('wip:', @dateKey, ':', p.ProductCode)) % 36
                                 ELSE 12 + lab.Hash(CONCAT('production:', @dateKey, ':', p.ProductCode)) % 48 END,
           CONCAT('ACT-', @dateKey, '-', p.ProductID),
           CONCAT(@dateKey, ':', p.ProductID, ':IN'),
           CONCAT(@dateKey, ' ', RIGHT(CONCAT('0', 6 + lab.Hash(CONCAT('time-in:', @dateKey, ':', p.ProductCode)) % 2), 2), ':',
                  RIGHT(CONCAT('0', lab.Hash(CONCAT('minute-in:', @dateKey, ':', p.ProductCode)) % 60), 2), ':00')
    FROM dbo.Product p;

    INSERT @events
    SELECT p.ProductID, p.PrimaryLocationID,
           CASE p.ProductCategory WHEN 'Component' THEN 'Issue to production'
                                  WHEN 'Work in progress' THEN 'Assembly consumption' ELSE 'Dispatch' END,
           -CASE WHEN b.AvailableQuantity + inbound.Quantity < wanted.Quantity
                 THEN b.AvailableQuantity + inbound.Quantity ELSE wanted.Quantity END,
           CONCAT('ACT-', @dateKey, '-', p.ProductID),
           CONCAT(@dateKey, ':', p.ProductID, ':OUT'),
           CONCAT(@dateKey, ' ', RIGHT(CONCAT('0', 15 + lab.Hash(CONCAT('time-out:', @dateKey, ':', p.ProductCode)) % 2), 2), ':',
                  RIGHT(CONCAT('0', lab.Hash(CONCAT('minute-out:', @dateKey, ':', p.ProductCode)) % 60), 2), ':00')
    FROM dbo.Product p
    JOIN dbo.InventoryBalance b ON b.ProductID = p.ProductID AND b.LocationID = p.PrimaryLocationID
    JOIN @events inbound ON inbound.ProductID = p.ProductID AND inbound.ActivityKey = CONCAT(@dateKey, ':', p.ProductID, ':IN')
    CROSS APPLY (SELECT CASE p.ProductCategory WHEN 'Component' THEN 12 + lab.Hash(CONCAT('issue:', @dateKey, ':', p.ProductCode)) % 48
                                                WHEN 'Work in progress' THEN 4 + lab.Hash(CONCAT('consume:', @dateKey, ':', p.ProductCode)) % 20
                                                ELSE 6 + lab.Hash(CONCAT('dispatch:', @dateKey, ':', p.ProductCode)) % 30 END AS Quantity) wanted;

    INSERT dbo.StockMovement (ActivityDate, MovementAt, ProductID, LocationID, MovementType, Quantity, ReferenceNo, ActivityKey)
    SELECT @d, MovementAt, ProductID, LocationID, MovementType, Quantity, ReferenceNo, ActivityKey FROM @events;
    ;WITH DailyTotals AS (
      SELECT ProductID, LocationID, SUM(Quantity) AS NetQuantity, MAX(MovementAt) AS LastMovementAt
      FROM @events GROUP BY ProductID, LocationID
    )
    UPDATE b SET AvailableQuantity = b.AvailableQuantity + d.NetQuantity, LastMovementAt = d.LastMovementAt
    FROM dbo.InventoryBalance b JOIN DailyTotals d ON d.ProductID = b.ProductID AND d.LocationID = b.LocationID;
    COMMIT TRANSACTION;
  END TRY
  BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
  END CATCH
END
GO
CREATE OR ALTER VIEW reporting.vw_AvailableStock AS
SELECT p.ProductCode, p.ProductName, p.ProductCategory, p.UnitOfMeasure, l.LocationCode, l.LocationName,
       b.AvailableQuantity AS LocationAvailableQuantity,
       SUM(b.AvailableQuantity) OVER (PARTITION BY p.ProductID) AS AvailableQuantity,
       p.ReorderLevel, b.LastMovementAt
FROM dbo.InventoryBalance b
JOIN dbo.Product p ON p.ProductID = b.ProductID
JOIN dbo.Location l ON l.LocationID = b.LocationID;
GO
CREATE OR ALTER VIEW reporting.vw_ProductStockLevels AS
SELECT p.ProductCode, p.ProductName, p.ProductCategory, p.UnitOfMeasure,
       SUM(b.AvailableQuantity) AS AvailableQuantity, p.ReorderLevel,
       CASE WHEN SUM(b.AvailableQuantity) < p.ReorderLevel THEN 'Yes' ELSE 'No' END AS BelowReorderLevel,
       CAST(SUM(b.AvailableQuantity * p.UnitCostNZD) AS decimal(14, 2)) AS StockValueNZD,
       COUNT(*) AS StockedLocationCount, MAX(b.LastMovementAt) AS LastMovementAt
FROM dbo.Product p
JOIN dbo.InventoryBalance b ON b.ProductID = p.ProductID
GROUP BY p.ProductCode, p.ProductName, p.ProductCategory, p.UnitOfMeasure, p.ReorderLevel;
GO
CREATE OR ALTER VIEW reporting.vw_LowStock AS
SELECT ProductCode, ProductName, ProductCategory, UnitOfMeasure, AvailableQuantity, ReorderLevel, StockValueNZD, LastMovementAt
FROM reporting.vw_ProductStockLevels
WHERE BelowReorderLevel = 'Yes';
GO
CREATE OR ALTER VIEW reporting.vw_StockMovements AS
SELECT m.ActivityDate, m.MovementAt, p.ProductCode, p.ProductName, p.ProductCategory,
       l.LocationCode, l.LocationName, m.MovementType, m.Quantity, p.UnitOfMeasure, m.ReferenceNo
FROM dbo.StockMovement m
JOIN dbo.Product p ON p.ProductID = m.ProductID
JOIN dbo.Location l ON l.LocationID = m.LocationID;
GO
CREATE OR ALTER VIEW reporting.vw_DailyStockActivity AS
SELECT m.ActivityDate, p.ProductCode, p.ProductName, p.ProductCategory, p.UnitOfMeasure,
       SUM(CASE WHEN m.MovementType = 'Production' THEN m.Quantity ELSE 0 END) AS ProductionAddedQuantity,
       SUM(CASE WHEN m.MovementType = 'Dispatch' THEN -m.Quantity ELSE 0 END) AS DispatchDeductedQuantity,
       SUM(CASE WHEN m.MovementType = 'Receipt' THEN m.Quantity ELSE 0 END) AS ReceivedQuantity,
       SUM(CASE WHEN m.MovementType IN ('Issue to production', 'Assembly consumption') THEN -m.Quantity ELSE 0 END) AS ProductionIssuedQuantity,
       COUNT(*) AS MovementCount
FROM dbo.StockMovement m
JOIN dbo.Product p ON p.ProductID = m.ProductID
GROUP BY m.ActivityDate, p.ProductCode, p.ProductName, p.ProductCategory, p.UnitOfMeasure;
GO
