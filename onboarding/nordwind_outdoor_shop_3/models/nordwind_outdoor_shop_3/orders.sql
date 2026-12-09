-- depends_on: {{ ref('customers') }}
{{ config(
    alias='ORDERS',
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['SOURCE_NAME', 'ORDER_ID'],
    incremental_predicates=["DBT_INTERNAL_DEST.SOURCE_NAME = 'nordwind_outdoor_shop_3'"],
    full_refresh=(false if target.name == 'prod' else none),
    on_schema_change='fail'
) }}

-- Mapping: orders feed -> ORDERS (mapping_ORDERS.sql, approved by the owner), its orders_raw CTE reading bronze
-- and the owner's time zone read from the project variable source_time_zone.
-- Grain (dictionary s.2 keys; file order ASSUMPTION A1): one row per SOURCE_NAME, ORDER_ID, from the newest file that sent a line of the order
-- (its lowest line number there; ASSUMPTION A2). The feed holds an order once per line.
WITH orders_raw AS (
    SELECT ORDER_NO, POS, CREATED, CUSTOMER, ARTICLE, QTY, PRICE, DISCOUNT, CUR, STATUS, SHIP_TO, EXPORTED_AT, _SOURCE_FILE, _LOADED_AT
    FROM {{ source('bronze', 'orders_raw') }}
),
ranked AS (
    SELECT r.*,
           REGEXP_SUBSTR(_SOURCE_FILE, '[^/]+$') AS file_name,
           TRY_TO_DATE(REGEXP_SUBSTR(REGEXP_SUBSTR(_SOURCE_FILE, '[^/]+$'), '\\d{4}-\\d{2}-\\d{2}'), 'YYYY-MM-DD') AS file_date,
           _LOADED_AT::TIMESTAMP_TZ AS loaded_at_tz,
           TRY_TO_TIMESTAMP_NTZ(TRIM(CREATED), 'YYYY-MM-DD HH24:MI:SS') AS created_local
    FROM orders_raw r
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(ORDER_NO))
                               ORDER BY file_date DESC NULLS LAST, loaded_at_tz DESC, file_name DESC,
                                        TRY_TO_NUMBER(TRIM(POS)) ASC) = 1
)
SELECT
    CAST('nordwind_outdoor_shop_3' AS VARCHAR(64)) AS SOURCE_NAME,
    CAST(UPPER(TRIM(ORDER_NO)) AS VARCHAR(64)) AS ORDER_ID,
    CAST(UPPER(NULLIF(TRIM(CUSTOMER), '')) AS VARCHAR(64)) AS CUSTOMER_ID,
    CAST(CONVERT_TIMEZONE('{{ var("source_time_zone") }}', 'UTC', created_local) AS TIMESTAMP_NTZ) AS ORDERED_AT_UTC,
    CAST(created_local AS DATE) AS ORDER_DATE,
    CAST(UPPER(TRIM(CUR)) AS VARCHAR(3)) AS CURRENCY_CODE,
    CAST(CASE UPPER(TRIM(SHIP_TO))
            WHEN 'US' THEN 'US' WHEN 'USA' THEN 'US' WHEN 'UNITED STATES' THEN 'US'
            WHEN 'CA' THEN 'CA' WHEN 'CAN' THEN 'CA' WHEN 'CDN' THEN 'CA' WHEN 'CANADA' THEN 'CA'
            WHEN 'PR' THEN 'PR' WHEN 'PUERTO RICO' THEN 'PR'
         END AS VARCHAR(2)) AS SHIP_COUNTRY,
    CAST(file_name AS VARCHAR(255)) AS SOURCE_FILE,
    CAST(CONVERT_TIMEZONE('UTC', loaded_at_tz) AS TIMESTAMP_NTZ) AS LOADED_AT_UTC
FROM ranked
