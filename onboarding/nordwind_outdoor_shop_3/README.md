# Nordwind Outdoor Shop 3 onboarding pipeline

Proven in dev: CUSTOMERS, PRODUCTS, ORDERS and ORDER_LINE match the Partner Commerce Data Standard v2.0 and the owner's decisions on the 31 October and 1 November 2026 files: 22 of 22 checks passed, none failed.

A dbt project that loads Nordwind's daily exports (`nordwind_customers_<date>.csv`, `nordwind_articles_<date>.csv`, `nordwind_orders_<date>.csv`) from `s3://genesis-lab-data-730335510242/data-onboarding/nordwind-outdoor-shop/` into bronze tables, then builds the four tables the data dictionary defines in `NORDWIND_OUTDOOR_SHOP_3`. `merchant.json` describes the shop and is never loaded. A Snowflake task runs it daily at 06:00 America/New_York, two hours after the shop's 04:00 local export.

## Mapping

Every table carries `SOURCE_NAME` = `nordwind_outdoor_shop_3`, `SOURCE_FILE` (the file name without its folder) and `LOADED_AT_UTC` (when the pipeline loaded that file). When a key arrives in several files, the row from the file with the latest date in its name wins.

**CUSTOMERS** (one row per customer account, key SOURCE_NAME, CUSTOMER_ID; customers feed)
- CUSTOMER_ID: CUSTOMER, trimmed and upper-cased
- CUSTOMER_TYPE: TYPE; personal, individual, private, consumer -> CONSUMER; business, company -> BUSINESS
- CITY: CITY, trimmed; empty -> NULL
- COUNTRY_CODE: COUNTRY; US, USA, United States -> US; CA, CAN, CDN, Canada -> CA; PR, Puerto Rico -> PR
- REGISTERED_ON: REGISTERED read as MM/DD/YYYY
- NEWSLETTER_OPT_IN: NEWSLETTER; yes/y/true/1 -> true, no/n/false/0 -> false

**PRODUCTS** (one row per article, key SOURCE_NAME, SKU; articles feed)
- SKU: ARTICLE, trimmed and upper-cased
- PRODUCT_NAME: NAME, trimmed
- CATEGORY: CATEGORY mapped to the dictionary's codes (TENTS, SLEEPING, LIGHTING, COOKING, HYDRATION, WATER_SPORTS, BAGS, CLOTHING, FOOTWEAR, EQUIPMENT)
- LIST_PRICE: PRICE without `$` and thousands commas, 2 decimals
- CURRENCY_CODE: CUR, upper-cased
- IS_ACTIVE: ACTIVE, yes/no rule

**ORDERS** (one row per order, key SOURCE_NAME, ORDER_ID; orders feed, from the order's first line)
- ORDER_ID: ORDER_NO, trimmed and upper-cased
- CUSTOMER_ID: CUSTOMER, trimmed and upper-cased; empty -> NULL (guest checkout)
- ORDERED_AT_UTC: CREATED read as America/New_York local time, converted to UTC
- ORDER_DATE: the America/New_York calendar day of CREATED
- CURRENCY_CODE: CUR, upper-cased
- SHIP_COUNTRY: SHIP_TO, mapped as COUNTRY_CODE

**ORDER_LINE** (one row per order line, key SOURCE_NAME, ORDER_ID, LINE_NUMBER; orders feed)
- ORDER_ID: ORDER_NO, trimmed and upper-cased
- LINE_NUMBER: POS
- SKU: ARTICLE, trimmed and upper-cased
- QUANTITY: QTY
- UNIT_PRICE: PRICE without `$` and thousands commas, 2 decimals
- DISCOUNT_PCT: DISCOUNT without `%` and spaces; empty -> 0
- NET_AMOUNT: QUANTITY x UNIT_PRICE x (1 - DISCOUNT_PCT / 100), rounded to 2 decimals
- LINE_STATUS: STATUS; placed/new/open/ordered -> PLACED, shipped/sent/dispatched -> SHIPPED, cancelled/canceled/void -> CANCELLED, returned/refunded -> RETURNED

Relationships: every order's customer is in CUSTOMERS (guests excepted); every line's order is in ORDERS and every order has a line; every line's SKU is in PRODUCTS.

## Owner's decisions

- Order times: "America/New_York (Eastern)" (gabriel.garrett, 2026-12-09 17:52:58 UTC).
- Mapping: "Approve the mapping" (gabriel.garrett, 2026-12-09 18:06:54 UTC).
- source_name `nordwind_outdoor_shop_3`, given in the approved kickoff.

## Assumptions for review

- **Which file is newest.** When a key arrives in several files, the file with the latest date in its name wins, then the later load time.
- **Order header from one line.** ORDERS takes customer, time, currency and ship-to from the newest file's lowest line of the order. No order's lines disagree on these today.
- **A code nobody listed.** A status, customer type, category or country the dictionary does not list is stored as NULL, which the not-null contracts then flag, rather than guessed. None appear today.
- **The repeated autumn hour.** On the night clocks go back, a local time between 01:00 and 01:59 happens twice and the files carry no zone; Snowflake picks one. None fall in that hour today.

## Proof

[See the proof](https://demo.lab.genesiscomputing.io/estate/runs/0ed3889c20c0ac126fbc5906fb454aaa447f4e17e91b9df58144334ff200a713/?replay=open)

The full record is PROVER_VERIFIED.md in the onboarding Mission's repository. Verified proofs:
- Proof on the 31 October files: verified, 22 of 22 checks passed.
- Proof on the 31 October and 1 November files: verified, 22 of 22 checks passed.

## Dev runs (ANALYTICS_DEV)

- First run: failed on a type declaration in the model contracts; fixed, then a full rebuild loaded the 31 October files (300 customers, 46 articles, 412 order lines).
- Next run: loaded the 1 November files (14 customer rows, 3 article rows, 445 order lines). Tables after: 308 customers, 47 products, 389 orders, 843 order lines.

Every file's rows matched the rows loaded.

## Production

`deploy/snowflake/nordwind_outdoor_shop_3.sql` creates the production objects in `ANALYTICS.PIPELINES` and resumes the daily task there. Merging deploys it to production through your usual release; until then no table that was there before the Mission was written.
