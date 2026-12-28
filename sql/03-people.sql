-- People: a pretend on-prem HR system for Fabrix-Koru Knitwear (staff, absence, training). All names are made up.
IF DB_ID('People') IS NULL CREATE DATABASE People;
GO
USE People;
GO
IF SCHEMA_ID('reporting') IS NULL EXEC('CREATE SCHEMA reporting');
GO
IF SCHEMA_ID('lab') IS NULL EXEC('CREATE SCHEMA lab');
GO
IF OBJECT_ID('dbo.EMP') IS NULL
CREATE TABLE dbo.EMP (EMP_NO char(5) PRIMARY KEY, FIRST_NM varchar(30) NOT NULL, LAST_NM varchar(30) NOT NULL, DEPT_CD char(4) NOT NULL, START_DT date NOT NULL, LEAVE_DT date NULL);
IF OBJECT_ID('dbo.ABSENCE') IS NULL
CREATE TABLE dbo.ABSENCE (EMP_NO char(5) NOT NULL REFERENCES dbo.EMP, ABS_DT date NOT NULL, ABS_TYP varchar(4) NOT NULL, HRS decimal(4, 2) NOT NULL, PRIMARY KEY (EMP_NO, ABS_DT));
IF OBJECT_ID('dbo.TRAINING') IS NULL
CREATE TABLE dbo.TRAINING (EMP_NO char(5) NOT NULL REFERENCES dbo.EMP, COURSE varchar(40) NOT NULL, DONE_DT date NOT NULL, EXPIRES_DT date NOT NULL, PRIMARY KEY (EMP_NO, COURSE));
GO
IF NOT EXISTS (SELECT 1 FROM dbo.EMP)
INSERT dbo.EMP (EMP_NO, FIRST_NM, LAST_NM, DEPT_CD, START_DT, LEAVE_DT)
SELECT CONCAT('E', RIGHT(CONCAT('000', 1000 + g.value), 4)),
       CHOOSE(1 + g.value % 12, 'Aisha', 'Ben', 'Chloe', 'Dev', 'Ella', 'Finn', 'Grace', 'Hassan', 'Isla', 'Jack', 'Kiran', 'Leah'),
       CHOOSE(1 + (g.value * 7) % 11, 'Ahmed', 'Brown', 'Clarke', 'Davies', 'Evans', 'Green', 'Hughes', 'Iqbal', 'Jones', 'Khan', 'Lewis'),
       CHOOSE(1 + g.value % 5, 'KNIT', 'LINK', 'WHSE', 'FIN', 'MANT'),
       DATEADD(day, -(200 + (g.value * 97) % 3000), CAST(GETDATE() AS date)),
       CASE WHEN g.value % 17 = 0 THEN DATEADD(day, -(g.value % 60), CAST(GETDATE() AS date)) END
FROM GENERATE_SERIES(1, 42) g;
IF NOT EXISTS (SELECT 1 FROM dbo.TRAINING)
INSERT dbo.TRAINING (EMP_NO, COURSE, DONE_DT, EXPIRES_DT)
SELECT e.EMP_NO, c.COURSE, DATEADD(day, d.n - 365 * c.YEARS, CAST(GETDATE() AS date)), DATEADD(day, d.n, CAST(GETDATE() AS date))
FROM dbo.EMP e
CROSS JOIN (VALUES ('Manual handling', 3), ('Fire safety', 1), ('Forklift licence', 3), ('Knitting machine guarding', 2), ('First aid', 3)) c (COURSE, YEARS)
CROSS APPLY (SELECT ABS(CHECKSUM(CONCAT(e.EMP_NO, c.COURSE))) % 420 - 40 AS n) d
WHERE e.LEAVE_DT IS NULL AND (c.COURSE <> 'Forklift licence' OR e.DEPT_CD = 'WHSE') AND (c.COURSE <> 'Knitting machine guarding' OR e.DEPT_CD IN ('KNIT', 'MANT')) AND (c.COURSE <> 'First aid' OR ABS(CHECKSUM(e.EMP_NO)) % 4 = 0);
GO
CREATE OR ALTER PROCEDURE lab.AddDay @d date AS
BEGIN
  SET NOCOUNT ON;
  IF DATENAME(weekday, @d) IN ('Saturday', 'Sunday') RETURN;
  INSERT dbo.ABSENCE (EMP_NO, ABS_DT, ABS_TYP, HRS)
  SELECT e.EMP_NO, @d, t.TYP, CASE WHEN ABS(CHECKSUM(CONCAT('h', @d, e.EMP_NO))) % 5 = 0 THEN 3.75 ELSE 7.5 END
  FROM dbo.EMP e
  CROSS APPLY (SELECT CASE WHEN ABS(CHECKSUM(CONCAT('s', @d, e.EMP_NO))) % 29 = 0 THEN 'SICK'
                           WHEN ABS(CHECKSUM(CONCAT('h', @d, e.EMP_NO))) % 17 = 0 THEN 'HOL' END AS TYP) t
  WHERE t.TYP IS NOT NULL AND e.START_DT <= @d AND (e.LEAVE_DT IS NULL OR e.LEAVE_DT > @d)
    AND NOT EXISTS (SELECT 1 FROM dbo.ABSENCE a WHERE a.EMP_NO = e.EMP_NO AND a.ABS_DT = @d);
END
GO
CREATE OR ALTER VIEW reporting.vw_Headcount AS
SELECT CASE DEPT_CD WHEN 'KNIT' THEN 'Knitting' WHEN 'LINK' THEN 'Linking and finishing' WHEN 'WHSE' THEN 'Warehouse' WHEN 'FIN' THEN 'Finance' ELSE 'Maintenance' END AS Department,
       COUNT(*) AS Headcount
FROM dbo.EMP WHERE LEAVE_DT IS NULL OR LEAVE_DT > CAST(GETDATE() AS date)
GROUP BY DEPT_CD;
GO
CREATE OR ALTER VIEW reporting.vw_Absence AS
SELECT a.ABS_DT AS AbsenceDate, e.EMP_NO AS EmployeeNo, CONCAT(e.FIRST_NM, ' ', e.LAST_NM) AS Name,
       CASE e.DEPT_CD WHEN 'KNIT' THEN 'Knitting' WHEN 'LINK' THEN 'Linking and finishing' WHEN 'WHSE' THEN 'Warehouse' WHEN 'FIN' THEN 'Finance' ELSE 'Maintenance' END AS Department,
       CASE a.ABS_TYP WHEN 'SICK' THEN 'Sickness' ELSE 'Holiday' END AS AbsenceType, a.HRS AS Hours
FROM dbo.ABSENCE a JOIN dbo.EMP e ON e.EMP_NO = a.EMP_NO;
GO
CREATE OR ALTER VIEW reporting.vw_TrainingDue AS
SELECT e.EMP_NO AS EmployeeNo, CONCAT(e.FIRST_NM, ' ', e.LAST_NM) AS Name,
       CASE e.DEPT_CD WHEN 'KNIT' THEN 'Knitting' WHEN 'LINK' THEN 'Linking and finishing' WHEN 'WHSE' THEN 'Warehouse' WHEN 'FIN' THEN 'Finance' ELSE 'Maintenance' END AS Department,
       t.COURSE AS Course, t.EXPIRES_DT AS ExpiresOn, DATEDIFF(day, CAST(GETDATE() AS date), t.EXPIRES_DT) AS DaysLeft
FROM dbo.TRAINING t JOIN dbo.EMP e ON e.EMP_NO = t.EMP_NO
WHERE e.LEAVE_DT IS NULL AND t.EXPIRES_DT <= DATEADD(day, 30, CAST(GETDATE() AS date));
GO
