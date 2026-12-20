-- ============================================================================
-- File: 03_powerbi_views.sql
-- Purpose: Semantic reporting views for Power BI over the Olympics star schema.
--          Historical NULL values are preserved without imputation.
-- ============================================================================

USE olympics_data_analysis;
GO

CREATE OR ALTER VIEW dbo.vw_medal_results AS
SELECT
    f.result_key,
    f.athlete_id,
    a.name          AS athlete_name,
    a.born_country,
    a.noc           AS athlete_noc,
    f.event_key,
    e.year,
    e.games_type,
    e.discipline,
    e.event_name,
    f.noc           AS result_noc,
    f.team,
    f.as_name,
    f.place,
    f.tied,
    f.medal
FROM dbo.fact_results AS f
INNER JOIN dbo.dim_athlete AS a
    ON f.athlete_id = a.athlete_id
INNER JOIN dbo.dim_event AS e
    ON f.event_key = e.event_key;
GO

CREATE OR ALTER VIEW dbo.vw_athlete_profiles AS
SELECT
    athlete_id,
    name,
    born_date,
    born_city,
    born_region,
    born_country,
    noc,
    height_cm,
    weight_kg,
    died_date,
    CASE WHEN born_date  IS NULL THEN 1 ELSE 0 END AS is_born_date_null,
    CASE WHEN height_cm  IS NULL THEN 1 ELSE 0 END AS is_height_null,
    CASE WHEN weight_kg  IS NULL THEN 1 ELSE 0 END AS is_weight_null
FROM dbo.dim_athlete;
GO