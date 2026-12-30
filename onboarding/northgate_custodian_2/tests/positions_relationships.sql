-- Every position finds its account and its security.
select p.ACCOUNT_ID, p.ISIN
from {{ ref('positions') }} p
left join {{ ref('accounts') }} a on a.ACCOUNT_ID = p.ACCOUNT_ID
left join {{ ref('securities') }} s on s.ISIN = p.ISIN
where a.ACCOUNT_ID is null or s.ISIN is null
