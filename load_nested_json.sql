-- =====================================================================
-- Load nested JSON (demo.json) into Snowflake properly
--   Bronze: raw JSON stored as VARIANT
--   Silver: parsed + flattened into a structured table
-- Note: the field name "Coverence" is kept as spelled in the source JSON.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Setup
-- ---------------------------------------------------------------------
CREATE DATABASE IF NOT EXISTS json_demo_db;
USE DATABASE json_demo_db;

CREATE SCHEMA IF NOT EXISTS bronze;
CREATE SCHEMA IF NOT EXISTS silver;


-- ---------------------------------------------------------------------
-- 1. Bronze: store the raw JSON as VARIANT
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE bronze.raw_json (
    raw_data    VARIANT,
    load_time   TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);

-- Option A: insert the JSON directly
-- (PARSE_JSON must be used in INSERT ... SELECT, not in INSERT ... VALUES)
INSERT INTO bronze.raw_json (raw_data)
SELECT PARSE_JSON('{
    "Status": ["ACTIVE"],
    "Coverence": [{
        "Sub": [{
            "EndDate":   ["2020-06-22"],
            "Source":    ["Test"],
            "Id":        ["CovId1"],
            "Type":      ["CovType1"],
            "StartDate": ["2019-06-22"],
            "Status":    ["ACTIVE"]
        }]
    }]
}');

-- Option B: load demo.json from an internal stage
-- (use this instead of Option A when loading from a file)
-- CREATE OR REPLACE FILE FORMAT bronze.json_format TYPE = JSON;
-- CREATE OR REPLACE STAGE bronze.json_stage FILE_FORMAT = bronze.json_format;
-- -- From SnowSQL: PUT file://demo.json @bronze.json_stage;
-- COPY INTO bronze.raw_json (raw_data)
-- FROM (SELECT $1 FROM @bronze.json_stage/demo.json)
-- FILE_FORMAT = (FORMAT_NAME = 'bronze.json_format');

-- Check the raw data
SELECT * FROM bronze.raw_json;


-- ---------------------------------------------------------------------
-- 2. Silver: parse + flatten
--    - Every value is wrapped in an array (e.g. ["ACTIVE"]), so [0] extracts the value
--    - "Coverence" and "Sub" are nested arrays, so they need two LATERAL FLATTENs
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE silver.coverage AS
SELECT
    raw_data:Status[0]::VARCHAR          AS status,
    sub.value:Id[0]::VARCHAR             AS coverage_id,
    sub.value:Type[0]::VARCHAR           AS coverage_type,
    sub.value:Status[0]::VARCHAR         AS coverage_status,
    sub.value:Source[0]::VARCHAR         AS source,
    sub.value:StartDate[0]::DATE         AS start_date,
    sub.value:EndDate[0]::DATE           AS end_date,
    load_time
FROM bronze.raw_json,
    LATERAL FLATTEN(input => raw_data:Coverence) cov,   -- level 1: Coverence array
    LATERAL FLATTEN(input => cov.value:Sub)      sub;   -- level 2: Sub array


-- ---------------------------------------------------------------------
-- 3. Verify
-- Expected:
-- STATUS | COVERAGE_ID | COVERAGE_TYPE | COVERAGE_STATUS | SOURCE | START_DATE | END_DATE
-- ACTIVE | CovId1      | CovType1      | ACTIVE          | Test   | 2019-06-22 | 2020-06-22
-- ---------------------------------------------------------------------
SELECT * FROM silver.coverage;
