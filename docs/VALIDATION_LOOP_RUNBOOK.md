# Validation Loop Runbook — Redshift → Databricks

How to demo the **validation loop**: Devin converts Redshift SQL, proves it
equivalent against live Redshift, and closes the loop when a Databricks recon job
goes red. ~8 minutes. Everything is pre-staged; at most one live click.

Shorter scripts: `RUN_OF_SHOW_4MIN.md` (4 min) and `TALK_TRACK.md` (10–12 min).

## The loop in one picture

```
Redshift (live, demo-wg)  ──federation──►  redshift_src (Databricks foreign catalog)
        │                                          │
  Session 1: assess + backfill ──► migration_demo.core  ──verify──►  counts/sums match
  Session 2: convert ETL ────────► migration_demo.mart  ──recon────► 01 counts / 02 aggregates / 03 row diffs / report parity
        │                                          │
  drift lands in Redshift ──► nightly recon job (220238957207364) goes RED
        └──► notify_devin task POSTs to Devin automation ──► fix session ──► recon GREEN + audit PR
```

Three proof points, each with evidence in a PR:
1. **Backfill parity** — counts, sums, exact AVG and min/max timestamps match live Redshift.
2. **Semantic parity** — converted SQL reproduces Redshift-isms (CHAR padding,
   DECIMAL AVG truncation, DATEDIFF day boundaries); EXCEPT diffs are 0/0.
3. **Continuous parity** — a Databricks job detects drift and Devin remediates
   with no human, then proves green again.

## Current take: migration-run-15 (staged 2026-12-03)

| # | Beat | Artifact | URL |
|---|---|---|---|
| 1 | Source | Redshift query editor (`SELECT COUNT(*) FROM core.orders`: 60,767 at backfill, 61,167 after drift) | https://us-east-1.console.aws.amazon.com/sqlworkbench/home?region=us-east-1#/client |
| 2 | Source | Estate repo, `main` (`sql/` tree) | https://github.com/Cognition-Partner-Workshops/redshift-to-databricks-migration |
| 3 | Assess + backfill | Session 1 | https://partner-workshops.devinenterprise.com/sessions/7c5b8e08de5442de85539d8f9ab88603 |
| 4 | Assess + backfill | PR #56: risk table + verification table vs live Redshift | https://github.com/Cognition-Partner-Workshops/redshift-to-databricks-migration/pull/56 |
| 5 | Target | Catalog Explorer: `migration_demo.core` / `.mart` next to `redshift_src` | https://dbc-8bc9474f-40ae.cloud.databricks.com/explore/data/migration_demo?o=7474651138173478 |
| 6 | Convert + recon | Session 2 | https://partner-workshops.devinenterprise.com/sessions/c475b01fd8cc41c5af6df027ef4957cc |
| 7 | Convert + recon | PR #57: conversion table + recon evidence (run 1 FAIL → fix → green) | https://github.com/Cognition-Partner-Workshops/redshift-to-databricks-migration/pull/57 |
| 8 | Continuous recon | Recon job `redshift-migration-nightly-recon` | https://dbc-8bc9474f-40ae.cloud.databricks.com/jobs/220238957207364?o=7474651138173478 |
| 8a | Continuous recon | Red run after 400 drift orders (`ROW COUNT MISMATCH core.orders: redshift=61167 databricks=60767`) | https://dbc-8bc9474f-40ae.cloud.databricks.com/?o=7474651138173478#job/220238957207364/run/614506309217939 |
| 9 | Continuous recon | Automation "Redshift migration recon failure — auto-remediate" | https://partner-workshops.devinenterprise.com/automations/c7f7cb29571a4d379f46496797f6dc8a |
| 10 | Auto-fix | Fix session (webhook-triggered by the red run) | https://partner-workshops.devinenterprise.com/sessions/27aabe23c782436d9b54278aae5f32a6 |
| 11 | Auto-fix | PR #58: incident report, root cause, before/after | https://github.com/Cognition-Partner-Workshops/redshift-to-databricks-migration/pull/58 |
| 11a | Auto-fix | Green job run Devin re-triggered after the catch-up | https://dbc-8bc9474f-40ae.cloud.databricks.com/?o=7474651138173478#job/220238957207364/run/891149604265353 |

Backup takes if a link misbehaves: run-14 (assessment
[PR #53](https://github.com/Cognition-Partner-Workshops/redshift-to-databricks-migration/pull/53),
conversion [PR #54](https://github.com/Cognition-Partner-Workshops/redshift-to-databricks-migration/pull/54))
and the run-10 auto-fix
[PR #35](https://github.com/Cognition-Partner-Workshops/redshift-to-databricks-migration/pull/35).

## Pre-flight (night before / 30 min before)

1. Redshift is up: `SELECT COUNT(*) FROM core.orders` on `demo-wg`/`demo` returns 60k+.
2. Databricks token works: `curl -H "Authorization: Bearer $DATABRICKS_DEMO_TOKEN" $DATABRICKS_DEMO_HOST/api/2.0/preview/scim/v2/Me` returns 200.
   If it returns 403, create a new PAT (scopes sql, unity-catalog, jobs, secrets,
   workspace) and overwrite the **org** secret `DATABRICKS_DEMO_TOKEN`; the
   auto-fix automation reads the org copy, not a personal one.
3. Recon job schedule is **PAUSED** (so it can't self-heal or spawn sessions early).
4. Pre-open tabs 1–11a in order. Do not show `demo-ops` or this file on screen.
5. Live Run Now only: run `python scripts/drift_loader.py` (from `demo-ops`)
   ~10 min before, with `AWS_DEFAULT_REGION=us-east-1` and the
   `AWS_DEMO_*` keys exported as `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY`.
   Without drift, Run Now comes back green and nothing spawns; with drift it
   spawns a new fix session and audit PR live.

## Script (~8 min)

**0:00 Source (tabs 1–2).** Live Redshift, still ingesting, plus a repo of DDL,
ETL, a PL/pgSQL proc and BI reports full of Redshift-isms. "The data copy isn't
what stalls a takeout; proving every query still returns the same answer is."

**1:00 Assess + backfill (tabs 3–5).** Scroll PR #56's risk table: the top risk is
silent wrong results (`order_status <> 'CANCELLED  '` would add 10,190 cancelled
orders and 9.4M revenue on Databricks). Then the verification table: counts,
sums, min/max timestamps, all matching live Redshift. Flash Catalog Explorer.

**2:30 Validation loop, part 1: semantic parity (tabs 6–7).** PR #57's
conversion table: each Redshift-ism, its Databricks form, and why a literal
translation changes results. Then the recon evidence: the first run FAILED
(1,110 `daily_revenue` rows off by 0.0001 in `avg_order_value`: Redshift
truncates the decimal quotient, Databricks `CAST` rounds). Devin fixed only the
converted `databricks/etl/10`, re-ran, and everything matched, including both
reports.
"Transpilers give you syntax. Reconciliation against the live source is what
lets you cut over."

**4:30 Validation loop, part 2: continuous parity (tabs 8–9).** Migration is a
parallel run; the source keeps moving. The recon job runs nightly on the SQL
warehouse comparing `redshift_src` vs `migration_demo`. Optional live click:
**Run now** → red in ~30s with `ROW COUNT MISMATCH core.orders`. Its
`notify_devin` task POSTs the failure to the Devin automation.

**6:00 Auto-fix (tabs 10–11).** The webhook session proved the converted SQL
correct, found freshness drift (400 new source rows), caught the target up via
federation, re-ran recon to green, and opened an audit PR. No human.

**7:30 Close.** Assessment, conversion and proof in a few sessions; every step
leaves PR evidence; Databricks itself triggers Devin when parity breaks.

## Fallbacks

- Databricks token dead / Run Now fails: skip the click and show the staged red
  run (tab 8a) and the fix session and PR (tabs 10–11).
- Redshift down: recreate Serverless workgroup `demo-wg` (db `demo`, admin
  `demoadmin`, password `REDSHIFT_DEMO_ADMIN_PASSWORD`), then
  `python scripts/seed_redshift.py` and `--verify` (~15 min). Same name keeps the
  same endpoint, so the `redshift_demo` connection still resolves.

## Restaging a fresh take

Run playbook `!rs_demo_stage` with the next run number. Note: catalog
`migration_demo` now holds many other demos' schemas — drop/recreate only its
`core` and `mart` schemas, never the catalog. After the demo, leave the recon job
schedule paused.
