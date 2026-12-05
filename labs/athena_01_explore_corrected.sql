-- CHANGES FROM THE ORIGINAL KIT FILE:
-- original -> corrected: why
-- (no DDL before A6) -> added DROP TABLE IF EXISTS aeroforge_raw.market_prices_api; and CREATE EXTERNAL TABLE ... STORED AS ION with usd_per_kg: decimal(12,4) before A6: Athena's default JsonSerDe failed on multi-line JSON (HIVE_CURSOR_ERROR), ALTER TABLE SET SERDE was unsupported, and Ion failed casting JSON decimals to double (IonDecimalLite cannot be cast to IonFloat).

-- =============================================================================
-- AeroForge Core Build - Athena part 1: explore and profile (bronze vs silver)
-- Run ONE statement at a time in the Athena query editor.
-- Before you start: Athena -> Settings -> Query result location =
--     s3://<OPS_BUCKET>/athena-results/
-- After each query, note "Data scanned" (bottom of the results panel).
-- =============================================================================

-- ---------------------------------------------------------------------------
-- A. RAW (bronze) zone - database aeroforge_raw, created by aeroforge-raw-crawler
-- ---------------------------------------------------------------------------

-- A1. How many rows landed in each raw table?
SELECT 'iot_telemetry_hourly' AS tbl, COUNT(*) AS row_count FROM aeroforge_raw.iot_telemetry_hourly
UNION ALL SELECT 'mes_work_orders',          COUNT(*) FROM aeroforge_raw.mes_work_orders
UNION ALL SELECT 'cmms_maintenance_orders',  COUNT(*) FROM aeroforge_raw.cmms_maintenance_orders
UNION ALL SELECT 'erp_ap_invoices',          COUNT(*) FROM aeroforge_raw.erp_ap_invoices
UNION ALL SELECT 'erp_gl_journal_lines',     COUNT(*) FROM aeroforge_raw.erp_gl_journal_lines
UNION ALL SELECT 'finance_budget',           COUNT(*) FROM aeroforge_raw.finance_budget
UNION ALL SELECT 'master_machines',          COUNT(*) FROM aeroforge_raw.master_machines
ORDER BY 1;

-- A2. Peek at telemetry. Which column types did the crawler infer? (Glue -> Tables)
SELECT * FROM aeroforge_raw.iot_telemetry_hourly LIMIT 10;

-- A3. Completeness: 30 days x 24 hours = 720 readings expected per machine.
--     Which machines are short? What could a gap in telemetry mean on a shop floor?
SELECT machine_id,
       COUNT(*)                                    AS readings,
       COUNT(DISTINCT ts_utc)                      AS distinct_hours,
       COUNT(*) - COUNT(DISTINCT ts_utc)           AS repeated_hours,
       720 - COUNT(DISTINCT ts_utc)                AS missing_hours
FROM aeroforge_raw.iot_telemetry_hourly
GROUP BY machine_id
ORDER BY missing_hours DESC, repeated_hours DESC;

-- A4. Units check (the README told you to check this). What do you see?
SELECT temp_unit, COUNT(*) AS readings, ROUND(AVG(temp), 1) AS avg_temp, MIN(ts_utc) AS first_seen, MAX(ts_utc) AS last_seen
FROM aeroforge_raw.iot_telemetry_hourly
GROUP BY temp_unit;

-- A5. COST BASELINE: a typical analytic query on the RAW CSV. Record "Data scanned".
SELECT machine_id, ROUND(AVG(vibration_mm_s), 3) AS avg_vibration
FROM aeroforge_raw.iot_telemetry_hourly
WHERE ts_utc BETWEEN '2026-09-15' AND '2026-09-16'
GROUP BY machine_id
ORDER BY avg_vibration DESC;

-- A6. Semi-structured data: the market-price API returns ONE JSON document with an
--     array. UNNEST turns the array into rows. Read the "note" field carefully.
DROP TABLE IF EXISTS aeroforge_raw.market_prices_api;

CREATE EXTERNAL TABLE aeroforge_raw.market_prices_api (
  note string,
  records array<struct<
    `date`: string,
    commodity: string,
    usd_per_kg: decimal(12,4)
  >>
)
STORED AS ION
LOCATION 's3://<LAKE_BUCKET>/raw/market_prices_api/';

SELECT m.note, r."date", r.commodity, r.usd_per_kg
FROM aeroforge_raw.market_prices_api m
CROSS JOIN UNNEST(m.records) AS t(r)
ORDER BY r."date", r.commodity
LIMIT 12;

-- A7. Live API data landed by the aeroforge-ingest-weather Lambda (JSON Lines).
--     ingest_date is a PARTITION created from the S3 folder name.
SELECT ingest_date, plant_id, COUNT(*) AS days, MIN("date") AS first_day, MAX("date") AS last_day
FROM aeroforge_raw.external_weather
GROUP BY ingest_date, plant_id
ORDER BY ingest_date, plant_id;


-- ---------------------------------------------------------------------------
-- B. CURATED (silver) zone - database aeroforge_curated, after the Glue job
--    and aeroforge-curated-crawler
-- ---------------------------------------------------------------------------

-- B1. Same question as A5, on typed + partitioned Parquet. Compare "Data scanned".
--     Explain the difference: columnar format + partition pruning on dt.
SELECT machine_id, ROUND(AVG(vibration_mm_s), 3) AS avg_vibration
FROM aeroforge_curated.iot_telemetry_hourly
WHERE dt = '2026-09-15'
GROUP BY machine_id
ORDER BY avg_vibration DESC;

-- B2. What did the Glue job remove? Raw vs silver row counts for telemetry.
SELECT (SELECT COUNT(*) FROM aeroforge_raw.iot_telemetry_hourly)     AS raw_rows,
       (SELECT COUNT(*) FROM aeroforge_curated.iot_telemetry_hourly) AS silver_rows;

-- B3. Lineage: every silver row knows which raw file it came from and when it was processed.
SELECT "_source_file", "_processed_at", COUNT(*) AS row_count
FROM aeroforge_curated.erp_gl_journal_lines
GROUP BY 1, 2;

-- B4. After Your turn #1: temp_c should be in Celsius everywhere. Prove it.
SELECT temp_unit, ROUND(MIN(temp_c), 1) AS min_c, ROUND(AVG(temp_c), 1) AS avg_c, ROUND(MAX(temp_c), 1) AS max_c
FROM aeroforge_curated.iot_telemetry_hourly
GROUP BY temp_unit;
