-- depends_on: {{ ref('accounts') }}
{{ config(
    alias='SECURITIES',
    materialized='incremental',
    incremental_strategy='merge',
    unique_key='ISIN',
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none)
) }}

-- Mapping: brightriver_securities feed -> SECURITIES (mapping_SECURITIES.sql, approved at cf10bcab).
-- One row per security, identified by ISIN (OWNER_DECISIONS 1). See MAPPING_SPECIFICATION.md.
WITH brightriver_securities_raw AS (
    SELECT security_id, isin, cusip, security_name, issuer_name, asset_class, country, price_ccy,
           as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'brightriver_securities_raw') }}
),
latest AS (
    SELECT r.*,
           SPLIT_PART(_source_file, '/', -1) AS file_name
    FROM brightriver_securities_raw r
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY UPPER(TRIM(isin))
        ORDER BY TO_DATE(REGEXP_SUBSTR(SPLIT_PART(_source_file, '/', -1), '[0-9]{4}-[0-9]{2}-[0-9]{2}')) DESC,
                 _loaded_at::timestamp_tz DESC) = 1
)
SELECT
    UPPER(TRIM(isin))::VARCHAR                   AS ISIN,               -- [High] key; OWNER_DECISIONS 1: ISIN wins; unique 4,200/4,200
    TRIM(security_id)::VARCHAR                   AS SECURITY_ID,        -- [High] copied; unique 4,200/4,200
    UPPER(TRIM(cusip))::VARCHAR                  AS CUSIP,              -- [High] loaded as sent (OWNER_DECISIONS 1)
    (COUNT(*) OVER (PARTITION BY UPPER(TRIM(cusip))) > 1)::BOOLEAN
                                                 AS CUSIP_SHARED_FLAG,  -- [High] OWNER_DECISIONS 1: flag the CUSIP for review
    TRIM(security_name)::VARCHAR                 AS SECURITY_NAME,      -- [High] copied
    TRIM(issuer_name)::VARCHAR                   AS ISSUER_NAME,        -- [High] copied
    TRIM(asset_class)::VARCHAR                   AS ASSET_CLASS,        -- [High] code copied unchanged
    TRIM(country)::VARCHAR(2)                    AS COUNTRY,            -- [High] ISO country code copied
    TRIM(price_ccy)::VARCHAR(3)                  AS PRICE_CCY,          -- [High] ISO currency copied
    TO_DATE(TRIM(as_of_date))                    AS AS_OF_DATE,         -- [High] ISO date
    TO_TIMESTAMP_TZ(TRIM(exported_at))           AS EXPORTED_AT,        -- [High] zone Z on every row
    'northgate_custodian'::VARCHAR               AS SOURCE_NAME,        -- [High] kickoff source_name
    file_name::VARCHAR                           AS SOURCE_FILE,        -- [High] file name after its last /
    _loaded_at::timestamp_tz                     AS LOADED_AT           -- [High] load time
FROM latest
