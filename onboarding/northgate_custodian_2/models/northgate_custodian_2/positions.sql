-- depends_on: {{ ref('accounts') }}
{{ config(
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['ACCOUNT_ID', 'ISIN', 'SOURCE_NAME'],
    incremental_predicates=["DBT_INTERNAL_DEST.SOURCE_NAME = '" ~ var('source_name') ~ "'"],
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none)
) }}

-- POSITIONS: one row per account and security held, key (ACCOUNT_ID, ISIN). Feed: positions.
WITH positions_raw AS (
    SELECT account_id, security_id, isin, cusip, quantity, price, price_ccy, fx_rate_to_usd,
           market_value_usd, as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'positions_raw') }}
),
ranked AS (
    SELECT r.*,
           REGEXP_SUBSTR(r._source_file, '[^/]+$') AS file_name,
           TO_DATE(REGEXP_SUBSTR(REGEXP_SUBSTR(r._source_file, '[^/]+$'), '[0-9]{4}-[0-9]{2}-[0-9]{2}'), 'YYYY-MM-DD') AS file_date
    FROM positions_raw r
),
latest AS (
    SELECT * FROM ranked
    QUALIFY ROW_NUMBER() OVER (PARTITION BY TRIM(account_id), UPPER(TRIM(isin)) ORDER BY file_date DESC, _loaded_at::TIMESTAMP_TZ DESC) = 1
)
SELECT
    TRIM(account_id)                              ::VARCHAR(20)   AS ACCOUNT_ID,          -- [High] key part; refers to ACCOUNTS; trimmed (304 rows carry spaces)
    UPPER(TRIM(isin))                             ::VARCHAR(12)   AS ISIN,                -- [High] key part; refers to SECURITIES; owner decision 1
    TRIM(security_id)                             ::VARCHAR(20)   AS SECURITY_ID,         -- [High] agrees with SECURITIES on all 38614 rows
    UPPER(TRIM(cusip))                            ::VARCHAR(9)    AS CUSIP,               -- [High] kept as sent, flagged below
    (COUNT(DISTINCT UPPER(TRIM(isin))) OVER (PARTITION BY UPPER(TRIM(cusip))) > 1)
                                                                  AS CUSIP_REVIEW_FLAG,   -- [High] owner decision 1
    TO_NUMBER(TRIM(quantity), 38, 6)                              AS QUANTITY,            -- [High] max 3 decimals, 0 cast failures
    TO_NUMBER(TRIM(price), 38, 6)                                 AS PRICE,               -- [High] max 4 decimals, 0 cast failures
    UPPER(TRIM(price_ccy))                        ::VARCHAR(3)    AS PRICE_CCY,           -- [High] single spelling
    TO_NUMBER(TRIM(fx_rate_to_usd), 18, 6)                        AS FX_RATE_TO_USD,      -- [High]
    TO_NUMBER(REPLACE(REPLACE(TRIM(market_value_usd), '$', ''), ',', ''), 38, 2)
                                                                  AS MARKET_VALUE_USD,    -- [Medium] ASSUMPTION A4: '$' and thousands commas removed
    TO_DATE(TRIM(as_of_date), 'YYYY-MM-DD')                       AS AS_OF_DATE,          -- [High]
    TO_TIMESTAMP_TZ(TRIM(exported_at))                            AS EXPORTED_AT,         -- [High] carries Z
    'northgate_custodian_2'                       ::VARCHAR(50)   AS SOURCE_NAME,         -- [High]
    file_name                                     ::VARCHAR(255)  AS SOURCE_FILE,         -- [High]
    _loaded_at::TIMESTAMP_TZ                                      AS LOADED_AT            -- [High]
FROM latest
