-- Sales: five additional wholesale customers with a fixed, repeatable four-season order history.
-- Existing reporting views pick these customers and orders up automatically.
USE Sales;
GO
INSERT dbo.CUST_MST (CUST_CD, CUST_NM, CUST_TYP, COUNTRY, REGION, REP_NM, SINCE, UNTIL, ORD_RATE, PACK, DISC_PCT)
SELECT v.CUST_CD, v.CUST_NM, v.CUST_TYP, v.COUNTRY, v.REGION, v.REP_NM, v.SINCE, v.UNTIL, v.ORD_RATE, v.PACK, v.DISC_PCT
FROM (VALUES
  ('C00118', 'Alder & Ash Outfitters', 'Independent', 'UK', 'Midlands', 'Jo Patel', '2022-04-01', CAST(NULL AS date), 22, 1, 0.0),
  ('C00119', 'Southern Cross Knitwear', 'Export', 'Australia', 'Export', 'Amira Khan', '2023-08-01', CAST(NULL AS date), 18, 2, 12.5),
  ('C00120', 'Willowmere Department Store', 'Department store', 'UK', 'London', 'Dan Reid', '2024-02-01', CAST(NULL AS date), 32, 3, 10.0),
  ('C00121', 'Good Wool Online', 'Online', 'UK', 'Online', 'Amira Khan', '2024-05-01', CAST(NULL AS date), 35, 2, 7.5),
  ('C00122', 'Maple & Moss', 'Export', 'Canada', 'Export', 'Amira Khan', '2023-03-01', CAST(NULL AS date), 14, 2, 12.0)
) v (CUST_CD, CUST_NM, CUST_TYP, COUNTRY, REGION, REP_NM, SINCE, UNTIL, ORD_RATE, PACK, DISC_PCT)
WHERE NOT EXISTS (SELECT 1 FROM dbo.CUST_MST c WHERE c.CUST_CD = v.CUST_CD);

INSERT dbo.CUST_PREF (CUST_CD, GRP_CD, PCT)
SELECT p.CUST_CD, g.GRP_CD, CASE g.GRP_CD WHEN 'JMP' THEN p.J WHEN 'CRD' THEN p.C WHEN 'ACC' THEN p.A WHEN 'GLV' THEN 40 ELSE p.L END
FROM (VALUES
  ('C00118', 65, 55, 45, 40), ('C00119', 70, 45, 65, 35), ('C00120', 60, 65, 55, 55),
  ('C00121', 45, 50, 65, 70), ('C00122', 55, 60, 50, 45)
) p (CUST_CD, J, C, A, L)
CROSS JOIN dbo.GRP_MST g
WHERE NOT EXISTS (SELECT 1 FROM dbo.CUST_PREF cp WHERE cp.CUST_CD = p.CUST_CD AND cp.GRP_CD = g.GRP_CD);
GO
-- Fixed order numbers and dates keep the sample history stable across fresh starts and reruns.
INSERT dbo.ORD_HDR (ORD_NO, ORD_DT, CUST_CD, SEASON_CD, CANC_FLG)
SELECT v.ORD_NO, v.ORD_DT, v.CUST_CD, v.SEASON_CD, 'N'
FROM (VALUES
  ('SM250211001', '2025-02-11', 'C00118', 'AW25'), ('SM250218001', '2025-02-18', 'C00119', 'AW25'),
  ('SM250225001', '2025-02-25', 'C00120', 'AW25'), ('SM250304001', '2025-03-04', 'C00121', 'AW25'),
  ('SM250311001', '2025-03-11', 'C00122', 'AW25'), ('SM250812001', '2025-08-12', 'C00118', 'SS26'),
  ('SM250819001', '2025-08-19', 'C00119', 'SS26'), ('SM250826001', '2025-08-26', 'C00120', 'SS26'),
  ('SM250902001', '2025-09-02', 'C00121', 'SS26'), ('SM250909001', '2025-09-09', 'C00122', 'SS26'),
  ('SM260210001', '2026-02-10', 'C00118', 'AW26'), ('SM260217001', '2026-02-17', 'C00119', 'AW26'),
  ('SM260224001', '2026-02-24', 'C00120', 'AW26'), ('SM260303001', '2026-03-03', 'C00121', 'AW26'),
  ('SM260310001', '2026-03-10', 'C00122', 'AW26'), ('SM260908001', '2026-09-08', 'C00118', 'SS27'),
  ('SM260915001', '2026-09-15', 'C00119', 'SS27'), ('SM260922001', '2026-09-22', 'C00120', 'SS27'),
  ('SM261006001', '2026-10-06', 'C00121', 'SS27'), ('SM261013001', '2026-10-13', 'C00122', 'SS27')
) v (ORD_NO, ORD_DT, CUST_CD, SEASON_CD)
WHERE NOT EXISTS (SELECT 1 FROM dbo.ORD_HDR h WHERE h.ORD_NO = v.ORD_NO);

DECLARE @SampleLines TABLE (
  ORD_NO varchar(14), LIN_NO smallint, STYLE_CD char(3), COLOUR varchar(20), SIZE_CD varchar(3), QTY int, UNIT_PRC decimal(8, 2),
  PRIMARY KEY (ORD_NO, LIN_NO)
);
INSERT @SampleLines VALUES
  ('SM250211001', 1, 'CRW', 'Navy', 'M', 24, 85.00), ('SM250211001', 2, 'CBL', 'Oatmeal', 'L', 12, 122.00),
  ('SM250218001', 1, 'FIS', 'Oatmeal', 'L', 24, 112.88), ('SM250218001', 2, 'BNE', 'Burgundy', 'OS', 48, 17.50),
  ('SM250225001', 1, 'SHW', 'Oatmeal', 'L', 24, 124.20), ('SM250225001', 2, 'SCF', 'Navy', 'OS', 36, 32.40),
  ('SM250304001', 1, 'VNK', 'Grey marl', 'M', 18, 78.63), ('SM250304001', 2, 'MIT', 'Navy', 'OS', 24, 16.65),
  ('SM250311001', 1, 'ZIP', 'Oatmeal', 'M', 24, 86.24), ('SM250311001', 2, 'BNE', 'Mustard', 'OS', 36, 17.60),
  ('SM250812001', 1, 'CTN', 'Sage', 'M', 20, 71.00), ('SM250812001', 2, 'LIN', 'Ecru', 'S', 12, 62.00),
  ('SM250819001', 1, 'CTC', 'Ecru', 'M', 20, 77.88), ('SM250819001', 2, 'LIN', 'Sage', 'L', 12, 54.25),
  ('SM250826001', 1, 'CRW', 'Charcoal', 'M', 36, 76.50), ('SM250826001', 2, 'CTC', 'Navy', 'L', 24, 80.10),
  ('SM250902001', 1, 'CTN', 'Sage', 'L', 20, 65.68), ('SM250902001', 2, 'BTN', 'Navy/Ecru', 'M', 12, 74.00),
  ('SM250909001', 1, 'CTC', 'Sky blue', 'M', 20, 78.32), ('SM250909001', 2, 'CRW', 'Oatmeal', 'L', 18, 74.80),
  ('SM260210001', 1, 'ZIP', 'Bottle green', 'L', 18, 98.00), ('SM260210001', 2, 'SCF', 'Mustard', 'OS', 24, 36.00),
  ('SM260217001', 1, 'GNS', 'Navy', 'XL', 16, 100.63), ('SM260217001', 2, 'MIT', 'Mustard', 'OS', 24, 15.75),
  ('SM260224001', 1, 'CBL', 'Bottle green', 'M', 30, 109.80), ('SM260224001', 2, 'ZIP', 'Navy', 'L', 18, 88.20),
  ('SM260303001', 1, 'CRW', 'Navy', 'S', 12, 78.63), ('SM260303001', 2, 'FIS', 'Navy', 'M', 12, 119.33),
  ('SM260310001', 1, 'SHW', 'Charcoal', 'L', 18, 121.44), ('SM260310001', 2, 'MIT', 'Grey marl', 'OS', 24, 15.84),
  ('SM260908001', 1, 'BTN', 'Navy/Ecru', 'M', 20, 80.00), ('SM260908001', 2, 'CTC', 'Sky blue', 'L', 16, 89.00),
  ('SM260915001', 1, 'CTN', 'Sky blue', 'M', 24, 62.13), ('SM260915001', 2, 'BTN', 'Red/Ecru', 'L', 12, 70.00),
  ('SM260922001', 1, 'LIN', 'Ecru', 'M', 24, 55.80), ('SM260922001', 2, 'BTN', 'Navy/Ecru', 'S', 12, 72.00),
  ('SM261006001', 1, 'CTC', 'Ecru', 'S', 16, 82.33), ('SM261006001', 2, 'LIN', 'Sky blue', 'M', 16, 57.35),
  ('SM261013001', 1, 'CTN', 'Ecru', 'M', 24, 62.48), ('SM261013001', 2, 'BTN', 'Red/Ecru', 'L', 12, 70.40);

INSERT dbo.ORD_LIN (ORD_NO, LIN_NO, STYLE_CD, COLOUR, SIZE_CD, QTY, UNIT_PRC)
SELECT l.ORD_NO, l.LIN_NO, l.STYLE_CD, l.COLOUR, l.SIZE_CD, l.QTY, l.UNIT_PRC
FROM @SampleLines l
WHERE EXISTS (SELECT 1 FROM dbo.ORD_HDR h WHERE h.ORD_NO = l.ORD_NO)
  AND NOT EXISTS (SELECT 1 FROM dbo.ORD_LIN x WHERE x.ORD_NO = l.ORD_NO AND x.LIN_NO = l.LIN_NO);
GO
