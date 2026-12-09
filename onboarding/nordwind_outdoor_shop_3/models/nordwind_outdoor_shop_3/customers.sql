{{ config(
    alias='CUSTOMERS',
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['SOURCE_NAME', 'CUSTOMER_ID'],
    incremental_predicates=["DBT_INTERNAL_DEST.SOURCE_NAME = 'nordwind_outdoor_shop_3'"],
    full_refresh=(false if target.name == 'prod' else none),
    on_schema_change='fail',
    pre_hook=[
        "create schema if not exists {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE.CUSTOMERS_RAW (CUSTOMER varchar, REGISTERED varchar, TYPE varchar, CITY varchar, COUNTRY varchar, NEWSLETTER varchar, EXPORTED_AT varchar, _SOURCE_FILE varchar, _FILE_ROW_NUMBER number, _LOADED_AT timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE.CUSTOMERS_RAW (CUSTOMER, REGISTERED, TYPE, CITY, COUNTRY, NEWSLETTER, EXPORTED_AT, _SOURCE_FILE, _FILE_ROW_NUMBER) from (select $1, $2, $3, $4, $5, $6, $7, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['customers_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}",
        "create schema if not exists {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE.ARTICLES_RAW (ARTICLE varchar, NAME varchar, CATEGORY varchar, PRICE varchar, CUR varchar, ACTIVE varchar, EXPORTED_AT varchar, _SOURCE_FILE varchar, _FILE_ROW_NUMBER number, _LOADED_AT timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE.ARTICLES_RAW (ARTICLE, NAME, CATEGORY, PRICE, CUR, ACTIVE, EXPORTED_AT, _SOURCE_FILE, _FILE_ROW_NUMBER) from (select $1, $2, $3, $4, $5, $6, $7, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['articles_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}",
        "create schema if not exists {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE.ORDERS_RAW (ORDER_NO varchar, POS varchar, CREATED varchar, CUSTOMER varchar, ARTICLE varchar, QTY varchar, PRICE varchar, DISCOUNT varchar, CUR varchar, STATUS varchar, SHIP_TO varchar, EXPORTED_AT varchar, _SOURCE_FILE varchar, _FILE_ROW_NUMBER number, _LOADED_AT timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORDWIND_OUTDOOR_SHOP_3_BRONZE.ORDERS_RAW (ORDER_NO, POS, CREATED, CUSTOMER, ARTICLE, QTY, PRICE, DISCOUNT, CUR, STATUS, SHIP_TO, EXPORTED_AT, _SOURCE_FILE, _FILE_ROW_NUMBER) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['orders_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}"
    ]
) }}

-- Mapping: customers feed -> CUSTOMERS (mapping_CUSTOMERS.sql, approved by the owner), its customers_raw CTE reading bronze.
-- Grain (dictionary s.2 keys; file order ASSUMPTION A1): one row per SOURCE_NAME, CUSTOMER_ID; the row from the newest file by the date in its name.
WITH customers_raw AS (
    SELECT CUSTOMER, REGISTERED, TYPE, CITY, COUNTRY, NEWSLETTER, EXPORTED_AT, _SOURCE_FILE, _LOADED_AT
    FROM {{ source('bronze', 'customers_raw') }}
),
ranked AS (
    SELECT r.*,
           REGEXP_SUBSTR(_SOURCE_FILE, '[^/]+$') AS file_name,
           TRY_TO_DATE(REGEXP_SUBSTR(REGEXP_SUBSTR(_SOURCE_FILE, '[^/]+$'), '\\d{4}-\\d{2}-\\d{2}'), 'YYYY-MM-DD') AS file_date,
           _LOADED_AT::TIMESTAMP_TZ AS loaded_at_tz
    FROM customers_raw r
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(CUSTOMER))
                               ORDER BY file_date DESC NULLS LAST, loaded_at_tz DESC, file_name DESC) = 1
)
SELECT
    CAST('nordwind_outdoor_shop_3' AS VARCHAR(64)) AS SOURCE_NAME,
    CAST(UPPER(TRIM(CUSTOMER)) AS VARCHAR(64)) AS CUSTOMER_ID,
    CAST(CASE LOWER(TRIM(TYPE))
            WHEN 'personal' THEN 'CONSUMER' WHEN 'individual' THEN 'CONSUMER'
            WHEN 'private' THEN 'CONSUMER' WHEN 'consumer' THEN 'CONSUMER'
            WHEN 'business' THEN 'BUSINESS' WHEN 'company' THEN 'BUSINESS'
         END AS VARCHAR(16)) AS CUSTOMER_TYPE,
    CAST(NULLIF(TRIM(CITY), '') AS VARCHAR(100)) AS CITY,
    CAST(CASE UPPER(TRIM(COUNTRY))
            WHEN 'US' THEN 'US' WHEN 'USA' THEN 'US' WHEN 'UNITED STATES' THEN 'US'
            WHEN 'CA' THEN 'CA' WHEN 'CAN' THEN 'CA' WHEN 'CDN' THEN 'CA' WHEN 'CANADA' THEN 'CA'
            WHEN 'PR' THEN 'PR' WHEN 'PUERTO RICO' THEN 'PR'
         END AS VARCHAR(2)) AS COUNTRY_CODE,
    TRY_TO_DATE(TRIM(REGISTERED), 'MM/DD/YYYY') AS REGISTERED_ON,
    CASE WHEN LOWER(TRIM(NEWSLETTER)) IN ('yes', 'y', 'true', '1') THEN TRUE
         WHEN LOWER(TRIM(NEWSLETTER)) IN ('no', 'n', 'false', '0') THEN FALSE
    END AS NEWSLETTER_OPT_IN,
    CAST(file_name AS VARCHAR(255)) AS SOURCE_FILE,
    CAST(CONVERT_TIMEZONE('UTC', loaded_at_tz) AS TIMESTAMP_NTZ) AS LOADED_AT_UTC
FROM ranked
