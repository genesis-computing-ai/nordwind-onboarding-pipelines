-- Dictionary s.2: every line's article is in PRODUCTS of the same partner.
select l.SOURCE_NAME, l.ORDER_ID, l.LINE_NUMBER, l.SKU
from {{ ref('order_line') }} l
left join {{ ref('products') }} p on p.SOURCE_NAME = l.SOURCE_NAME and p.SKU = l.SKU
where p.SKU is null
