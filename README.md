# Snowflake Nested JSON Flatten Demo
 
A small, focused demo of how to **load deeply nested JSON into Snowflake properly**. The raw JSON is landed as `VARIANT` in a **Bronze** table, then parsed and unnested with **two levels of `LATERAL FLATTEN`** into a typed **Silver** table.
 
This is a common data engineering interview question: *"Load this JSON data into a Snowflake table properly."*
 
---
 
## The Challenge
 
```json
{
  "Status": ["ACTIVE"],
  "Coverence": [
    {
      "Sub": [
        {
          "EndDate":   ["2020-06-22"],
          "Source":    ["Test"],
          "Id":        ["CovId1"],
          "Type":      ["CovType1"],
          "StartDate": ["2019-06-22"],
          "Status":    ["ACTIVE"]
        }
      ]
    }
  ]
}
```
 
Two things make this JSON tricky:
1. **Every scalar value is wrapped in an array**, for example `"Status": ["ACTIVE"]` instead of `"Status": "ACTIVE"`.
2. **Arrays are nested inside arrays**: `Coverence[]` contains `Sub[]`, and the actual coverage records sit inside `Sub[]`.
 
> The field name `Coverence` is kept as spelled in the source data.
 
---
 
## Approach
 
```mermaid
flowchart LR
    A[demo.json] -->|PARSE_JSON / COPY INTO| B[(bronze.raw_json<br/>VARIANT)]
    B -->|colon notation + 0 index<br/>2x LATERAL FLATTEN| C[(silver.coverage<br/>typed columns)]
```
 
| Layer | Table | Purpose |
|---|---|---|
| **Bronze** | `bronze.raw_json` | Stores the raw JSON as-is in a `VARIANT` column, plus a `load_time` audit column. This keeps the source intact for reprocessing. |
| **Silver** | `silver.coverage` | One row per coverage record, with clean, typed columns (`VARCHAR` and `DATE`). |
 
---
 
## Key Techniques
 
**1. `VARIANT` to store semi-structured data**
```sql
CREATE OR REPLACE TABLE bronze.raw_json (
    raw_data  VARIANT,
    load_time TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);
```
 
**2. Colon notation with `[0]` to unwrap single-element arrays**
```sql
raw_data:Status        -- ["ACTIVE"]  -> still an array
raw_data:Status[0]     -- "ACTIVE"    -> the value you want
raw_data:Status[0]::VARCHAR           -> typed value
```
 
**3. Two levels of `LATERAL FLATTEN` for nested arrays**
```sql
FROM bronze.raw_json,
    LATERAL FLATTEN(input => raw_data:Coverence) cov,   -- level 1: Coverence array
    LATERAL FLATTEN(input => cov.value:Sub)      sub    -- level 2: Sub array
```
Each `FLATTEN` turns an array into one row per element. The second `FLATTEN` reads from the first one's output (`cov.value`), so every `Sub` record becomes its own row and keeps its parent's fields.
 
**4. Casting to proper types**
```sql
sub.value:StartDate[0]::DATE AS start_date
```
 
---
 
## Result
 
| STATUS | COVERAGE_ID | COVERAGE_TYPE | COVERAGE_STATUS | SOURCE | START_DATE | END_DATE |
|---|---|---|---|---|---|---|
| ACTIVE | CovId1 | CovType1 | ACTIVE | Test | 2019-06-22 | 2020-06-22 |
 
---
 
## Repository Structure
 
```
.
├── demo.json                 # sample nested JSON
└── load_nested_json.sql      # full script: setup → bronze → silver → verify
```
 
---
 
## How to Run
 
1. Open a Snowflake worksheet and run `load_nested_json.sql` from top to bottom. It:
   - creates `json_demo_db` with the `bronze` and `silver` schemas;
   - loads the JSON into `bronze.raw_json`;
   - builds `silver.coverage`;
   - prints the result.
2. **To load from the file instead of inline JSON**, use *Option B* in the script:
   ```sql
   CREATE OR REPLACE FILE FORMAT bronze.json_format TYPE = JSON;
   CREATE OR REPLACE STAGE bronze.json_stage FILE_FORMAT = bronze.json_format;
   -- In SnowSQL:
   PUT file://demo.json @bronze.json_stage;
   COPY INTO bronze.raw_json (raw_data)
   FROM (SELECT $1 FROM @bronze.json_stage/demo.json)
   FILE_FORMAT = (FORMAT_NAME = 'bronze.json_format');
   ```
 
> Note: `PARSE_JSON` has to be used in `INSERT ... SELECT`. It isn't allowed inside `INSERT ... VALUES`.
 
---
 
## Interview Summary
 
> "I'd land the raw JSON into a Bronze table as `VARIANT`, then parse it in Silver using Snowflake's colon notation to navigate nested fields. Since each value is wrapped in an array, I use bracket notation (`[0]`) to extract the first element. For the nested `Coverence` and `Sub` arrays, I apply two levels of `LATERAL FLATTEN` to unnest them into a flat, queryable structure, and cast each field to its proper type."
 
---
 
## Possible Extensions
- Use `FLATTEN(..., OUTER => TRUE)` to keep parent rows whose `Sub` array is empty
- Handle multi-element arrays by flattening the value arrays too, instead of always taking `[0]`
- Automate ingestion with **Snowpipe**, and incremental Bronze → Silver loads with **Streams + Tasks**
- Add data quality checks, for example `END_DATE >= START_DATE`
 
---
 
## Tech Stack
**Snowflake** · **SQL** · `VARIANT` · `PARSE_JSON` · `LATERAL FLATTEN` · Stages / `COPY INTO`
 
