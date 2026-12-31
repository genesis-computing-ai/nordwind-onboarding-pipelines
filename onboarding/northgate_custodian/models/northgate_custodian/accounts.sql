{{ config(
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['ACCOUNT_ID'],
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none),
    pre_hook=[
        "create schema if not exists {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_ACCOUNTS_RAW (account_id varchar, client_account_ref varchar, account_name varchar, account_type varchar, base_ccy varchar, open_date varchar, advisor_code varchar, status varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_ACCOUNTS_RAW (account_id, client_account_ref, account_name, account_type, base_ccy, open_date, advisor_code, status, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['brightriver_accounts_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}",
        "create schema if not exists {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_SECURITIES_RAW (security_id varchar, isin varchar, cusip varchar, security_name varchar, issuer_name varchar, asset_class varchar, country varchar, price_ccy varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_SECURITIES_RAW (security_id, isin, cusip, security_name, issuer_name, asset_class, country, price_ccy, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['brightriver_securities_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}",
        "create schema if not exists {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_POSITIONS_RAW (account_id varchar, security_id varchar, isin varchar, cusip varchar, quantity varchar, price varchar, price_ccy varchar, fx_rate_to_usd varchar, market_value_usd varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_POSITIONS_RAW (account_id, security_id, isin, cusip, quantity, price, price_ccy, fx_rate_to_usd, market_value_usd, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['brightriver_positions_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}"
    ]
) }}
-- Target: NORTHGATE_CUSTODIAN.ACCOUNTS (one row per custody account; key ACCOUNT_ID)
-- The committed mapping_ACCOUNTS.sql, its CTE body reading the bronze table.
WITH brightriver_accounts_raw AS (
    SELECT account_id, client_account_ref, account_name, account_type, base_ccy, open_date,
           advisor_code, status, as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'brightriver_accounts_raw') }}
)
SELECT
    UPPER(TRIM(account_id))::VARCHAR                     AS ACCOUNT_ID,          -- [Medium] ASSUMPTION A2: identifier stored trimmed, upper case
    TRIM(client_account_ref)::VARCHAR                    AS CLIENT_ACCOUNT_REF,  -- [High] custodian.json: Northgate account number
    TRIM(account_name)::VARCHAR                          AS ACCOUNT_NAME,        -- [High] copied, letters as sent
    UPPER(TRIM(account_type))::VARCHAR                   AS ACCOUNT_TYPE,        -- [Medium] ASSUMPTION A3: one code in several spellings
    UPPER(TRIM(base_ccy))::VARCHAR                       AS BASE_CCY,            -- [Medium] ASSUMPTION A4: one code in two spellings
    TO_DATE(TRIM(open_date), 'YYYY-MM-DD')               AS OPEN_DATE,           -- [High] all 1,240 parse as YYYY-MM-DD
    UPPER(TRIM(advisor_code))::VARCHAR                   AS ADVISOR_CODE,        -- [High] single spelling
    UPPER(TRIM(status))::VARCHAR                         AS ACCOUNT_STATUS,      -- [High] single spelling (OPEN)
    TO_DATE(TRIM(as_of_date), 'YYYY-MM-DD')              AS AS_OF_DATE,          -- [High]
    TRIM(exported_at)::TIMESTAMP_TZ                      AS EXPORTED_AT,         -- [High] sent with zone Z
    'northgate_custodian'::VARCHAR                       AS SOURCE_NAME,         -- [High] kickoff source_name
    REGEXP_SUBSTR(_source_file, '[^/]+$')::VARCHAR       AS SOURCE_FILE,         -- [High] file name after last /
    _loaded_at::TIMESTAMP_TZ                             AS LOADED_AT            -- [High] load time
FROM brightriver_accounts_raw
-- A1 grain: one row per ACCOUNT_ID, from the newest file by the date in its name
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY UPPER(TRIM(account_id))
    ORDER BY TO_DATE(REGEXP_SUBSTR(_source_file, '[0-9]{4}-[0-9]{2}-[0-9]{2}')) DESC,
             TRIM(exported_at)::TIMESTAMP_TZ DESC, _loaded_at::TIMESTAMP_TZ DESC) = 1
