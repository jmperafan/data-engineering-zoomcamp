# Data Quality and Model Contracts

## Overview

Real data is never as clean as a schema diagram suggests. The 2026 NYC taxi data has negative fares, trips that end before they start, and vendor codes nobody mapped. This unit uses those actual problems, not hypothetical ones, to cover dbt's testing toolkit end to end: finding issues, writing tests that catch them, fixing the data, and locking down a model's shape with contracts.

## Finding problems before you test for them

Before writing a test, you need to know what you're testing for. [`analyses/trips_data_quality.sql`](taxi_rides_ny/analyses/trips_data_quality.sql) is a diagnostic query against the raw sources, counting how many rows have each of three known issues. An `analyses/` file compiles but is never built as a model — it's meant to be run by hand:

```bash
dbt compile --select trips_data_quality
```

then run the compiled SQL (in `target/compiled/.../trips_data_quality.sql`) yourself. This is the ad-hoc, exploratory step that comes before you commit to a fix.

## Generic tests

Most of this project's tests are generic tests: reusable checks declared in YAML against a column. Four ship with dbt: `unique`, `not_null`, `accepted_values`, and `relationships`. `dim_zones` uses two of them on its key column:

```yaml
- name: location_id
  data_tests:
    - unique
    - not_null
```

and `fct_trips` uses `relationships` to confirm every `pickup_location_id` actually exists in `dim_zones` — catching exactly the kind of broken foreign key that would otherwise silently turn into a blank zone name on a dashboard:

```yaml
- name: pickup_location_id
  data_tests:
    - relationships:
        arguments:
          to: ref('dim_zones')
          field: location_id
```

Generic tests are the right tool when the rule is a property of a column in general. When the rule is specific to this dataset's quirks, you need a singular test instead.

## Singular tests: catching this dataset's real problems

[`stg_green_tripdata.sql`](taxi_rides_ny/models/staging/stg_green_tripdata.sql) and [`stg_yellow_tripdata.sql`](taxi_rides_ny/models/staging/stg_yellow_tripdata.sql) filter out two real issues the diagnostic above surfaces:

```sql
where
    vendorid is not null
    and fare_amount >= 0
    and lpep_dropoff_datetime >= lpep_pickup_datetime
```

A filter you add once can regress — someone refactors the model later and drops a line without realizing why it was there. [`tests/assert_no_negative_fares.sql`](taxi_rides_ny/tests/assert_no_negative_fares.sql) and [`tests/assert_dropoff_after_pickup.sql`](taxi_rides_ny/tests/assert_dropoff_after_pickup.sql) are singular tests: plain `select` statements that are expected to return zero rows. If either filter ever regresses, the corresponding test starts returning rows and `dbt build` fails:

```sql
select vendor_id, pickup_datetime, fare_amount
from {{ ref('stg_green_tripdata') }}
where fare_amount < 0

union all

select vendor_id, pickup_datetime, fare_amount
from {{ ref('stg_yellow_tripdata') }}
where fare_amount < 0
```

Singular tests are the right tool exactly here: a business rule specific to this data, not a generic property of a column.

## A bug a test would have caught

[`get_vendor_data.sql`](taxi_rides_ny/macros/get_vendor_data.sql) maps `vendor_id` to a readable name with a `case` statement built from a small Jinja dictionary covering vendor IDs 1, 2, and 4. Before this unit's fixes, that `case` had no `else` branch. Any other vendor ID — and the real TLC data does have them — fell through to `null`, and nothing in the project's tests was checking `dim_vendors.vendor_name` for nulls. That's a silent failure: the build succeeds, the dashboard just quietly shows a blank vendor name.

The fix is two lines: an `else 'Unknown Vendor'` in the macro, and a test that makes sure this can't happen again unnoticed:

```yaml
- name: vendor_name
  data_tests:
    - not_null
```

The lesson isn't the specific bug. It's that a green build doesn't mean your data is correct — it means your data passed the tests you happened to write. Every mapping, every `case` statement, every join is a candidate for a test that would catch it going quietly wrong.

## Unit tests: testing logic before it touches real data

Generic and singular tests both run against data that's already been built. Unit tests run against made-up fixture rows, before you build anything — useful for exactly the staging filters above, where you want to prove the logic is right without needing real bad data to exist in your warehouse yet:

```yaml
unit_tests:
  - name: test_stg_green_tripdata_filters_bad_rows
    model: stg_green_tripdata
    given:
      - input: source('raw', 'green_tripdata')
        rows:
          - {vendorid: 1, lpep_pickup_datetime: "2019-01-05 10:00:00", lpep_dropoff_datetime: "2019-01-05 10:20:00", fare_amount: 10.0}
          - {vendorid: 2, lpep_pickup_datetime: "2019-01-05 11:00:00", lpep_dropoff_datetime: "2019-01-05 11:15:00", fare_amount: -5.0}
          - {vendorid: 1, lpep_pickup_datetime: "2019-01-06 10:00:00", lpep_dropoff_datetime: "2019-01-06 09:00:00", fare_amount: 12.0}
          - {vendorid: null, lpep_pickup_datetime: "2019-01-07 10:00:00", lpep_dropoff_datetime: "2019-01-07 10:10:00", fare_amount: 5.0}
    expect:
      rows:
        - {vendor_id: 1, fare_amount: 10.0}
```

Four fake input rows, each breaking a different rule, and one expected output row: only the clean one survives. Run it on its own with:

```bash
dbt test --select test_type:unit
```

A good rule of thumb for when to reach for a unit test over a data test: if the thing you're checking is "does this transformation logic do what I think it does," write a unit test with fixtures you control. If it's "is the data I actually built correct," write a generic or singular test against the real model.

## Model contracts

`fct_trips` is the one model in this project with a contract enforced:

```yaml
config:
  contract:
    enforced: true
```

A contract requires every column to declare a `name` and a `data_type`, and it only applies to `table` and `incremental` models. Once enforced, dbt checks the model's actual output against that declared shape before it ever lands in the warehouse. Rename a column, change its type, or drop one, and the build fails immediately with a clear error — instead of the shape just silently changing and breaking whatever queries this table downstream. For a model like `fct_trips`, that other dashboards and reports likely already depend on, that's the difference between a loud failure in CI and a confused stakeholder two weeks later asking why their numbers look different.

## dbt lint

Unit 1 introduced `dbt lint` as a batteries-included part of Fusion. This is where it earns its place in your routine: run it alongside `dbt test` as part of reviewing any model change, not just once at setup.

```bash
dbt lint
```

Tests check whether your data is correct. Linting checks whether your SQL is written the way your project expects it to be — consistent style, no footguns. Neither one substitutes for the other.

## A note on AI-assisted changes

If you use an AI assistant to draft a model change, treat it like a pull request from someone who's never seen this specific dataset's quirks: the tests, the contract, and the lint check above are exactly what should catch a change that looks plausible but breaks the vendor mapping, the grain, or a column's type.
