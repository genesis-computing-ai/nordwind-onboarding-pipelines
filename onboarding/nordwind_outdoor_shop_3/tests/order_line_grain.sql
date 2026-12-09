-- One row per SOURCE_NAME, ORDER_ID, LINE_NUMBER.
select SOURCE_NAME, ORDER_ID, LINE_NUMBER, count(*) as n
from {{ ref('order_line') }}
group by 1, 2, 3
having count(*) > 1 or SOURCE_NAME is null or ORDER_ID is null or LINE_NUMBER is null
