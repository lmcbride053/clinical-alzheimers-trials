# Alzheimer's Clinical Trials Data Pipeline & Analytics

An ETL pipeline and SQL analytics layer built on real-world clinical trial data, examining how Alzheimer's disease drug development has evolved: where trials fail, how the field's research mix has shifted, and whether trials are getting faster.

Built to demonstrate cloud data warehousing, schema-first transformation with dbt, and advanced analytical SQL — grounded in a biomedical domain (single-cell/neurodegenerative disease research background).

## The story, in three questions

1. **Where do Alzheimer's trials fail?** Industry-sponsored trials show a "Phase 3 valley of death" — termination rate climbs steadily from Phase 1 (11.5%) through Phase 2 (24.4%) to Phase 3 (35.3%), the highest of any phase, before dropping at Phase 4 (survivorship — only approved drugs get there). Academic-sponsored trials show the opposite shape, peaking at Phase 1 (18.6%) — plausibly a funding-lapse failure mode rather than an efficacy one.
2. **Is the field still running classic drug trials?** The share of phase-classified interventional trials has declined substantially, from ~60–67% in 2006–2009 to a sustained 25–36% from 2016 onward. Non-phase (observational) trials also enroll 15–35x more participants than interventional ones — intuitive once you consider observational studies just track people rather than dose and monitor them.
3. **Are trials getting faster?** Median trial duration has roughly halved since its 2010–2014 peak (~1,800–2,200 days) to 641–655 days by 2024–2025 — and this holds even after controlling for the phase-classification mix shift in Q2, so it's a real, separate trend.

Read together: drug development struggles hardest at the expensive, definitive Phase 3 stage → the field has shifted toward more observational/biomarker research over the same period → and the trials that do run have gotten meaningfully faster. Full queries and caveats (small-sample sponsor classes, sparse early/tail years) are documented inline in `analytical_queries.sql`.

## Data source

[ClinicalTrials.gov API v2](https://clinicaltrials.gov/data-api/api) — the U.S. National Library of Medicine's public registry. No auth required. Scoped to Alzheimer's disease studies (~4,214 records) rather than the full 500,000+ study registry, to keep the analysis focused.

## Architecture

```
ClinicalTrials.gov API (JSON, nested)
        │
        ▼
Python extraction script  →  alzheimers_trials_raw.ndjson
        │
        ▼
BigQuery — clinical_trials_raw (raw JSON loaded as-is)
        │
        ▼
dbt models — clinical_trials_dbt
    staging/       flatten nested JSON → one clean table per study
    intermediate/  business-logic categorization (outcome, phase, duration)
    marts/         fct_studies — the stable, analysis-ready fact table
        │
        ▼
Analytical SQL layer (analyses/analytical_queries.sql)
    window functions, multi-step CTEs → the three questions above
```

## Repo structure

```
├── extract_alzheimers_trials.py      # API extraction → NDJSON
├── explore_neuro_trials.py           # ad-hoc data exploration
├── alzheimers_trials_raw.ndjson      # raw extracted data
├── clinical_trials_dbt/
│   ├── models/
│   │   ├── staging/stg_studies.sql           # flatten raw JSON
│   │   ├── intermediate/int_studies_categorized.sql  # outcome/phase/duration logic
│   │   └── marts/fct_studies.sql             # final fact table
│   ├── analyses/analytical_queries.sql        # the three analytical questions
│   └── dbt_project.yml
```

## Data model

- **`stg_studies`** — one row per study, flattened from BigQuery's nested `protocolSection` STRUCT (identification, status, sponsor, design). Phase arrays are handled deliberately: a genuinely empty phases array (`NO_PHASES_FIELD`, typically observational studies) is kept distinct from an array containing the literal `NA` (an interventional study with no applicable phase).
- **`int_studies_categorized`** — adds the derived categories each analytical question needs: `outcome_category` (STOPPED_EARLY / COMPLETED / ACTIVE_OR_PENDING), `phase_group`, and duration/year-cohort fields.
- **`fct_studies`** — the stable, query-ready fact table. All analysis and BI tooling should query this table, not `stg_` or `int_` models directly.

dbt tests enforce `not_null` and `unique` on `nct_id` and `not_null`/`accepted_values` on key categorical fields across all three layers.

## Running it

**Requirements:** Python 3, `pip install requests`, a Google Cloud project with BigQuery enabled, `bq` CLI authenticated, dbt-bigquery.

```bash
# 1. Extract raw data
python extract_alzheimers_trials.py

# 2. Load into BigQuery (raw landing table)
bq load --source_format=NEWLINE_DELIMITED_JSON --autodetect \
    clinical_trials_raw.raw_studies alzheimers_trials_raw.ndjson

# 3. Build the dbt models
cd clinical_trials_dbt
dbt run
dbt test

# 4. Run the analytical queries
dbt compile
# then run target/compiled/clinical_trials_dbt/analyses/analytical_queries.sql
# in the BigQuery console
```

## Tech stack

Python · BigQuery · dbt Core · SQL (window functions, multi-step CTEs, `APPROX_QUANTILES`) · ClinicalTrials.gov API v2

## Possible next steps

- Workflow orchestration (e.g. Airflow) to schedule extraction → load → transform end-to-end
- Extend beyond Alzheimer's to a comparative cross-condition analysis
- Light visualization layer (Looker Studio / Streamlit) on top of `fct_studies`
