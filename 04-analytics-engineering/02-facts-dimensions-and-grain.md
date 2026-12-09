# Facts, Dimensions, and Grain

## Overview

Before writing a single line of SQL for a new model, answer one question: what does one row of this table represent? That's the model's **grain**. Get it wrong and every aggregation built on top of it is wrong too, often silently. This unit works through grain, fact tables, and dimension tables using the models already in [`taxi_rides_ny/`](taxi_rides_ny/).

## Defining grain

The grain of `fct_trips` is **one row per taxi trip**. Not "one row per vendor per day", not "one row per pickup zone". A single, specific trip.

That sounds obvious until you look at what actually produces that grain. `int_trips.sql` unions green and yellow trips and generates a key per row:

```sql
{{ dbt_utils.generate_surrogate_key(['u.vendor_id', 'u.pickup_datetime', 'u.pickup_location_id', 'u.service_type']) }} as trip_id
```

A trip has no natural ID in the raw data (no `trip_id` column from the TLC). The grain is defined by this combination of columns, hashed into a surrogate key. If two trips genuinely share the same vendor, pickup time, pickup location, and service type, they'd collide into one `trip_id` — which is exactly why `int_trips.sql` also deduplicates:

```sql
qualify row_number() over(
    partition by vendor_id, pickup_datetime, pickup_location_id, service_type
    order by dropoff_datetime
) = 1
```

The grain and the dedup logic have to agree on the same columns. Change one without the other and you've either got duplicate trips or you're silently dropping real ones.

## Fact tables

`fct_trips` is a **fact table**: one row per event (a trip), full of measurable, additive numbers — `fare_amount`, `tip_amount`, `trip_distance`, `passenger_count`. These are things you sum, average, or count. Fact tables tend to be the largest tables in a project and the ones most worth getting an incremental strategy right for (covered in the next unit).

`fct_monthly_zone_revenue` is also a fact table, just at a coarser grain: one row per pickup zone, per month, per service type. It's built directly from `fct_trips` by aggregating, so its correctness entirely depends on `fct_trips` having the grain it claims to have. If `fct_trips` ever double-counted a trip, every number in `fct_monthly_zone_revenue` would be wrong in a way that's hard to spot just by looking at it.

## Dimension tables

`dim_zones` and `dim_vendors` are **dimension tables**: descriptive attributes you filter and group by, not numbers you sum. `dim_zones` has one row per taxi zone (`location_id`, `borough`, `zone`, `service_zone`); `dim_vendors` has one row per vendor ID.

Both are enforced as unique on their key column:

```yaml
- name: location_id
  data_tests:
    - unique
    - not_null
```

That test isn't decoration. It's the thing standing between you and a fan-out join.

## Avoiding fan-out joins

`fct_trips.sql` joins to `dim_zones` twice — once for the pickup zone, once for the dropoff zone:

```sql
left join {{ ref('dim_zones') }} as pz
    on trips.pickup_location_id = pz.location_id
left join {{ ref('dim_zones') }} as dz
    on trips.dropoff_location_id = dz.location_id
```

This is safe specifically because `dim_zones.location_id` is unique. Each trip joins to exactly one pickup zone row and exactly one dropoff zone row, so the join can't multiply the row count. The grain of `fct_trips` after the join is still one row per trip.

If `dim_zones` ever had two rows for the same `location_id` (a bad seed load, a broken dedup), this join would silently fan out: every trip through that zone would be duplicated once per extra row, inflating every downstream sum without an error anywhere. The `unique` test on `dim_zones.location_id` is what would catch that before it reached a report. This is the general rule: before joining a fact to anything, know whether the thing on the other side of the join is guaranteed unique on the join key. If it isn't tested, it isn't guaranteed.

## Surrogate keys and change over time

`dim_vendors` and `dim_zones` are both simple, mostly-static dimensions here — the real TLC vendor and zone lists don't change often. In a project where a dimension's attributes genuinely change over time (a customer's address, a product's price tier), you'd need to decide whether to overwrite the old value or keep history. That's the slowly changing dimension problem, and dbt's answer to it — snapshots — is worth knowing exists even though this module's dataset doesn't need one.
