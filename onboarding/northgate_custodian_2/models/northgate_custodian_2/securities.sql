-- depends_on: {{ ref('accounts') }}
{{ config(
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['ISIN', 'SOURCE_NAME'],
    incremental_predicates=["DBT_INTERNAL_DEST.SOURCE_NAME = '" ~ var('source_name') ~ "'"],
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none)
) }}

-- SECURITIES: one row per security, key ISIN (owner decision 1: ISIN wins). Feed: securities.
WITH securities_raw AS (
    SELECT security_id, isin, cusip, security_name, issuer_name, asset_class, country, price_ccy,
           as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'securities_raw') }}
),
ranked AS (
    SELECT r.*,
           REGEXP_SUBSTR(r._source_file, '[^/]+$') AS file_name,
           TO_DATE(REGEXP_SUBSTR(REGEXP_SUBSTR(r._source_file, '[^/]+$'), '[0-9]{4}-[0-9]{2}-[0-9]{2}'), 'YYYY-MM-DD') AS file_date
    FROM securities_raw r
),
latest AS (
    SELECT * FROM ranked
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(isin)) ORDER BY file_date DESC, _loaded_at::TIMESTAMP_TZ DESC) = 1
)
SELECT
    UPPER(TRIM(isin))                             ::VARCHAR(12)   AS ISIN,                -- [High] key; owner decision 1
    TRIM(security_id)                             ::VARCHAR(20)   AS SECURITY_ID,         -- [High] custodian's own id
    UPPER(TRIM(cusip))                            ::VARCHAR(9)    AS CUSIP,               -- [High] kept as sent, flagged below
    (COUNT(DISTINCT UPPER(TRIM(isin))) OVER (PARTITION BY UPPER(TRIM(cusip))) > 1)
                                                                  AS CUSIP_REVIEW_FLAG,   -- [High] owner decision 1: flag a CUSIP shared by several ISINs
    security_name                                 ::VARCHAR(200)  AS SECURITY_NAME,       -- [High] copied as sent
    issuer_name                                   ::VARCHAR(200)  AS ISSUER_NAME,         -- [High] copied as sent
    UPPER(TRIM(asset_class))                      ::VARCHAR(30)   AS ASSET_CLASS,         -- [High] single spelling per value
    UPPER(TRIM(country))                          ::VARCHAR(2)    AS COUNTRY,             -- [High] ISO 3166 alpha-2, single spelling
    UPPER(TRIM(price_ccy))                        ::VARCHAR(3)    AS PRICE_CCY,           -- [High] ISO 4217, single spelling
    TO_DATE(TRIM(as_of_date), 'YYYY-MM-DD')                       AS AS_OF_DATE,          -- [High]
    TO_TIMESTAMP_TZ(TRIM(exported_at))                            AS EXPORTED_AT,         -- [High] carries Z
    'northgate_custodian_2'                       ::VARCHAR(50)   AS SOURCE_NAME,         -- [High] kickoff
    file_name                                     ::VARCHAR(255)  AS SOURCE_FILE,         -- [High]
    _loaded_at::TIMESTAMP_TZ                                      AS LOADED_AT            -- [High]
FROM latest
