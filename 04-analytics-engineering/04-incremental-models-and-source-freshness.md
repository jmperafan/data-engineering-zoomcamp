# Incremental Models and Source Freshness

## Overview

`fct_trips` is the biggest table in this project, built from 24 months of trip data. Rebuilding it from scratch on every single `dbt build` works fine today, on a dataset this size. It stops working as the dataset grows. Incremental models are how you avoid that; source freshness is how you know whether the data feeding them is even current. Both are configured on [`fct_trips.sql`](taxi_rides_ny/models/marts/fct_trips.sql) and [`sources.yml`](taxi_rides_ny/models/staging/sources.yml) already.

## How fct_trips builds incrementally

```sql
{{
  config(
    materialized='incremental',
    unique_key='trip_id',
    incremental_strategy='merge',
    on_schema_change='append_new_columns'
  )
}}
```

- `materialized='incremental'` — after the first run, dbt only processes new rows instead of rebuilding the whole table
- `unique_key='trip_id'` — the column that identifies a trip, used to match incoming rows against existing ones
- `incremental_strategy='merge'` — new trips get inserted, and if a trip with the same `trip_id` somehow arrives again, it gets updated rather than duplicated. DuckDB's `merge` strategy needs DuckDB 1.4.0 or later, which Fusion's bundled driver already satisfies
- `on_schema_change='append_new_columns'` — if a future column gets added upstream, dbt adds it to the existing table instead of erroring or silently dropping it. It won't backfill that column in rows that already exist, which is worth remembering before you assume an incremental model is always fully up to date on every column

The actual incremental logic lives in the model's `where` clause:

```sql
{% if is_incremental() %}
  where trips.pickup_datetime > (select max(pickup_datetime) from {{ this }})
{% endif %}
```

`is_incremental()` is only true when the model already exists as a table, you didn't pass `--full-refresh`, and it's actually configured as `materialized='incremental'`. On the very first run, none of that is true yet, so dbt just builds the full table. Every run after that, this `where` clause skips straight to the trips that are newer than whatever's already there.

## When the logic changes: --full-refresh

If you change how `fct_trips` is built — a new column, a different join, a fixed bug — the existing table was built with the old logic, and the incremental `where` clause will only add new rows on top of it. Old rows won't get recalculated. Force a full rebuild with:

```bash
dbt build --select fct_trips --full-refresh
```

Do this any time the model's logic changes, not just when something looks visibly wrong. A subtle bug fix with no full refresh means your old rows are quietly still wrong.

## Other incremental strategies

`merge` is the right fit here because a trip can, in principle, need to be corrected after it's already landed. DuckDB also supports `append` (just insert, no matching — fastest, but can't fix or dedupe existing rows), `delete+insert`, and `microbatch` (splits the build into time-based batches using an `event_time` column, `batch_size`, and `begin` config — built for datasets large enough that even "just the new rows" is still a lot of rows). None of these are a strict upgrade over `merge`; which one is right depends on whether late-arriving corrections are possible and how large each incremental batch actually is.

## Source freshness

Incremental models answer "how much do I rebuild." Source freshness answers a different question: "is the upstream data stale?" That's configured once, on the source itself:

```yaml
config:
  freshness:
    warn_after: {count: 24, period: hour}
    error_after: {count: 48, period: hour}
```

with each table pointing at the column that represents when a row was loaded:

```yaml
- name: green_tripdata
  config:
    loaded_at_field: lpep_pickup_datetime
```

Check it with:

```bash
dbt source freshness
```

dbt compares the most recent value in `loaded_at_field` against the current time. Past 24 hours, you get a warning; past 48, an error. Without both `warn_after`/`error_after` and a usable `loaded_at_field`, dbt has nothing to compare against and silently skips the freshness check for that table — so this is a case where a missing config fails open, not closed. Worth checking for, not just assuming it's covered.
