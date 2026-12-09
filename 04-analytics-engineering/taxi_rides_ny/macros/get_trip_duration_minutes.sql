{#
    Calculate trip duration in minutes from pickup and dropoff timestamps.

    Uses dbt's built-in datediff macro rather than DuckDB's date_diff(),
    so the calculation stays correct if this project ever moves off DuckDB.

    Returns: Trip duration as a numeric value in minutes
#}

{% macro get_trip_duration_minutes(pickup_datetime, dropoff_datetime) %}
    {{ dbt.datediff(pickup_datetime, dropoff_datetime, 'minute') }}
{% endmacro %}
