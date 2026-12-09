-- Dictionary s.2: every order placed by a customer account names a customer in CUSTOMERS of the same partner.
select o.SOURCE_NAME, o.ORDER_ID, o.CUSTOMER_ID
from {{ ref('orders') }} o
left join {{ ref('customers') }} c
  on c.SOURCE_NAME = o.SOURCE_NAME and c.CUSTOMER_ID = o.CUSTOMER_ID
where o.CUSTOMER_ID is not null and c.CUSTOMER_ID is null
