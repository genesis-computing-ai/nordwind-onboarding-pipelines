-- One row per ISIN, never empty.
select ISIN, count(*) as n
from {{ ref('securities') }}
group by ISIN
having count(*) > 1 or ISIN is null
