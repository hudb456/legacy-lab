-- Runs last. A read-only login for InLine Bridge: in every database that has a
-- "reporting" schema (the lab's own and any you add), it can read that schema and nothing else.
-- $(READER_PASSWORD) is filled in by the lab worker from legacy-lab/.env.
IF SUSER_ID('point_reader') IS NULL CREATE LOGIN point_reader WITH PASSWORD = '$(READER_PASSWORD)', CHECK_POLICY = ON;
ELSE ALTER LOGIN point_reader WITH PASSWORD = '$(READER_PASSWORD)';
GO
DECLARE @db sysname, @cmd nvarchar(max);
DECLARE dbs CURSOR LOCAL FAST_FORWARD FOR
  SELECT name FROM sys.databases WHERE database_id > 4 AND state_desc = 'ONLINE';
OPEN dbs;
FETCH NEXT FROM dbs INTO @db;
WHILE @@FETCH_STATUS = 0
BEGIN
  SET @cmd = N'USE ' + QUOTENAME(@db) + N';
    IF SCHEMA_ID(''reporting'') IS NOT NULL
    BEGIN
      IF USER_ID(''point_reader'') IS NULL CREATE USER point_reader FOR LOGIN point_reader;
      GRANT SELECT ON SCHEMA::reporting TO point_reader;
    END';
  EXEC (@cmd);
  FETCH NEXT FROM dbs INTO @db;
END
GO
