-- depends_on: {{ ref('accounts') }}
{{ config(
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['ACCOUNT_ID', 'ISIN'],
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none)
) }}
-- Target: NORTHGATE_CUSTODIAN.POSITIONS (one row per account holding of a security; key ACCOUNT_ID, ISIN)
-- The committed mapping_POSITIONS.sql, its CTE body reading the bronze table.
WITH brightriver_positions_raw AS (
    SELECT account_id, security_id, isin, cusip, quantity, price, price_ccy, fx_rate_to_usd,
           market_value_usd, as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'brightriver_positions_raw') }}
)
SELECT
    UPPER(TRIM(account_id))::VARCHAR                     AS ACCOUNT_ID,        -- [Medium] ASSUMPTION A2; refers to ACCOUNTS
    UPPER(TRIM(isin))::VARCHAR                           AS ISIN,              -- [High] owner Q0: ISIN wins; refers to SECURITIES
    UPPER(TRIM(security_id))::VARCHAR                    AS SECURITY_ID,       -- [High] as sent by the positions feed
    UPPER(TRIM(cusip))::VARCHAR                          AS CUSIP,             -- [High] as sent by the positions feed
    TO_NUMBER(TRIM(quantity), 38, 6)                     AS QUANTITY,          -- [High] all parse; up to 3 decimals
    TO_NUMBER(TRIM(price), 38, 4)                        AS PRICE,             -- [High] 4 decimals, round-trips
    UPPER(TRIM(price_ccy))::VARCHAR                      AS PRICE_CCY,         -- [High] single spelling
    TO_NUMBER(TRIM(fx_rate_to_usd), 18, 6)               AS FX_RATE_TO_USD,    -- [High] round-trips
    TO_NUMBER(REPLACE(REPLACE(TRIM(market_value_usd), '$', ''), ',', ''), 38, 2) AS MARKET_VALUE_USD, -- [High] 1,545 rows sent with $ and thousands commas; all parse once removed
    TO_DATE(TRIM(as_of_date), 'YYYY-MM-DD')              AS AS_OF_DATE,        -- [High]
    TRIM(exported_at)::TIMESTAMP_TZ                      AS EXPORTED_AT,       -- [High] sent with zone Z
    'northgate_custodian'::VARCHAR                       AS SOURCE_NAME,       -- [High]
    REGEXP_SUBSTR(_source_file, '[^/]+$')::VARCHAR       AS SOURCE_FILE,       -- [High]
    _loaded_at::TIMESTAMP_TZ                             AS LOADED_AT          -- [High]
FROM brightriver_positions_raw
-- A1 grain: one row per (ACCOUNT_ID, ISIN), from the newest file by the date in its name (A5: current holding)
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY UPPER(TRIM(account_id)), UPPER(TRIM(isin))
    ORDER BY TO_DATE(REGEXP_SUBSTR(_source_file, '[0-9]{4}-[0-9]{2}-[0-9]{2}')) DESC,
             TRIM(exported_at)::TIMESTAMP_TZ DESC, _loaded_at::TIMESTAMP_TZ DESC) = 1
