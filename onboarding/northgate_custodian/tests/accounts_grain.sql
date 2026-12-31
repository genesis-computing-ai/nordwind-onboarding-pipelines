-- One row per ACCOUNT_ID, never empty.
select ACCOUNT_ID, count(*) as n
from {{ ref('accounts') }}
group by ACCOUNT_ID
having count(*) > 1 or ACCOUNT_ID is null
