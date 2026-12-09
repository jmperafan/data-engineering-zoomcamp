-- Diagnostic analysis: how much of each data quality issue the raw
-- NYC taxi data actually contains, before stg_green_tripdata and
-- stg_yellow_tripdata filter it out. An analysis compiles but never runs
-- as a model, so this is meant to be read with `dbt compile` and run
-- by hand, not built. See 05-data-quality-and-model-contracts.md.

with green as (
    select
        vendorid,
        fare_amount,
        lpep_pickup_datetime as pickup_datetime,
        lpep_dropoff_datetime as dropoff_datetime
    from {{ source('raw', 'green_tripdata') }}
),

yellow as (
    select
        vendorid,
        fare_amount,
        tpep_pickup_datetime as pickup_datetime,
        tpep_dropoff_datetime as dropoff_datetime
    from {{ source('raw', 'yellow_tripdata') }}
),

raw_trips as (
    select * from green
    union all
    select * from yellow
)

select 'negative_fare_amount' as issue, count(*) as affected_rows
from raw_trips
where fare_amount < 0

union all

select 'dropoff_before_pickup' as issue, count(*) as affected_rows
from raw_trips
where dropoff_datetime < pickup_datetime

union all

select 'vendor_id_outside_known_set' as issue, count(*) as affected_rows
from raw_trips
where vendorid not in (1, 2, 4)
