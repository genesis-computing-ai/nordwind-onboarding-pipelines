-- depends_on: {{ ref('customers') }}
{{ config(
    alias='ORDER_LINE',
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['SOURCE_NAME', 'ORDER_ID', 'LINE_NUMBER'],
    incremental_predicates=["DBT_INTERNAL_DEST.SOURCE_NAME = 'nordwind_outdoor_shop_3'"],
    full_refresh=(false if target.name == 'prod' else none),
    on_schema_change='fail'
) }}

-- Mapping: orders feed -> ORDER_LINE (mapping_ORDER_LINE.sql, approved by the owner), its orders_raw CTE reading bronze.
-- Grain (dictionary s.2 keys; file order ASSUMPTION A1): one row per SOURCE_NAME, ORDER_ID, LINE_NUMBER; the row from the newest file by the date in its name.
WITH orders_raw AS (
    SELECT ORDER_NO, POS, CREATED, CUSTOMER, ARTICLE, QTY, PRICE, DISCOUNT, CUR, STATUS, SHIP_TO, EXPORTED_AT, _SOURCE_FILE, _LOADED_AT
    FROM {{ source('bronze', 'orders_raw') }}
),
ranked AS (
    SELECT r.*,
           REGEXP_SUBSTR(_SOURCE_FILE, '[^/]+$') AS file_name,
           TRY_TO_DATE(REGEXP_SUBSTR(REGEXP_SUBSTR(_SOURCE_FILE, '[^/]+$'), '\\d{4}-\\d{2}-\\d{2}'), 'YYYY-MM-DD') AS file_date,
           _LOADED_AT::TIMESTAMP_TZ AS loaded_at_tz,
           CAST(TRY_TO_NUMBER(TRIM(QTY), 9, 0) AS NUMBER(9,0)) AS qty_n,
           CAST(TRY_TO_NUMBER(REPLACE(REPLACE(TRIM(PRICE), '$', ''), ',', ''), 18, 2) AS NUMBER(18,2)) AS price_n,
           CAST(IFF(NULLIF(TRIM(DISCOUNT), '') IS NULL, 0,
                    TRY_TO_NUMBER(REPLACE(REPLACE(TRIM(DISCOUNT), '%', ''), ' ', ''), 5, 2)) AS NUMBER(5,2)) AS disc_n
    FROM orders_raw r
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(ORDER_NO)), TRY_TO_NUMBER(TRIM(POS))
                               ORDER BY file_date DESC NULLS LAST, loaded_at_tz DESC, file_name DESC) = 1
)
SELECT
    CAST('nordwind_outdoor_shop_3' AS VARCHAR(64)) AS SOURCE_NAME,
    CAST(UPPER(TRIM(ORDER_NO)) AS VARCHAR(64)) AS ORDER_ID,
    CAST(TRY_TO_NUMBER(TRIM(POS), 9, 0) AS NUMBER(9,0)) AS LINE_NUMBER,
    CAST(UPPER(TRIM(ARTICLE)) AS VARCHAR(64)) AS SKU,
    qty_n AS QUANTITY,
    price_n AS UNIT_PRICE,
    disc_n AS DISCOUNT_PCT,
    CAST(ROUND(qty_n * price_n * (1 - disc_n / 100), 2) AS NUMBER(18,2)) AS NET_AMOUNT,
    CAST(CASE LOWER(TRIM(STATUS))
            WHEN 'placed' THEN 'PLACED' WHEN 'new' THEN 'PLACED' WHEN 'open' THEN 'PLACED' WHEN 'ordered' THEN 'PLACED'
            WHEN 'shipped' THEN 'SHIPPED' WHEN 'sent' THEN 'SHIPPED' WHEN 'dispatched' THEN 'SHIPPED'
            WHEN 'cancelled' THEN 'CANCELLED' WHEN 'canceled' THEN 'CANCELLED' WHEN 'void' THEN 'CANCELLED'
            WHEN 'returned' THEN 'RETURNED' WHEN 'refunded' THEN 'RETURNED'
         END AS VARCHAR(16)) AS LINE_STATUS,
    CAST(file_name AS VARCHAR(255)) AS SOURCE_FILE,
    CAST(CONVERT_TIMEZONE('UTC', loaded_at_tz) AS TIMESTAMP_NTZ) AS LOADED_AT_UTC
FROM ranked
