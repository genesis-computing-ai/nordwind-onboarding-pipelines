-- depends_on: {{ ref('accounts') }}
{{ config(
    alias='POSITIONS',
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['ACCOUNT_ID', 'ISIN'],
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none)
) }}

-- Mapping: brightriver_positions feed (+ securities feed for the shared-CUSIP flag)
--   -> POSITIONS (mapping_POSITIONS.sql, approved at cf10bcab).
-- One row per account holding of one security (key ACCOUNT_ID, ISIN). See MAPPING_SPECIFICATION.md.
WITH brightriver_positions_raw AS (
    SELECT account_id, security_id, isin, cusip, quantity, price, price_ccy, fx_rate_to_usd,
           market_value_usd, as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'brightriver_positions_raw') }}
),
brightriver_securities_raw AS (
    SELECT security_id, isin, cusip, security_name, issuer_name, asset_class, country, price_ccy,
           as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'brightriver_securities_raw') }}
),
security_flags AS (
    -- the same rule SECURITIES uses: newest row per ISIN, then CUSIP shared by more than one ISIN
    SELECT UPPER(TRIM(isin)) AS isin_key,
           (COUNT(*) OVER (PARTITION BY UPPER(TRIM(cusip))) > 1) AS cusip_shared
    FROM brightriver_securities_raw
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY UPPER(TRIM(isin))
        ORDER BY TO_DATE(REGEXP_SUBSTR(SPLIT_PART(_source_file, '/', -1), '[0-9]{4}-[0-9]{2}-[0-9]{2}')) DESC,
                 _loaded_at::timestamp_tz DESC) = 1
),
latest AS (
    SELECT r.*,
           SPLIT_PART(_source_file, '/', -1) AS file_name
    FROM brightriver_positions_raw r
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY UPPER(TRIM(account_id)), UPPER(TRIM(isin))
        ORDER BY TO_DATE(REGEXP_SUBSTR(SPLIT_PART(_source_file, '/', -1), '[0-9]{4}-[0-9]{2}-[0-9]{2}')) DESC,
                 _loaded_at::timestamp_tz DESC) = 1
)
SELECT
    UPPER(TRIM(p.account_id))::VARCHAR           AS ACCOUNT_ID,         -- [High] trim: spaces on 304 rows; refers to ACCOUNTS
    UPPER(TRIM(p.isin))::VARCHAR                 AS ISIN,               -- [High] refers to SECURITIES (OWNER_DECISIONS 1)
    TRIM(p.security_id)::VARCHAR                 AS SECURITY_ID,        -- [High] copied; agrees with SECURITIES on every row
    UPPER(TRIM(p.cusip))::VARCHAR                AS CUSIP,              -- [High] loaded as sent
    f.cusip_shared::BOOLEAN                      AS CUSIP_SHARED_FLAG,  -- [High] OWNER_DECISIONS 1: same flag carried on its positions
    TO_NUMBER(TRIM(p.quantity), 38, 6)           AS QUANTITY,           -- [High] 0 cast failures, max 3 decimals
    TO_NUMBER(TRIM(p.price), 38, 6)              AS PRICE,              -- [High] 0 cast failures, max 4 decimals
    TRIM(p.price_ccy)::VARCHAR(3)                AS PRICE_CCY,          -- [High] ISO currency copied
    TO_NUMBER(TRIM(p.fx_rate_to_usd), 38, 6)     AS FX_RATE_TO_USD,     -- [High] one rate per currency
    TO_NUMBER(REPLACE(REPLACE(TRIM(p.market_value_usd), '$', ''), ',', ''), 38, 2)
                                                 AS MARKET_VALUE_USD,   -- [High] $ and thousands commas removed on 1,545 rows; equals quantity*price*fx to the cent on 38,614/38,614
    TO_DATE(TRIM(p.as_of_date))                  AS AS_OF_DATE,         -- [High] ISO date
    TO_TIMESTAMP_TZ(TRIM(p.exported_at))         AS EXPORTED_AT,        -- [High] zone Z on every row
    'northgate_custodian'::VARCHAR               AS SOURCE_NAME,        -- [High] kickoff source_name
    p.file_name::VARCHAR                         AS SOURCE_FILE,        -- [High] file name after its last /
    p._loaded_at::timestamp_tz                   AS LOADED_AT           -- [High] load time
FROM latest p
LEFT JOIN security_flags f
  ON f.isin_key = UPPER(TRIM(p.isin))
