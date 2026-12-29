-- Sales: the order intake, the one way InLine Bridge may add anything to the sales system.
-- Bridge never writes to tables. It runs intake.usp_AddOrder with its own login, point_orders,
-- which may run that procedure and nothing else: it can't read or change any table. The procedure
-- checks the order, adds it the way the sales system's own screens would, and remembers the
-- sender's reference, so an order sent twice is added once.
-- $(ORDERS_PASSWORD) is filled in by the lab worker from legacy-lab/.env.
USE Sales;
GO
IF SCHEMA_ID('intake') IS NULL EXEC('CREATE SCHEMA intake');
GO
-- Orders that came in through the intake: the sender's reference, the order it became, and the
-- details the order tables have no columns for.
IF OBJECT_ID('intake.WEB_ORD') IS NULL
CREATE TABLE intake.WEB_ORD (
  EXT_REF varchar(40) NOT NULL PRIMARY KEY,
  ORD_NO varchar(14) NOT NULL REFERENCES dbo.ORD_HDR,
  DELIV_DT date NOT NULL,
  PO_REF varchar(40) NULL,
  NOTES nvarchar(2000) NULL,
  RCVD_AT datetime2(0) NOT NULL DEFAULT SYSUTCDATETIME());
GO
/*
  Adds one wholesale order. @Lines is JSON: [{"style":"CBL","colour":"Navy","size":"M","qty":4,"unitPrice":122.00}, ...]
  Returns the order number in @OrderNo. If @ExternalRef was sent before, returns that order's
  number and adds nothing. Refuses, with a message saying why, an unknown customer, a style and
  colour not offered in the shipping season, an unknown size, or a line without a quantity.
*/
CREATE OR ALTER PROCEDURE intake.usp_AddOrder
  @ExternalRef varchar(40),
  @Customer varchar(50),
  @DeliveryDate date,
  @PoRef varchar(40) = NULL,
  @Notes nvarchar(2000) = NULL,
  @Lines nvarchar(max),
  @OrderNo varchar(14) OUTPUT
AS
BEGIN
  SET NOCOUNT ON;
  SET XACT_ABORT ON;
  DECLARE @msg nvarchar(400);

  SELECT @OrderNo = ORD_NO FROM intake.WEB_ORD WHERE EXT_REF = @ExternalRef;
  IF @OrderNo IS NOT NULL RETURN;

  IF NULLIF(LTRIM(@ExternalRef), '') IS NULL THROW 50001, N'The order has no reference.', 1;
  DECLARE @cust char(6) = (SELECT CUST_CD FROM dbo.CUST_MST WHERE CUST_NM = @Customer);
  IF @cust IS NULL
  BEGIN
    SET @msg = CONCAT(N'The sales system has no customer called "', @Customer, N'". Add them there first, or use their name as the sales system has it.');
    THROW 50002, @msg, 1;
  END
  -- The season is the one shipping by the delivery date.
  DECLARE @season char(4) = (SELECT TOP 1 SEASON_CD FROM dbo.SEASON_MST WHERE SHIP_FROM <= @DeliveryDate ORDER BY SHIP_FROM DESC);
  IF @season IS NULL SET @season = (SELECT TOP 1 SEASON_CD FROM dbo.SEASON_MST ORDER BY SHIP_FROM);

  IF ISJSON(@Lines) <> 1 THROW 50003, N'The order lines can''t be read.', 1;
  -- Read wider than the tables allow, so a long value is refused below rather than cut short into another one.
  DECLARE @l TABLE (LIN_NO smallint NOT NULL PRIMARY KEY, STYLE_CD varchar(20) NULL, COLOUR varchar(60) NULL, SIZE_CD varchar(20) NULL, QTY int NULL, UNIT_PRC decimal(8, 2) NULL);
  INSERT @l (LIN_NO, STYLE_CD, COLOUR, SIZE_CD, QTY, UNIT_PRC)
  SELECT CAST(j.[key] AS int) + 1, x.style, x.colour, x.size, x.qty, x.unitPrice
  FROM OPENJSON(@Lines) j
  CROSS APPLY OPENJSON(j.value) WITH (style varchar(20), colour varchar(60), size varchar(20), qty int, unitPrice decimal(8, 2)) x;
  IF NOT EXISTS (SELECT 1 FROM @l) THROW 50004, N'The order has no lines.', 1;
  IF EXISTS (SELECT 1 FROM @l WHERE QTY IS NULL OR QTY < 1 OR UNIT_PRC IS NULL OR UNIT_PRC < 0)
    THROW 50005, N'Every line needs a quantity of at least 1 and a price.', 1;
  SELECT TOP 1 @msg = CONCAT(N'The sales system has no style ', l.STYLE_CD, N' in ', l.COLOUR, N'.')
  FROM @l l WHERE NOT EXISTS (SELECT 1 FROM dbo.STYLE_COL c WHERE c.STYLE_CD = l.STYLE_CD AND c.COLOUR = l.COLOUR);
  IF @msg IS NOT NULL THROW 50006, @msg, 1;
  SELECT TOP 1 @msg = CONCAT(N'The sales system has no ', l.STYLE_CD, N' in ', l.COLOUR, N' for season ', @season, N'.')
  FROM @l l WHERE NOT EXISTS (
    SELECT 1 FROM dbo.STYLE_SEASON p WHERE p.SEASON_CD = @season AND p.STYLE_CD = l.STYLE_CD AND p.COLOUR = l.COLOUR
  );
  IF @msg IS NOT NULL THROW 50008, @msg, 1;
  SELECT TOP 1 @msg = CONCAT(N'The sales system has no size ', l.SIZE_CD, N'.')
  FROM @l l WHERE NOT EXISTS (SELECT 1 FROM dbo.SIZE_MST s WHERE s.SIZE_CD = l.SIZE_CD);
  IF @msg IS NOT NULL THROW 50007, @msg, 1;

  BEGIN TRAN;
    SELECT @OrderNo = ORD_NO FROM intake.WEB_ORD WITH (UPDLOCK, HOLDLOCK) WHERE EXT_REF = @ExternalRef;
    IF @OrderNo IS NOT NULL
    BEGIN
      COMMIT;
      RETURN;
    END
    -- Web orders are numbered WEB + date + a running number for the day, e.g. WEB261212001.
    DECLARE @prefix varchar(9) = CONCAT('WEB', FORMAT(GETDATE(), 'yyMMdd'));
    DECLARE @next int = 1 + ISNULL((SELECT MAX(CAST(RIGHT(ORD_NO, 3) AS int)) FROM dbo.ORD_HDR WITH (UPDLOCK, HOLDLOCK)
                                    WHERE ORD_NO LIKE @prefix + '[0-9][0-9][0-9]'), 0);
    SET @OrderNo = CONCAT(@prefix, RIGHT(CONCAT('00', @next), 3));
    INSERT dbo.ORD_HDR (ORD_NO, ORD_DT, CUST_CD, SEASON_CD, CANC_FLG) VALUES (@OrderNo, CAST(GETDATE() AS date), @cust, @season, 'N');
    INSERT dbo.ORD_LIN (ORD_NO, LIN_NO, STYLE_CD, COLOUR, SIZE_CD, QTY, UNIT_PRC)
    SELECT @OrderNo, LIN_NO, STYLE_CD, COLOUR, SIZE_CD, QTY, UNIT_PRC FROM @l;
    INSERT intake.WEB_ORD (EXT_REF, ORD_NO, DELIV_DT, PO_REF, NOTES) VALUES (@ExternalRef, @OrderNo, @DeliveryDate, NULLIF(@PoRef, ''), NULLIF(@Notes, N''));
  COMMIT;
END
GO
-- The login Bridge adds orders with. It may run the intake procedure and nothing else.
IF SUSER_ID('point_orders') IS NULL CREATE LOGIN point_orders WITH PASSWORD = '$(ORDERS_PASSWORD)', CHECK_POLICY = ON;
ELSE ALTER LOGIN point_orders WITH PASSWORD = '$(ORDERS_PASSWORD)';
GO
USE Sales;
IF USER_ID('point_orders') IS NULL CREATE USER point_orders FOR LOGIN point_orders;
GRANT EXECUTE ON OBJECT::intake.usp_AddOrder TO point_orders;
GO
