Proven in dev: ACCOUNTS, SECURITIES and POSITIONS match the approved mapping and the owner's decisions on the BrightRiver Custody files of 19 and 20 November 2026: 11 of 11 checks passed, none failed.

# Northgate Custodian (BrightRiver Custody) onboarding pipeline

The pipeline loads BrightRiver Custody's daily exports for Northgate Bank, Wealth division. They are the accounts, securities and positions files from `s3://genesis-lab-data-730335510242/data-onboarding/northgate-custodian/`. It lands them in bronze, then builds three tables in `NORTHGATE_CUSTODIAN`. It is a dbt project run every day by a Snowflake task at 08:00 UTC, two hours after the custodian's 06:00 UTC export.

- Bronze: `NORTHGATE_CUSTODIAN_BRONZE.BRIGHTRIVER_ACCOUNTS_RAW`, `BRIGHTRIVER_POSITIONS_RAW` and `BRIGHTRIVER_SECURITIES_RAW`. Every file column is kept as text, plus the source file, its row number and the load time. Only dated feed files (`brightriver_<feed>_YYYY-MM-DD.csv`) are loaded. The reference file `custodian.json` is not.
- Tables: `ACCOUNTS` (key ACCOUNT_ID), `SECURITIES` (key ISIN) and `POSITIONS` (key ACCOUNT_ID, ISIN). Each is an incremental merge on its key, and the newest file wins for a key sent again.
- Production deploy: `deploy/snowflake/northgate_custodian.sql`.

## Mapping

Every table also carries SOURCE_NAME (always `northgate_custodian`), SOURCE_FILE (the file name) and LOADED_AT (the load time).

### ACCOUNTS: one row per custodian account

- ACCOUNT_ID: account_id, trimmed and upper case
- CLIENT_ACCOUNT_REF: client_account_ref, trimmed
- ACCOUNT_NAME: account_name, trimmed
- ACCOUNT_TYPE: account_type, trimmed and upper case (INDIVIDUAL, JOINT, TRUST, IRA, ROTH_IRA, CORPORATE)
- BASE_CCY: base_ccy, trimmed and upper case
- OPEN_DATE: open_date as a date
- ADVISOR_CODE: advisor_code, trimmed
- ACCOUNT_STATUS: status, trimmed
- AS_OF_DATE: as_of_date as a date
- EXPORTED_AT: exported_at as a timestamp with its zone

### SECURITIES: one row per security, identified by its ISIN

- ISIN: isin, trimmed and upper case
- SECURITY_ID: security_id, trimmed
- CUSIP: cusip as sent, trimmed and upper case
- CUSIP_SHARED_FLAG: true when another security carries the same CUSIP
- SECURITY_NAME, ISSUER_NAME, ASSET_CLASS, COUNTRY, PRICE_CCY: copied, trimmed
- AS_OF_DATE: as_of_date as a date
- EXPORTED_AT: exported_at as a timestamp with its zone

### POSITIONS: one row per holding of one security in one account

- ACCOUNT_ID: account_id, trimmed and upper case; refers to ACCOUNTS
- ISIN: isin, trimmed and upper case; refers to SECURITIES
- SECURITY_ID: security_id, trimmed
- CUSIP: cusip, trimmed and upper case
- CUSIP_SHARED_FLAG: the security's shared-CUSIP flag, looked up by ISIN
- QUANTITY: quantity as NUMBER(38,6)
- PRICE: price as NUMBER(38,6)
- PRICE_CCY: price_ccy, trimmed
- FX_RATE_TO_USD: fx_rate_to_usd as NUMBER(38,6)
- MARKET_VALUE_USD: market_value_usd with `$` and thousands commas removed, as NUMBER(38,2)
- AS_OF_DATE: as_of_date as a date
- EXPORTED_AT: exported_at as a timestamp with its zone

## Owner's decisions

1. Seven CUSIPs are each shared by two different securities. The owner's answer:

   > ISIN wins; flag the CUSIP for review

   The ISIN identifies each security. The CUSIP is loaded as sent, and CUSIP_SHARED_FLAG marks the securities that share one and their positions. No rows are held back.

2. 124 accounts send their account type in another case. The owner's answer:

   > Yes, read each as its upper-case type

3. The mapping as a whole. The owner's answer:

   > Approve the mapping

## Assumptions for review

- **A1, grain and keys:** one row per account (ACCOUNT_ID), per security (ISIN) and per holding (ACCOUNT_ID, ISIN). Each is unique in the data.
- **A2, base currency:** `usd` on 37 accounts is read as `USD`.
- **A3, newest file wins:** a key sent again in a later file takes that file's row. The exports carry changes only, so a holding missing from a later file is kept as it was last sent.

## Proof

[See the proof](http://localhost:5175/estate/runs/c9e2539d203b398a04277e05239fb31dae53bf2fac721eab59a7f30c93080532/?replay=open). The link opens only where Genesis is running. The full record is `PROVER_VERIFIED.md` in the Mission's repository.

- Verified on the files of 19 November 2026.
- Verified again on the files of 19 and 20 November 2026, after the 20 November files loaded.

## Dev runs (ANALYTICS_DEV)

| Run | Files | Tables after |
|---|---|---|
| 29 Dec 2026, 12:35 PST, succeeded | accounts, positions, securities of 19 Nov (1,240; 38,614; 4,200 rows) | ACCOUNTS 1,240; SECURITIES 4,200; POSITIONS 38,614 |
| 29 Dec 2026, 12:52 PST, succeeded | accounts, positions, securities of 20 Nov (20; 2,070; 12 rows) | ACCOUNTS 1,260; SECURITIES 4,212; POSITIONS 39,234 |

The dev task `ANALYTICS_DEV.PIPELINES.NORTHGATE_CUSTODIAN_DAILY` is switched off. It ran only when the Mission ran it.

Merging deploys it to production through your usual release; until then no table that was there before the Mission was written.
