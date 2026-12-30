{{ config(
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['ACCOUNT_ID', 'SOURCE_NAME'],
    incremental_predicates=["DBT_INTERNAL_DEST.SOURCE_NAME = '" ~ var('source_name') ~ "'"],
    on_schema_change='fail',
    full_refresh=(false if target.name == 'prod' else none),
    pre_hook=[
        "create schema if not exists {{ target.database }}.NORTHGATE_CUSTODIAN_2_BRONZE",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_2_BRONZE.ACCOUNTS_RAW (account_id varchar, client_account_ref varchar, account_name varchar, account_type varchar, base_ccy varchar, open_date varchar, advisor_code varchar, status varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_2_BRONZE.ACCOUNTS_RAW (account_id, client_account_ref, account_name, account_type, base_ccy, open_date, advisor_code, status, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['accounts_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_2_BRONZE.SECURITIES_RAW (security_id varchar, isin varchar, cusip varchar, security_name varchar, issuer_name varchar, asset_class varchar, country varchar, price_ccy varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_2_BRONZE.SECURITIES_RAW (security_id, isin, cusip, security_name, issuer_name, asset_class, country, price_ccy, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['securities_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}",
        "{% if flags.FULL_REFRESH and target.name != 'prod' %}create or replace table{% else %}create table if not exists{% endif %} {{ target.database }}.NORTHGATE_CUSTODIAN_2_BRONZE.POSITIONS_RAW (account_id varchar, security_id varchar, isin varchar, cusip varchar, quantity varchar, price varchar, price_ccy varchar, fx_rate_to_usd varchar, market_value_usd varchar, as_of_date varchar, exported_at varchar, _source_file varchar, _file_row_number number, _loaded_at timestamp_ltz default current_timestamp())",
        "copy into {{ target.database }}.NORTHGATE_CUSTODIAN_2_BRONZE.POSITIONS_RAW (account_id, security_id, isin, cusip, quantity, price, price_ccy, fx_rate_to_usd, market_value_usd, as_of_date, exported_at, _source_file, _file_row_number) from (select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, metadata$filename, metadata$file_row_number from @{{ target.database ~ '.' ~ var('prod_drop_stage') if target.name == 'prod' else var('drop_stage') }}) pattern = '{{ var('file_patterns')['positions_raw'] }}' file_format = (format_name = '{{ target.database }}.{{ var('file_format') }}') force = {{ 'true' if (flags.FULL_REFRESH and target.name != 'prod') else 'false' }}"
    ]
) }}

-- ACCOUNTS: one row per custodian account, key ACCOUNT_ID. Feed: accounts.
WITH accounts_raw AS (
    SELECT account_id, client_account_ref, account_name, account_type, base_ccy, open_date,
           advisor_code, status, as_of_date, exported_at, _source_file, _loaded_at
    FROM {{ source('bronze', 'accounts_raw') }}
),
ranked AS (
    SELECT r.*,
           REGEXP_SUBSTR(r._source_file, '[^/]+$') AS file_name,
           TO_DATE(REGEXP_SUBSTR(REGEXP_SUBSTR(r._source_file, '[^/]+$'), '[0-9]{4}-[0-9]{2}-[0-9]{2}'), 'YYYY-MM-DD') AS file_date
    FROM accounts_raw r
)
SELECT
    TRIM(account_id)                              ::VARCHAR(20)   AS ACCOUNT_ID,          -- [High] key; trimmed (9 rows carry spaces)
    TRIM(client_account_ref)                      ::VARCHAR(20)   AS CLIENT_ACCOUNT_REF,  -- [High] custodian.json: Northgate account number
    account_name                                  ::VARCHAR(200)  AS ACCOUNT_NAME,        -- [High] copied as sent
    UPPER(TRIM(account_type))                     ::VARCHAR(20)   AS ACCOUNT_TYPE,        -- [Medium] ASSUMPTION A2: upper-cased, trimmed
    UPPER(TRIM(base_ccy))                         ::VARCHAR(3)    AS BASE_CCY,            -- [Medium] ASSUMPTION A3: upper-cased, trimmed
    TO_DATE(TRIM(open_date), 'YYYY-MM-DD')                        AS OPEN_DATE,           -- [High] 0 of 1240 fail to cast
    TRIM(advisor_code)                            ::VARCHAR(20)   AS ADVISOR_CODE,        -- [High] copied, trimmed
    UPPER(TRIM(status))                           ::VARCHAR(20)   AS STATUS,              -- [High] single spelling OPEN
    TO_DATE(TRIM(as_of_date), 'YYYY-MM-DD')                       AS AS_OF_DATE,          -- [High]
    TO_TIMESTAMP_TZ(TRIM(exported_at))                            AS EXPORTED_AT,         -- [High] carries Z on every row
    'northgate_custodian_2'                       ::VARCHAR(50)   AS SOURCE_NAME,         -- [High] kickoff source_name
    file_name                                     ::VARCHAR(255)  AS SOURCE_FILE,         -- [High] file name after last /
    _loaded_at::TIMESTAMP_TZ                                      AS LOADED_AT            -- [High] load time
FROM ranked
QUALIFY ROW_NUMBER() OVER (PARTITION BY TRIM(account_id) ORDER BY file_date DESC, _loaded_at::TIMESTAMP_TZ DESC) = 1
