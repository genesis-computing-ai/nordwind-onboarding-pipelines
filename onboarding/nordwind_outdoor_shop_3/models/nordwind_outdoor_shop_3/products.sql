-- depends_on: {{ ref('customers') }}
{{ config(
    alias='PRODUCTS',
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['SOURCE_NAME', 'SKU'],
    incremental_predicates=["DBT_INTERNAL_DEST.SOURCE_NAME = 'nordwind_outdoor_shop_3'"],
    full_refresh=(false if target.name == 'prod' else none),
    on_schema_change='fail'
) }}

-- Mapping: articles feed -> PRODUCTS (mapping_PRODUCTS.sql, approved by the owner), its articles_raw CTE reading bronze.
-- Grain (dictionary s.2 keys; file order ASSUMPTION A1): one row per SOURCE_NAME, SKU; the row from the newest file by the date in its name.
WITH articles_raw AS (
    SELECT ARTICLE, NAME, CATEGORY, PRICE, CUR, ACTIVE, EXPORTED_AT, _SOURCE_FILE, _LOADED_AT
    FROM {{ source('bronze', 'articles_raw') }}
),
ranked AS (
    SELECT r.*,
           REGEXP_SUBSTR(_SOURCE_FILE, '[^/]+$') AS file_name,
           TRY_TO_DATE(REGEXP_SUBSTR(REGEXP_SUBSTR(_SOURCE_FILE, '[^/]+$'), '\\d{4}-\\d{2}-\\d{2}'), 'YYYY-MM-DD') AS file_date,
           _LOADED_AT::TIMESTAMP_TZ AS loaded_at_tz
    FROM articles_raw r
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(ARTICLE))
                               ORDER BY file_date DESC NULLS LAST, loaded_at_tz DESC, file_name DESC) = 1
)
SELECT
    CAST('nordwind_outdoor_shop_3' AS VARCHAR(64)) AS SOURCE_NAME,
    CAST(UPPER(TRIM(ARTICLE)) AS VARCHAR(64)) AS SKU,
    CAST(TRIM(NAME) AS VARCHAR(200)) AS PRODUCT_NAME,
    CAST(CASE UPPER(TRIM(CATEGORY))
            WHEN 'TENTS' THEN 'TENTS' WHEN 'TARPS' THEN 'TENTS'
            WHEN 'SLEEPING BAGS' THEN 'SLEEPING' WHEN 'SLEEPING PADS' THEN 'SLEEPING'
            WHEN 'LIGHTING' THEN 'LIGHTING'
            WHEN 'CAMP KITCHEN' THEN 'COOKING' WHEN 'COOKING' THEN 'COOKING'
            WHEN 'HYDRATION' THEN 'HYDRATION'
            WHEN 'PADDLING' THEN 'WATER_SPORTS' WHEN 'WATER SPORTS' THEN 'WATER_SPORTS'
            WHEN 'PACKS' THEN 'BAGS' WHEN 'BAGS' THEN 'BAGS'
            WHEN 'APPAREL' THEN 'CLOTHING' WHEN 'CLOTHING' THEN 'CLOTHING'
            WHEN 'FOOTWEAR' THEN 'FOOTWEAR'
            WHEN 'GEAR' THEN 'EQUIPMENT' WHEN 'EQUIPMENT' THEN 'EQUIPMENT'
         END AS VARCHAR(16)) AS CATEGORY,
    CAST(TRY_TO_NUMBER(REPLACE(REPLACE(TRIM(PRICE), '$', ''), ',', ''), 18, 2) AS NUMBER(18,2)) AS LIST_PRICE,
    CAST(UPPER(TRIM(CUR)) AS VARCHAR(3)) AS CURRENCY_CODE,
    CASE WHEN LOWER(TRIM(ACTIVE)) IN ('yes', 'y', 'true', '1') THEN TRUE
         WHEN LOWER(TRIM(ACTIVE)) IN ('no', 'n', 'false', '0') THEN FALSE
    END AS IS_ACTIVE,
    CAST(file_name AS VARCHAR(255)) AS SOURCE_FILE,
    CAST(CONVERT_TIMEZONE('UTC', loaded_at_tz) AS TIMESTAMP_NTZ) AS LOADED_AT_UTC
FROM ranked
