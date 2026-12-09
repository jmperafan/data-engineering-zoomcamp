# Setting Up dbt and DuckDB

## Overview

dbt handles the "T" in ELT: it turns raw tables into tested, documented, version-controlled SQL models. This module uses dbt together with DuckDB, an in-process analytical database that runs entirely on your machine. That combination means you can build a real analytics engineering project with no cloud warehouse, no cloud account, and no cost.

## Which dbt

dbt Labs' current generation is **dbt v2**, built on a Rust engine called **Fusion**. It's a single binary with a built-in DuckDB adapter: one install, no separate adapter package, and no warehouse account required to build, test, or document locally. This module uses dbt v2 exclusively.

If you come across older material that says `pip install dbt-duckdb` or talks about "dbt Core", that's the previous generation, **dbt v1**. It's still fully supported and some companies still run it, but it isn't what this module teaches. The two don't mix in one Python environment, so don't install both.

Install dbt:

```bash
pip install dbt
```

Confirm it installed the right generation:

```bash
dbt --version
```

You should see `dbt v2` in the output.

## The companion project

This module's dbt project lives in [`taxi_rides_ny/`](taxi_rides_ny/). A few files worth knowing before you touch anything:

- `dbt_project.yml` — the project's root config: name, default materializations per folder, and `require-dbt-version` (pinned to v2 here, so the project refuses to run on the older generation by mistake)
- `profiles.yml` (in `~/.dbt/`, not in the project) — how dbt connects to your DuckDB file. You'll create this in the setup guide below
- `models/staging/sources.yml` — declares the raw tables this project reads
- `models/` — your transformation layers: `staging/`, `intermediate/`, and `marts/`

## Setting up your environment

Follow [the local setup guide](setup/local_setup.md) step by step: installing dbt, configuring your DuckDB profile, loading the 2026 NYC taxi data, and verifying the connection. It also covers the official dbt VS Code extension, which is built for Fusion and gives you autocomplete, inline errors, and lineage visualization as you write models.

## Verifying your setup

A few commands to know from day one, all run from inside `taxi_rides_ny/`:

```bash
dbt debug      # checks your profile and database connection
dbt parse      # checks your project's YAML and Jinja for errors, without touching the database
dbt compile    # resolves ref() and source() calls and renders the final SQL
dbt lint       # Fusion's built-in SQL linter, no extra install or config needed
```

`dbt lint` is worth calling out: it's a native part of dbt v2, not a separate tool you bolt on. You'll use it again in the data quality module.

## Optional: trying the Fusion-only extras

Everything above is required for this module. Fusion also ships a couple of extra, genuinely new capabilities that are worth a look if you're curious, though neither is needed for the homework:

- **Column-level lineage**: run `dbt compile --generate-info-schema --static-analysis strict`, then `dbt show --info column_lineage` to see, column by column, where each field in a model actually comes from.
- **The dbt VS Code extension's lineage tab**: right-click a model and choose "dbt: View Lineage" to see the same thing visually (switch to Editor mode if you're using Cursor's Agent mode — the lineage tab only renders there).

Trying these doesn't require a paid plan. A free dbt account unlocks a few platform-connected features elsewhere in the ecosystem (like dbt Wizard), but nothing in this module needs one.
