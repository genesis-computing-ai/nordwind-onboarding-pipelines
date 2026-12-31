Proven in dev: ACCOUNTS, SECURITIES and POSITIONS match the approved mapping and the owner's decisions on the BrightRiver files of 19 and 20 November 2026: 13 of 13 checks passed, none failed.

# northgate_custodian: BrightRiver Custody exports for Northgate Wealth

A dbt project on Snowflake, run every day by a Snowflake task, that loads BrightRiver Custody's daily exports from `s3://genesis-lab-data-730335510242/data-onboarding/northgate-custodian/` and builds three tables in `NORTHGATE_CUSTODIAN`.

- Bronze: `NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_ACCOUNTS_RAW`, `BRIGHTRIVER_SECURITIES_RAW`, `BRIGHTRIVER_POSITIONS_RAW`, every file column as text, loaded with `COPY INTO` (each file once).
- Target: `ACCOUNTS`, `SECURITIES`, `POSITIONS`, incremental merges on each table's key, one row per key from the newest file.
- Schedule: daily at 08:00 UTC, two hours after the custodian's 06:00 UTC export. Switched off in dev; the production deploy definition switches it on.
- Production deploy definition: `deploy/snowflake/northgate_custodian.sql` (database `ANALYTICS`).

## Mapping

### ACCOUNTS (one row per custody account; key ACCOUNT_ID; from brightriver_accounts)
- ACCOUNT_ID: account_id, trimmed, upper case
- CLIENT_ACCOUNT_REF: client_account_ref, trimmed
- ACCOUNT_NAME: account_name, trimmed, letters as sent
- ACCOUNT_TYPE: account_type, trimmed, upper case
- BASE_CCY: base_ccy, trimmed, upper case
- OPEN_DATE: open_date as a date (YYYY-MM-DD)
- ADVISOR_CODE: advisor_code, trimmed, upper case
- ACCOUNT_STATUS: status, trimmed, upper case
- AS_OF_DATE: as_of_date as a date
- EXPORTED_AT: exported_at as a timestamp with zone
- SOURCE_NAME: 'northgate_custodian'
- SOURCE_FILE: the file's name
- LOADED_AT: when the pipeline loaded the file

### SECURITIES (one row per security; key ISIN; from brightriver_securities)
- ISIN: isin, trimmed, upper case
- SECURITY_ID: security_id, trimmed, upper case
- CUSIP: cusip, trimmed, upper case
- CUSIP_REVIEW_FLAG: true when this CUSIP sits beside more than one ISIN
- SECURITY_NAME: security_name, trimmed
- ISSUER_NAME: issuer_name, trimmed
- ASSET_CLASS: asset_class, trimmed, upper case
- COUNTRY: country, trimmed, upper case
- PRICE_CCY: price_ccy, trimmed, upper case
- AS_OF_DATE, EXPORTED_AT, SOURCE_NAME, SOURCE_FILE, LOADED_AT: as for ACCOUNTS

### POSITIONS (one row per account's holding of one security; key ACCOUNT_ID, ISIN; from brightriver_positions)
- ACCOUNT_ID: account_id, trimmed, upper case (refers to ACCOUNTS)
- ISIN: isin, trimmed, upper case (refers to SECURITIES)
- SECURITY_ID: security_id, trimmed, upper case
- CUSIP: cusip, trimmed, upper case
- QUANTITY: quantity as NUMBER(38,6)
- PRICE: price as NUMBER(38,4)
- PRICE_CCY: price_ccy, trimmed, upper case
- FX_RATE_TO_USD: fx_rate_to_usd as NUMBER(18,6)
- MARKET_VALUE_USD: market_value_usd with `$` and thousands commas removed, as NUMBER(38,2)
- AS_OF_DATE, EXPORTED_AT, SOURCE_NAME, SOURCE_FILE, LOADED_AT: as for ACCOUNTS

## The owner's decisions

1. "14 securities (and the 380 positions held in them) have an ISIN and a CUSIP that point to different securities: 7 CUSIPs each sit beside two different ISINs. Which one wins?" Answer: "ISIN wins; flag the CUSIP for review"
2. "The mapping is ready: 3 tables in ANALYTICS_DEV.NORTHGATE_CUSTODIAN, 41 columns, 5 assumptions for your team to review in the pull request. Approve it?" Answer: "Approve the mapping"

## Assumptions for review

- One row per ACCOUNT_ID, per ISIN, and per (ACCOUNT_ID, ISIN), from the newest file.
- ACCOUNT_ID is stored trimmed and in upper case in both tables; 12 account rows and 389 position rows of the first files arrive in lower case, and this merges no two records.
- ACCOUNT_TYPE is stored in upper case (other spellings such as `individual`, `joint`, `trust`, `Ira`).
- BASE_CCY is stored in upper case (`usd` on 37 rows).
- A position the custodian stops sending is kept as last sent: the daily files carry only changes and mark no close-outs.
- Production: `deploy/snowflake/northgate_custodian.sql` targets database `ANALYTICS`, creates `ANALYTICS.PIPELINES` if missing, its file format, a stage over the same folder through storage integration `GENESIS_ONBOARDING_DEMO_S3`, a Git repository object through `GENESIS_ONBOARDING_DEMO_GIT`, the dbt project from `main`, and the daily task, resumed. The production profile runs as `GENESIS_SVC_ROLE` on warehouse `XSMALL`: confirm or set your release's role, and that it may create these objects and read the folder and the repository.

## Proof

[See the proof](http://localhost:5175/estate/runs/70cc20f628dce0747beb54ea03aab1b040147fa7313a16b0796c1cbad6586cd2/?replay=open) (opens only where Genesis is running). The full record is PROVER_VERIFIED.md in the onboarding Mission's repository.

- Proof on the 19 November files: verified, 13 of 13 checks passed.
- Proof on the 19 and 20 November files: verified, 13 of 13 checks passed.

The proof checks the raw tables against the three built tables, and each file's row count from the folder into the raw tables; it does not check each file value on its way into the raw tables.

## Dev runs (ANALYTICS_DEV)

| Run | State | Files | Tables after |
|---|---|---|---|
| First run | failed on the POSITIONS contract types; fixed in code | none counted | ACCOUNTS built |
| Full refresh after the fix | succeeded | 19 November: accounts 1,240, securities 4,200, positions 38,614 | ACCOUNTS 1,240, SECURITIES 4,200, POSITIONS 38,614 |
| Daily task run | succeeded | 20 November: accounts 20, securities 12, positions 2,070 | ACCOUNTS 1,260, SECURITIES 4,212, POSITIONS 39,234 |

Merging deploys it to production through your usual release; until then no table that was there before the Mission was written.
