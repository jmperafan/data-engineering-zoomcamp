-- Singular test: a trip's meter fare can never be negative.
-- stg_green_tripdata and stg_yellow_tripdata already filter these out,
-- so this should always return zero rows. If it doesn't, the staging
-- filter regressed (see analyses/trips_data_quality.sql for the full picture).

select vendor_id, pickup_datetime, fare_amount
from {{ ref('stg_green_tripdata') }}
where fare_amount < 0

union all

select vendor_id, pickup_datetime, fare_amount
from {{ ref('stg_yellow_tripdata') }}
where fare_amount < 0
