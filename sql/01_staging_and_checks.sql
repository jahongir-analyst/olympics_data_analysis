-- ============================================================================
-- File: 01_staging_and_checks.sql
-- Project: olympics_data_analysis
-- Purpose: Create database (if not exists) and switch context for staging load
-- ============================================================================

USE master;
GO

-- Create the database only if it does not already exist (idempotent run)
IF DB_ID(N'olympics_data_analysis') IS NULL
BEGIN
    CREATE DATABASE olympics_data_analysis;
END
GO

-- Switch to the target database for subsequent staging/schema scripts
USE olympics_data_analysis;
GO

USE olympics_data_analysis;
GO

-- 1. Row counts for staged tables
SELECT 'bios_clean' AS table_name, COUNT(*) AS total_rows FROM dbo.bios_clean
UNION ALL
SELECT 'results_clean', COUNT(*) FROM dbo.results_clean;
GO

-- 2. Check athlete_id values that cannot be cast to BIGINT
SELECT COUNT(*) AS bad_athlete_id_count
FROM dbo.results_clean
WHERE athlete_id IS NOT NULL
  AND TRY_CAST(athlete_id AS BIGINT) IS NULL;
GO

-- 3. Check orphan athlete IDs (present in results_clean, missing in bios_clean)
SELECT COUNT(DISTINCT r.athlete_id) AS orphan_athlete_ids
FROM dbo.results_clean r
LEFT JOIN dbo.bios_clean b
  ON TRY_CAST(r.athlete_id AS BIGINT) = b.athlete_id
WHERE r.athlete_id IS NOT NULL
  AND b.athlete_id IS NULL;
GO

-- 4. Inspect distinct values in tied before casting to BIT
SELECT tied, COUNT(*) AS cnt
FROM dbo.results_clean
GROUP BY tied
ORDER BY cnt DESC;
GO

-- 5. Profile historical NULL rates in bios_clean (kept as-is, no imputation)
SELECT
    COUNT(*) AS total_athletes,
    SUM(CASE WHEN born_date IS NULL THEN 1 ELSE 0 END) AS null_born_date,
    SUM(CASE WHEN born_city IS NULL THEN 1 ELSE 0 END) AS null_born_city,
    SUM(CASE WHEN height_cm IS NULL THEN 1 ELSE 0 END) AS null_height_cm,
    SUM(CASE WHEN weight_kg IS NULL THEN 1 ELSE 0 END) AS null_weight_kg,
    SUM(CASE WHEN died_date IS NULL THEN 1 ELSE 0 END) AS null_died_date
FROM dbo.bios_clean;
GO

-- 6. Verify athlete_id uniqueness in bios_clean
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT athlete_id) AS distinct_athletes
FROM dbo.bios_clean;
GO