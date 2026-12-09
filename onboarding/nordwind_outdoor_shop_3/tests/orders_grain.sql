-- One row per SOURCE_NAME, ORDER_ID.
select SOURCE_NAME, ORDER_ID, count(*) as n
from {{ ref('orders') }}
group by 1, 2
having count(*) > 1 or SOURCE_NAME is null or ORDER_ID is null
