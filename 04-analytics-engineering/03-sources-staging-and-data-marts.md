# Sources, Staging, and Data Marts

## Overview

A dbt project that grows without layers turns into one giant file nobody trusts. This unit covers the three-layer structure [`taxi_rides_ny/`](taxi_rides_ny/) uses — sources, staging, and marts, with an intermediate layer in between — and why each layer exists.

## Declaring sources

Before dbt can reference a raw table, it has to be declared in `models/staging/sources.yml`:

```yaml
sources:
  - name: raw
    database: taxi_rides_ny
    schema: prod
    tables:
      - name: green_tripdata
        config:
          loaded_at_field: lpep_pickup_datetime
      - name: yellow_tripdata
        config:
          loaded_at_field: tpep_pickup_datetime
```

This doesn't create or load anything — the setup guide's Python script does that part, writing straight into DuckDB. Declaring the source just tells dbt where that data lives, so models can reference it with `source('raw', 'green_tripdata')` instead of hardcoding a schema and table name. If the raw table ever moves, you change one line in `sources.yml` instead of every model that reads it.

## Staging: one model per source table

`stg_green_tripdata.sql` and `stg_yellow_tripdata.sql` are the staging layer. The rule for this layer is deliberately narrow: one model per source table, light transforms only.

"Light" means:

- Renaming columns to a consistent convention (`vendorid` → `vendor_id`, `lpep_pickup_datetime` → `pickup_datetime`)
- Casting to consistent types
- Filtering out rows that are unambiguously bad data (covered in the next module, on data quality)

What staging doesn't do: joins, aggregations, or business logic. That's deliberate — staging models are meant to be boring and easy to diff against the source. `dbt_project.yml` materializes the whole `staging/` folder as `view`, so there's no storage cost to keeping them this thin:

```yaml
models:
  taxi_rides_ny:
    staging:
      +materialized: view
```

## Intermediate: combining and enriching

`int_trips_unioned.sql` combines the two staging models into one shape (green and yellow taxis have slightly different source columns — no `ehail_fee` on yellow, for instance — so this is where that gets reconciled with a `union all`).

`int_trips.sql` goes further: it generates the surrogate key, deduplicates, and enriches with the payment type lookup. This is business logic, which is exactly why it doesn't belong in staging.

One deviation from the commonly cited best practice worth knowing: dbt's own style guide suggests intermediate models be `ephemeral` or `view`. This project materializes them as `table`:

```yaml
intermediate:
  +materialized: table
```

That's a deliberate tradeoff for this dataset, not an oversight. `int_trips` runs a window function (`qualify row_number() over (...)`) over the full unioned trip history. As a `view` or `ephemeral` model, that window function would get recomputed, in full, every single time anything downstream references it — including every incremental run of `fct_trips`. Materializing it as a table means it's computed once per build. On a dataset this size, that's the difference between a build that takes seconds and one that recomputes a multi-million-row sort repeatedly. Know the guideline, but don't follow it past the point where it stops paying for itself.

## Marts: business-ready tables

`models/marts/` is what the rest of the business actually queries: `dim_zones`, `dim_vendors`, and `fct_trips`, plus a `reporting/` subfolder for `fct_monthly_zone_revenue` — a mart built specifically for a dashboard, one layer further removed from the raw grain.

Every reference between layers uses `ref()`, never a hardcoded table name:

```sql
from {{ ref('int_trips') }} as trips
left join {{ ref('dim_zones') }} as pz
    on trips.pickup_location_id = pz.location_id
```

`ref()` is what makes `dbt run`/`dbt build` able to figure out the right build order automatically, and it's what makes commands like `dbt build --select +fct_trips` (fct_trips and everything upstream of it) or `dbt build --select fct_trips+` (fct_trips and everything downstream) possible at all.

## Seeing it end to end: column-level lineage

With the layers in place, a natural question is: where does a specific column in `fct_trips` actually come from? Fusion can answer that directly. From inside `taxi_rides_ny/`:

```bash
dbt compile --generate-info-schema --static-analysis strict
dbt show --info column_lineage
```

This traces each output column back through every `ref()` and `source()` call to its origin, and labels each hop as a straight passthrough, a rename, or a real transformation. It's the fastest way to answer "did I just break something upstream?" without reading every model in the chain by hand.
