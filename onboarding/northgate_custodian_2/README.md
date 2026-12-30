Proven in dev: ACCOUNTS, SECURITIES and POSITIONS match the approved mapping and the owner's decisions on the BrightRiver files of 19 and 20 November 2026: 18 of 18 checks passed, none failed.

# Northgate Custodian 2 (BrightRiver Custody) pipeline

A dbt project, run every day by a Snowflake task, that loads BrightRiver's daily accounts, securities and positions files from `s3://genesis-lab-data-730335510242/data-onboarding/northgate-custodian-2/` into bronze tables (every file's rows, as text) and builds three tables in `NORTHGATE_CUSTODIAN_2`, one row per key, the newest file winning.

## Mapping

### ACCOUNTS (one row per account, key ACCOUNT_ID)
- ACCOUNT_ID: account_id, trimmed
- CLIENT_ACCOUNT_REF: client_account_ref, trimmed
- ACCOUNT_NAME: account_name, as sent
- ACCOUNT_TYPE: account_type, trimmed and upper-cased
- BASE_CCY: base_ccy, trimmed and upper-cased
- OPEN_DATE: open_date as a date (YYYY-MM-DD)
- ADVISOR_CODE: advisor_code, trimmed
- STATUS: status, trimmed and upper-cased
- AS_OF_DATE: as_of_date as a date
- EXPORTED_AT: exported_at as a timestamp with its zone
- SOURCE_NAME: always 'northgate_custodian_2'
- SOURCE_FILE: the name of the file the row came from
- LOADED_AT: when the pipeline loaded that file

### SECURITIES (one row per security, key ISIN)
- ISIN: isin, trimmed and upper-cased
- SECURITY_ID: security_id, trimmed
- CUSIP: cusip, trimmed and upper-cased, kept as sent
- CUSIP_REVIEW_FLAG: TRUE when the same CUSIP is sent for more than one ISIN
- SECURITY_NAME: security_name, as sent
- ISSUER_NAME: issuer_name, as sent
- ASSET_CLASS: asset_class, trimmed and upper-cased
- COUNTRY: country, trimmed and upper-cased
- PRICE_CCY: price_ccy, trimmed and upper-cased
- AS_OF_DATE, EXPORTED_AT, SOURCE_NAME, SOURCE_FILE, LOADED_AT: as in ACCOUNTS

### POSITIONS (one row per account and security, key ACCOUNT_ID + ISIN)
- ACCOUNT_ID: account_id, trimmed; refers to ACCOUNTS
- ISIN: isin, trimmed and upper-cased; refers to SECURITIES
- SECURITY_ID: security_id, trimmed
- CUSIP: cusip, trimmed and upper-cased
- CUSIP_REVIEW_FLAG: TRUE when the same CUSIP is sent for more than one ISIN
- QUANTITY: quantity as NUMBER(38,6)
- PRICE: price as NUMBER(38,6)
- PRICE_CCY: price_ccy, trimmed and upper-cased
- FX_RATE_TO_USD: fx_rate_to_usd as NUMBER(18,6)
- MARKET_VALUE_USD: market_value_usd with any '$' and ',' removed, as NUMBER(38,2)
- AS_OF_DATE, EXPORTED_AT, SOURCE_NAME, SOURCE_FILE, LOADED_AT: as in ACCOUNTS

## Owner's decisions

1. Conflicting CUSIPs (7 CUSIPs each sent for two securities): "ISIN wins; flag the CUSIP for review"
2. The mapping: "Approve the mapping"

## Assumptions for review

- Grain: one row per ACCOUNT_ID, per ISIN, and per ACCOUNT_ID + ISIN; when a later file sends a key again, the newest file wins.
- ACCOUNT_TYPE is stored upper-case (the file also sends spellings such as `individual`, `Joint`, `Ira`).
- BASE_CCY is stored upper-case (37 rows arrived as `usd`).
- Market values sent as text such as `$16,462.30` (1,545 of 38,614 rows on 19 November) are converted to numbers; after that every value equals quantity × price × FX rate to the cent.
- Positions no longer held: a daily file sends only what changed, so a closed position keeps its last row until a later file sends it again. No file yet shows how BrightRiver sends a closure.

## Proof

[See the proof](http://localhost:5175/estate/runs/811ad02fc3481ed2abfbc51e51e24bef5121516e97e4e594d56719db8a4ab976/?replay=open) (opens only where Genesis is running). The full record is PROVER_VERIFIED.md in the Mission's repository.

Verified proofs:
- The files of 19 November 2026: 18 of 18 checks passed.
- The files of 19 and 20 November 2026: 18 of 18 checks passed.

## Runs in dev (ANALYTICS_DEV)

| Run | Files loaded | Result |
|---|---|---|
| First daily run | none kept | failed on the positions column definitions; fixed in this branch |
| Full refresh | 19 November: 1,240 accounts, 4,200 securities, 38,614 positions | succeeded, 7 of 7 dbt checks passed |
| Daily run | 20 November: 20 accounts, 12 securities, 2,070 positions | succeeded; tables now hold 1,260 accounts, 4,212 securities, 39,234 positions |

## Deploy

The dev task `ANALYTICS_DEV.PIPELINES.NORTHGATE_CUSTODIAN_2_DAILY` (08:00 UTC daily) is switched off. `deploy/snowflake/northgate_custodian_2.sql` creates the production dbt project and task in `ANALYTICS.PIPELINES` and starts the schedule.

Merging deploys it to production through your usual release; until then no table that was there before the Mission was written.
