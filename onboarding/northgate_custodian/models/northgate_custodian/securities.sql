-- depends_on: {{ ref('accounts') }}
{{ config(
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['ISIN'],
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none)
) }}
-- Target: NORTHGATE_CUSTODIAN.SECURITIES (one row per security; key ISIN)
-- The committed mapping_SECURITIES.sql, its CTE body reading the bronze table.
WITH brightriver_securities_raw AS (
    SELECT security_id, isin, cusip, security_name, issuer_name, asset_class, country, price_ccy,
           as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'brightriver_securities_raw') }}
),
latest AS (
    SELECT *
    FROM brightriver_securities_raw
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY UPPER(TRIM(isin))
        ORDER BY TO_DATE(REGEXP_SUBSTR(_source_file, '[0-9]{4}-[0-9]{2}-[0-9]{2}')) DESC,
                 TRIM(exported_at)::TIMESTAMP_TZ DESC, _loaded_at::TIMESTAMP_TZ DESC) = 1
)
SELECT
    UPPER(TRIM(isin))::VARCHAR                           AS ISIN,               -- [High] owner Q0: ISIN wins (key)
    UPPER(TRIM(security_id))::VARCHAR                    AS SECURITY_ID,        -- [High] single case
    UPPER(TRIM(cusip))::VARCHAR                          AS CUSIP,              -- [High] copied; see CUSIP_REVIEW_FLAG
    COUNT(*) OVER (PARTITION BY UPPER(TRIM(cusip))) > 1  AS CUSIP_REVIEW_FLAG,  -- [High] owner Q0: flag the CUSIP for review when it sits beside more than one ISIN
    TRIM(security_name)::VARCHAR                         AS SECURITY_NAME,      -- [High]
    TRIM(issuer_name)::VARCHAR                           AS ISSUER_NAME,        -- [High]
    UPPER(TRIM(asset_class))::VARCHAR                    AS ASSET_CLASS,        -- [High] single spelling
    UPPER(TRIM(country))::VARCHAR                        AS COUNTRY,            -- [High] single spelling
    UPPER(TRIM(price_ccy))::VARCHAR                      AS PRICE_CCY,          -- [High] single spelling
    TO_DATE(TRIM(as_of_date), 'YYYY-MM-DD')              AS AS_OF_DATE,         -- [High]
    TRIM(exported_at)::TIMESTAMP_TZ                      AS EXPORTED_AT,        -- [High] sent with zone Z
    'northgate_custodian'::VARCHAR                       AS SOURCE_NAME,        -- [High]
    REGEXP_SUBSTR(_source_file, '[^/]+$')::VARCHAR       AS SOURCE_FILE,        -- [High]
    _loaded_at::TIMESTAMP_TZ                             AS LOADED_AT           -- [High]
FROM latest
