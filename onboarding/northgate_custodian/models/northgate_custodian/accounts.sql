{{ config(
    alias='ACCOUNTS',
    materialized='incremental',
    incremental_strategy='merge',
    unique_key='ACCOUNT_ID',
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none),
    pre_hook=[
        "create schema if not exists {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE",

        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_ACCOUNTS_RAW (account_id varchar, client_account_ref varchar, account_name varchar, account_type varchar, base_ccy varchar, open_date varchar, advisor_code varchar, status varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_ACCOUNTS_RAW (account_id, client_account_ref, account_name, account_type, base_ccy, open_date, advisor_code, status, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['brightriver_accounts_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}",

        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_POSITIONS_RAW (account_id varchar, security_id varchar, isin varchar, cusip varchar, quantity varchar, price varchar, price_ccy varchar, fx_rate_to_usd varchar, market_value_usd varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_POSITIONS_RAW (account_id, security_id, isin, cusip, quantity, price, price_ccy, fx_rate_to_usd, market_value_usd, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['brightriver_positions_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}",

        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_SECURITIES_RAW (security_id varchar, isin varchar, cusip varchar, security_name varchar, issuer_name varchar, asset_class varchar, country varchar, price_ccy varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_SECURITIES_RAW (security_id, isin, cusip, security_name, issuer_name, asset_class, country, price_ccy, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['brightriver_securities_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}"
    ]
) }}

-- Mapping: brightriver_accounts feed -> ACCOUNTS (mapping_ACCOUNTS.sql, approved at cf10bcab).
-- One row per custodian account (key ACCOUNT_ID). See MAPPING_SPECIFICATION.md.
WITH brightriver_accounts_raw AS (
    SELECT account_id, client_account_ref, account_name, account_type, base_ccy, open_date,
           advisor_code, status, as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'brightriver_accounts_raw') }}
),
ranked AS (
    SELECT r.*,
           SPLIT_PART(_source_file, '/', -1) AS file_name,
           TO_DATE(REGEXP_SUBSTR(SPLIT_PART(_source_file, '/', -1), '[0-9]{4}-[0-9]{2}-[0-9]{2}')) AS file_date
    FROM brightriver_accounts_raw r
)
SELECT
    UPPER(TRIM(account_id))::VARCHAR             AS ACCOUNT_ID,          -- [High] trim: spaces on 9 rows; key unique 1,240/1,240
    TRIM(client_account_ref)::VARCHAR            AS CLIENT_ACCOUNT_REF,  -- [High] custodian.json: the Northgate account number
    TRIM(account_name)::VARCHAR                  AS ACCOUNT_NAME,        -- [High] copied
    UPPER(TRIM(account_type))::VARCHAR           AS ACCOUNT_TYPE,        -- [High] OWNER_DECISIONS Q1: read each as its upper-case type
    UPPER(TRIM(base_ccy))::VARCHAR(3)            AS BASE_CCY,            -- [Medium] ASSUMPTION A2: usd on 37 rows read as USD
    TO_DATE(TRIM(open_date))                     AS OPEN_DATE,           -- [High] ISO date, 0 cast failures
    TRIM(advisor_code)::VARCHAR                  AS ADVISOR_CODE,        -- [High] copied
    TRIM(status)::VARCHAR                        AS ACCOUNT_STATUS,      -- [High] copied; OPEN on all rows
    TO_DATE(TRIM(as_of_date))                    AS AS_OF_DATE,          -- [High] ISO date
    TO_TIMESTAMP_TZ(TRIM(exported_at))           AS EXPORTED_AT,         -- [High] carries zone Z on every row
    'northgate_custodian'::VARCHAR               AS SOURCE_NAME,         -- [High] kickoff source_name
    file_name::VARCHAR                           AS SOURCE_FILE,         -- [High] file name after its last /
    _loaded_at::timestamp_tz                     AS LOADED_AT            -- [High] load time
FROM ranked
QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(account_id))
                           ORDER BY file_date DESC, _loaded_at::timestamp_tz DESC) = 1
