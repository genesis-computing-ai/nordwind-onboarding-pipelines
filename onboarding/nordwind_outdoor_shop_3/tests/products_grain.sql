-- One row per SOURCE_NAME, SKU.
select SOURCE_NAME, SKU, count(*) as n
from {{ ref('products') }}
group by 1, 2
having count(*) > 1 or SOURCE_NAME is null or SKU is null
