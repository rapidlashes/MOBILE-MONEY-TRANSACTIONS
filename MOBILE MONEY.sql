create schema mobile_money;
CREATE TABLE mobile_money.transactions (
    transaction_id         VARCHAR(20) PRIMARY KEY,
    transaction_timestamp  TIMESTAMP,
    customer_id            VARCHAR(20),
    customer_name          VARCHAR(100),
    gender                 VARCHAR(10),
    age                    INT,
    county                 VARCHAR(50),
    phone_number           VARCHAR(20),
    channel                VARCHAR(30),
    transaction_type       VARCHAR(30),
    merchant_category      VARCHAR(50),
    device_type            VARCHAR(20),
    amount_kes             NUMERIC(12,2),
    transaction_fee_kes    NUMERIC(12,2),
    balance_after_kes      NUMERIC(12,2),
    status                 VARCHAR(20)
);

select * from mobile_money.transactions;

--1. Compute total fee revenue (transaction_fee_kes) per calendar month, then add a column showing the month-over-month % change.
-- Which month grew fastest? (Skills: time bucketing, LAG() / .pct_change().)
--(transaction Status = Completed)


with monthly_revenue as (
select
date_trunc('month', transaction_timestamp) as monthly,
sum(transaction_fee_kes) as fee_revenue
from mobile_money.transactions
where status = 'Completed'
group by monthly
order by monthly
),
monthly_revenue2 as (
select
monthly,
fee_revenue ,
lag(fee_revenue,1,0) over (order by monthly) as prev_month_revenue
from monthly_revenue )
select * , 
fee_revenue - prev_month_revenue as monthly_rev_change, 
round(((fee_revenue - prev_month_revenue) /fee_revenue )*100,2) as percentage_change
from monthly_revenue2 ;


--What if the gender was only limited to Females?
--(transaction status = Completed and gender = Female)
select SUM(transaction_fee_kes ) as women_transaction_fees, date_trunc('month',transaction_timestamp ) as monthly
from mobile_money.transactions
where status = 'Completed' and gender = 'Female'
group by monthly
order by monthly;

with women_monthly_transaction_fees1 as (
	select SUM(transaction_fee_kes ) as women_transaction_fees, date_trunc('month',transaction_timestamp ) as monthly
	from mobile_money.transactions
	where status = 'Completed' and gender = 'Female'
	group by monthly
	order by monthly
),
women_monthly_transaction_fees2 as (
select
women_transaction_fees,
monthly,
lag(women_transaction_fees,1,0) over (order by monthly) as prev_transaction_fee
from women_monthly_transaction_fees1 
)
select *,
round(((women_transaction_fees-prev_transaction_fee)/women_transaction_fees)*100,2) as month_over_month_percentage_change
from women_monthly_transaction_fees2 ;














--2. Peak transaction hours (heatmap-ready)
--Build a day-of-week × hour-of-day matrix of transaction counts. 
--Identify the single busiest hour block.(9 am on Wednesdays) (Skills: extracting hour & weekday from a timestamp, pivoting.)
select 
extract(DOW from transaction_timestamp) as day_of_week,
extract(hour from transaction_timestamp) as hour_of_day,
count(transaction_id) as total_transactions
from mobile_money.transactions
group by hour_of_day,day_of_week
order by total_transactions desc;









--3. Top customers by value, ranked within their county
--For each county, rank customers by total amount transacted and return the top 3 per county. (Skills: RANK() / ROW_NUMBER() partitioned by county, or groupby().rank().)


with cte_name as (
select
customer_name,
county,
amount_kes,
dense_rank() over (partition by county order by amount_kes desc) as per_county_rank
from mobile_money.transactions t
)
select * from cte_name 
where per_county_rank <= 3;








--4. A 7-day rolling transaction volume
--Create a daily transaction-count series, then compute the 7-day rolling average of daily volume.
-- On how many days did volume exceed 1.5× its rolling average? (Skills: resampling to daily, rolling windows.)
select 
count(transaction_id) as transaction_count,
date_trunc('day',transaction_timestamp)as daily
from mobile_money.transactions t 
group by  daily
order by daily;

with cte_name1 as (
select 
count(transaction_id) as transaction_count,
date_trunc('day',transaction_timestamp)as daily
from mobile_money.transactions t 
group by  daily
order by daily
),
cte_name2 as (
select
daily,
transaction_count,
round(AVG(transaction_count) over (order by daily rows between 6 preceding and current row),2) as seven_days_rolling_avg
from cte_name1
order by daily
)
select *
from cte_name2 
where transaction_count >= (seven_days_rolling_avg * 1.5);











select * from mobile_money.transactions t ;












--5. Customer RFM segmentation
--For every customer compute Recency (days since last transaction, relative to the dataset's max date), 
--Frequency (number of transactions), and Monetary (total amount). 
--Score each into quintiles (1–5) and label the top segment as "Champions". 
--(Skills: multi-metric aggregation, quantile bucketing, NTILE()


with max_transaction_date as (
select max(transaction_timestamp) as overall_last_transaction_date
from mobile_money.transactions t 
),
cte1 as (
select 
customer_name,
count(transaction_id) as transaction_count,
max(transaction_timestamp) as customer_latest_transaction_date,
SUM(amount_kes) as monetary
from mobile_money.transactions t
group by customer_name
),
cte2 as (
select *,
(overall_last_transaction_date - customer_latest_transaction_date::date ) as recency
from cte1 
cross join max_transaction_date 
)
select *,
ntile(5) over (order by recency asc) as recency_score,
ntile(5) over (order by transaction_count desc) as frequency_score,
ntile(5) over (order by monetary desc) as monetary_score
from cte2;













--6. Failure/reversal rate by channel and transaction type
--Using all statuses, compute the percentage of transactions that are Failed or Reversed, broken down by channel × transaction_type.

--NOTE:The analysis was based of the count of transactions done 
--The 2 least reliable combos are :(Airtel money - Reversal) and (TKash-Airtime purchase)
with cte_name1 as (
select 
t.channel ,
transaction_type,
count(case when status = 'Completed' then transaction_id end) as completed_transactions,
count(case when  status in ('Failed','Reversed') then transaction_id end) as failed_transactions
from mobile_money.transactions t
group by channel ,transaction_type
),
cte_name2 as (
select *,
(completed_transactions + failed_transactions)as total_transactions
from cte_name1
)
select *,
round((completed_transactions * 100.0)/nullif(total_transactions,0),2) as completed_percentage_transactions,
round((failed_transactions *100.0)/nullif(total_transactions ,0),2) as failed_percentage_transactions
from cte_name2 
order by failed_percentage_transactions desc;


--The below analysis is base on the amount of money transacted
--(The 2 most unreliable combos are:(TKash-Airtime purchase) and  (Equitel-Withdraw cash)
with cte_name1 as (
select 
channel ,
transaction_type,
sum(case when status = 'Completed' then amount_kes else 0 end) as completed_transaction_amount,
sum(case when  status in ('Failed','Reversed') then amount_kes else 0 end) as failed_transaction_amount
from mobile_money.transactions 
group by channel ,transaction_type
),
cte_name2 as (
select *,
(completed_transaction_amount  + failed_transaction_amount )as total_transactions
from cte_name1
)
select *,
round((completed_transaction_amount  * 100.0)/nullif(total_transactions,0),2) as completed_percentage_transactions,
round((failed_transaction_amount  *100.0)/nullif(total_transactions ,0),2) as failed_percentage_transactions
from cte_name2 
order by failed_percentage_transactions desc;













select *
from mobile_money.transactions t ;












--7. Fee efficiency by transaction band
--Bucket transactions into amount bands (0–500, 501–1,000, 1,001–5,000, 5,001–20,000, 20,000+) 
--and compute the average effective fee rate (fee / amount) per band. 
--Does the fee structure favour large or small transactions? (Skills: CASE / pd.cut, ratio metrics.)

--YES it does favour large transactions, transactions falling under band 5  have a lesser fee rate compared to the ones falling in the middle bands(ie band 3 and band 4)
select amount_kes,transaction_fee_kes,
case
	when amount_kes between 0 and 500 then 'band1'
	when amount_kes between 501 and 1000 then 'band2'
	when amount_kes between 1001 and 5000 then 'band3'
	when amount_kes between 5001 and 20000 then 'band4'
	when amount_kes >= 20001 then 'band5'
end as amount_bands
from mobile_money.transactions t ;

with cte_name1 as (
select amount_kes,transaction_fee_kes,
case
	when amount_kes between 0 and 500 then 'band1'
	when amount_kes between 501 and 1000 then 'band2'
	when amount_kes between 1001 and 5000 then 'band3'
	when amount_kes between 5001 and 20000 then 'band4'
	when amount_kes >= 20001 then 'band5'
end as amount_bands
from mobile_money.transactions t
),
cte_name2 as (
select *,
(transaction_fee_kes *100)/amount_kes  as fee_rate
from cte_name1
) 
select amount_bands,avg(fee_rate) as avg_fee_rate
from cte_name2
group by amount_bands
order by amount_bands ;













--8. Customer inter-transaction gap
--For each customer, order their transactions by time and compute the average number of days between consecutive transactions.
-- List the 10 most active (smallest average gap) customers. (Skills: LAG() over a partition ordered by time, or groupby().diff().


--(Kamau Barasa is the most active followed by 9 others)
with cte_name1 as (
select transaction_id,customer_name ,t.transaction_timestamp ,t.amount_kes 
from mobile_money.transactions t 
order by t.transaction_timestamp 
),
cte_name2 as (
select customer_name,transaction_id, transaction_timestamp,sum(amount_kes) over (partition by customer_name order by transaction_timestamp ) as customer_daily_total_transactions
from cte_name1
),
cte_name3 as (
select customer_name,
transaction_id,
transaction_timestamp,
lag(transaction_timestamp ) over (partition by customer_name order by transaction_timestamp ) as prev_transaction_timestamp,
customer_daily_total_transactions 
from cte_name2
),
cte_name4 as (
select customer_name,transaction_id,transaction_timestamp,prev_transaction_timestamp, extract(day from (transaction_timestamp - prev_transaction_timestamp )) as days_difference
from cte_name3
),
cte_name5 as (
select *, AVG(days_difference ) over (partition by customer_name order by transaction_timestamp rows between 1 preceding and current row ) as rolling_average
from cte_name4
)
select customer_name,sum(rolling_average ) as sum_of_average_days_diff
from cte_name5
group by customer_name
order by sum_of_average_days_diff asc
limit 10;














--9. Monthly new vs returning customers (cohorts)
--Assign each customer to the month of their first transaction (their cohort).
-- For each subsequent month, count how many customers are transacting for the first time ("new") vs already seen ("returning").
-- (Skills: first-seen per group, cohort assignment, self-comparison across periods.)
select customer_name, date_trunc('month',min(transaction_timestamp)) as customer_cohort_month
from mobile_money.transactions t
group by customer_name;

with cte_name1  as (
select customer_name, date_trunc('month',min(transaction_timestamp)) as cohort_month
from mobile_money.transactions 
group by customer_name
),
cte_name2 as (
select distinct customer_name, date_trunc('month',transaction_timestamp) as transaction_month
from mobile_money.transactions 
)
select c2.transaction_month,
count(distinct case when c2.transaction_month = c1.cohort_month then c2.customer_name end) as new_customers,
count(distinct case when c2.transaction_month > c1.cohort_month then c2.customer_name end) as returning_customer
from cte_name2 c2
join cte_name1 c1 on c1.customer_name  = c2.customer_name 
group by transaction_month
order by transaction_month;






