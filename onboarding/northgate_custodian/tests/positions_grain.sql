-- One row per (ACCOUNT_ID, ISIN), neither empty.
select ACCOUNT_ID, ISIN, count(*) as n
from {{ ref('positions') }}
group by ACCOUNT_ID, ISIN
having count(*) > 1 or ACCOUNT_ID is null or ISIN is null
