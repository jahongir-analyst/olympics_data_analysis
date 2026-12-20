-- ============================================================================
-- File: 02_star_schema.sql
-- Purpose: Build the Olympics star schema (dim_athlete, dim_event, fact_results)
--          from staged tables (bios_clean, results_clean) with explicit type
--          casting, safe re-runs, referential integrity, and preserved NULLs.
-- ============================================================================

USE olympics_data_analysis;
GO

-- 0. Drop existing tables in FK-safe order (fact first, then dimensions)
IF OBJECT_ID('dbo.fact_results', 'U') IS NOT NULL
    DROP TABLE dbo.fact_results;
GO

IF OBJECT_ID('dbo.dim_event', 'U') IS NOT NULL
    DROP TABLE dbo.dim_event;
GO

IF OBJECT_ID('dbo.dim_athlete', 'U') IS NOT NULL
    DROP TABLE dbo.dim_athlete;
GO

-- 1. Dimension: Athletes
CREATE TABLE dbo.dim_athlete (
    athlete_id    BIGINT         NOT NULL CONSTRAINT PK_dim_athlete PRIMARY KEY,
    name          NVARCHAR(255)  NULL,
    born_date     DATE           NULL,
    born_city     NVARCHAR(255)  NULL,
    born_region   NVARCHAR(255)  NULL,
    born_country  NVARCHAR(255)  NULL,
    noc           NVARCHAR(MAX)  NULL,
    height_cm     DECIMAL(10, 2) NULL,
    weight_kg     DECIMAL(10, 2) NULL,
    died_date     DATE           NULL
);
GO

INSERT INTO dbo.dim_athlete (
    athlete_id,
    name,
    born_date,
    born_city,
    born_region,
    born_country,
    noc,
    height_cm,
    weight_kg,
    died_date
)
SELECT
    CAST(athlete_id AS BIGINT)              AS athlete_id,
    NULLIF(LTRIM(RTRIM(name)), '')          AS name,
    TRY_CAST(born_date AS DATE)             AS born_date,
    NULLIF(LTRIM(RTRIM(born_city)), '')     AS born_city,
    NULLIF(LTRIM(RTRIM(born_region)), '')   AS born_region,
    NULLIF(LTRIM(RTRIM(born_country)), '')  AS born_country,
    NULLIF(LTRIM(RTRIM(NOC)), '')           AS noc,
    TRY_CAST(height_cm AS DECIMAL(10, 2))   AS height_cm,
    TRY_CAST(weight_kg AS DECIMAL(10, 2))   AS weight_kg,
    TRY_CAST(died_date AS DATE)             AS died_date
FROM dbo.bios_clean;
GO

-- 2. Dimension: Events (deterministic hash for NULL-safe matching)
CREATE TABLE dbo.dim_event (
    event_key   INT            IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_event PRIMARY KEY,
    year        INT            NULL,
    games_type  NVARCHAR(255)  NULL,
    discipline  NVARCHAR(255)  NULL,
    event_name  NVARCHAR(255)  NULL,
    event_hash  VARBINARY(32)  NOT NULL
);
GO

WITH staged_events AS (
    SELECT
        TRY_CAST(year AS INT)                 AS year_val,
        NULLIF(LTRIM(RTRIM(type)), '')        AS games_type_val,
        NULLIF(LTRIM(RTRIM(Discipline)), '')  AS discipline_val,
        NULLIF(LTRIM(RTRIM(Event)), '')       AS event_name_val
    FROM dbo.results_clean
),
dedup_events AS (
    SELECT DISTINCT
        year_val,
        games_type_val,
        discipline_val,
        event_name_val,
        HASHBYTES(
            'SHA2_256',
            CONCAT_WS(
                N'|',
                COALESCE(CAST(year_val AS NVARCHAR(20)), N'<NULL>'),
                COALESCE(games_type_val, N'<NULL>'),
                COALESCE(discipline_val, N'<NULL>'),
                COALESCE(event_name_val, N'<NULL>')
            )
        ) AS event_hash_val
    FROM staged_events
)
INSERT INTO dbo.dim_event (
    year,
    games_type,
    discipline,
    event_name,
    event_hash
)
SELECT
    year_val,
    games_type_val,
    discipline_val,
    event_name_val,
    event_hash_val
FROM dedup_events;
GO

CREATE UNIQUE INDEX UX_dim_event_hash ON dbo.dim_event (event_hash);
GO

-- 3. Fact: Results
CREATE TABLE dbo.fact_results (
    result_key  BIGINT         IDENTITY(1,1) NOT NULL CONSTRAINT PK_fact_results PRIMARY KEY,
    athlete_id  BIGINT         NOT NULL,
    event_key   INT            NOT NULL,
    noc         NVARCHAR(MAX)  NULL,
    team        NVARCHAR(MAX)  NULL,
    as_name     NVARCHAR(255)  NULL,
    place       NVARCHAR(255)  NULL,
    tied        BIT            NULL,
    medal       NVARCHAR(255)  NULL,
    CONSTRAINT FK_fact_results_athlete FOREIGN KEY (athlete_id)
        REFERENCES dbo.dim_athlete (athlete_id),
    CONSTRAINT FK_fact_results_event FOREIGN KEY (event_key)
        REFERENCES dbo.dim_event (event_key)
);
GO

WITH staged_results AS (
    SELECT
        CAST(r.athlete_id AS BIGINT) AS athlete_id_val,
        HASHBYTES(
            'SHA2_256',
            CONCAT_WS(
                N'|',
                COALESCE(CAST(TRY_CAST(r.year AS INT) AS NVARCHAR(20)), N'<NULL>'),
                COALESCE(NULLIF(LTRIM(RTRIM(r.type)), ''), N'<NULL>'),
                COALESCE(NULLIF(LTRIM(RTRIM(r.Discipline)), ''), N'<NULL>'),
                COALESCE(NULLIF(LTRIM(RTRIM(r.Event)), ''), N'<NULL>')
            )
        ) AS event_hash_val,
        NULLIF(LTRIM(RTRIM(r.NOC)), '')   AS noc_val,
        NULLIF(LTRIM(RTRIM(r.Team)), '')  AS team_val,
        NULLIF(LTRIM(RTRIM(r.[As])), '')  AS as_name_val,
        NULLIF(LTRIM(RTRIM(r.place)), '') AS place_val,
        CASE
            WHEN UPPER(LTRIM(RTRIM(r.tied))) IN (N'TRUE', N'1')  THEN CAST(1 AS BIT)
            WHEN UPPER(LTRIM(RTRIM(r.tied))) IN (N'FALSE', N'0') THEN CAST(0 AS BIT)
            ELSE NULL
        END AS tied_val,
        NULLIF(LTRIM(RTRIM(r.Medal)), '') AS medal_val
    FROM dbo.results_clean r
)
INSERT INTO dbo.fact_results (
    athlete_id,
    event_key,
    noc,
    team,
    as_name,
    place,
    tied,
    medal
)
SELECT
    sr.athlete_id_val,
    de.event_key,
    sr.noc_val,
    sr.team_val,
    sr.as_name_val,
    sr.place_val,
    sr.tied_val,
    sr.medal_val
FROM staged_results sr
INNER JOIN dbo.dim_event de
    ON sr.event_hash_val = de.event_hash;
GO

-- 4. Post-load validation (row counts must match staging expectations)
SELECT 'bios_clean'    AS source_or_table, COUNT(*) AS row_count FROM dbo.bios_clean
UNION ALL
SELECT 'dim_athlete',                     COUNT(*)             FROM dbo.dim_athlete
UNION ALL
SELECT 'dim_event',                       COUNT(*)             FROM dbo.dim_event
UNION ALL
SELECT 'results_clean',                   COUNT(*)             FROM dbo.results_clean
UNION ALL
SELECT 'fact_results',                    COUNT(*)             FROM dbo.fact_results;
GO

-- 5. Verify zero unmatched / duplicated fact expansion
SELECT
    (SELECT COUNT(*) FROM dbo.results_clean) - (SELECT COUNT(*) FROM dbo.fact_results) AS row_count_diff;
GO