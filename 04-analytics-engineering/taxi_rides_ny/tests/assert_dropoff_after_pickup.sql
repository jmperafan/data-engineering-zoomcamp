-- Singular test: a trip's dropoff can never be before its pickup.
-- stg_green_tripdata and stg_yellow_tripdata already filter these out,
-- so this should always return zero rows. If it doesn't, the staging
-- filter regressed (see analyses/trips_data_quality.sql for the full picture).

select vendor_id, pickup_datetime, dropoff_datetime
from {{ ref('stg_green_tripdata') }}
where dropoff_datetime < pickup_datetime

union all

select vendor_id, pickup_datetime, dropoff_datetime
from {{ ref('stg_yellow_tripdata') }}
where dropoff_datetime < pickup_datetime
