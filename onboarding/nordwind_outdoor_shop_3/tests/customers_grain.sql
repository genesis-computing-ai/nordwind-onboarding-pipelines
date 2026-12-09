-- One row per SOURCE_NAME, CUSTOMER_ID: returns each key that repeats or is incomplete.
select SOURCE_NAME, CUSTOMER_ID, count(*) as n
from {{ ref('customers') }}
group by 1, 2
having count(*) > 1 or SOURCE_NAME is null or CUSTOMER_ID is null
