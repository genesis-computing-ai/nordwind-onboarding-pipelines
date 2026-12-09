-- Dictionary s.2: every line belongs to an order in ORDERS, and every order has at least one line.
select l.SOURCE_NAME, l.ORDER_ID, 'line without order' as problem
from {{ ref('order_line') }} l
left join {{ ref('orders') }} o on o.SOURCE_NAME = l.SOURCE_NAME and o.ORDER_ID = l.ORDER_ID
where o.ORDER_ID is null
union all
select o.SOURCE_NAME, o.ORDER_ID, 'order without line'
from {{ ref('orders') }} o
left join {{ ref('order_line') }} l on l.SOURCE_NAME = o.SOURCE_NAME and l.ORDER_ID = o.ORDER_ID
where l.ORDER_ID is null
