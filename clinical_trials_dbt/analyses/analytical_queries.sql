-- analytical_queries.sql
--
-- The analytical showcase for this project -- three questions, each
-- answered directly against fct_studies, using window functions and
-- multi-step CTEs rather than single flat aggregations.
--
-- Lives in dbt's built-in analyses folder: these queries get compiled
-- with full ref()/Jinja support (the ref function calls below resolve
-- to the correct fully-qualified table name) but are never materialized
-- as a table or view themselves -- exactly right for documented,
-- ad-hoc analysis SQL that isn't part of the persisted data model.
--
-- To run: run dbt compile, then find the resolved SQL (with the ref
-- calls swapped for the real table name) at
-- target/compiled/clinical_trials_dbt/analyses/analytical_queries.sql
-- -- copy that into the BigQuery console to actually execute it.


-- ============================================================
-- QUESTION 1: Trial termination and failure patterns
-- ============================================================
-- What fraction of AD trials terminate early, and does this vary by
-- sponsor type or phase? Is trial size (enrollment) related to
-- termination risk?

with outcomes_by_sponsor_phase as (

    select
        lead_sponsor_class,
        phase_group,
        count(*) as total_trials,
        countif(outcome_category = 'STOPPED_EARLY') as stopped_early_count,
        round(countif(outcome_category = 'STOPPED_EARLY') / count(*) * 100, 1) as stopped_early_pct,
        avg(enrollment_count) as avg_enrollment

    from {{ ref('fct_studies') }}
    where outcome_category in ('STOPPED_EARLY', 'COMPLETED')  -- exclude still-active trials -- outcome isn't known yet for those
    group by lead_sponsor_class, phase_group

),

ranked as (

    -- Window function: rank each phase_group's termination rate within
    -- each sponsor class, to surface the highest-risk combinations
    -- without a separate query per sponsor type.
    select
        *,
        rank() over (
            partition by lead_sponsor_class
            order by stopped_early_pct desc
        ) as termination_rank_within_sponsor_class

    from outcomes_by_sponsor_phase
    where total_trials >= 5  -- avoid ranking noise from tiny groups

)

select *
from ranked
order by lead_sponsor_class, termination_rank_within_sponsor_class;


-- ============================================================
-- QUESTION 2: Phase-classified vs. non-phase trial characterization,
-- and whether the split shifts over time
-- ============================================================

with yearly_split as (

    select
        start_year,
        countif(is_phase_classified) as phase_classified_count,
        countif(not is_phase_classified) as non_phase_count,
        count(*) as total_count,
        round(countif(is_phase_classified) / count(*) * 100, 1) as pct_phase_classified

    from {{ ref('fct_studies') }}
    where start_year is not null
    group by start_year

),

with_trend as (

    -- Window function: year-over-year change in the phase-classified
    -- share, to see whether the field is trending toward more or fewer
    -- classic drug trials vs. observational/other study types.
    select
        *,
        pct_phase_classified - lag(pct_phase_classified) over (order by start_year) as yoy_pct_point_change

    from yearly_split

)

select *
from with_trend
order by start_year;


-- Companion breakdown: how do phase-classified vs. non-phase trials
-- differ on other characteristics (sponsor type, enrollment size)?
select
    is_phase_classified,
    lead_sponsor_class,
    count(*) as trial_count,
    avg(enrollment_count) as avg_enrollment,
    avg(trial_duration_days) as avg_duration_days

from {{ ref('fct_studies') }}
group by is_phase_classified, lead_sponsor_class
order by is_phase_classified, trial_count desc;


-- ============================================================
-- QUESTION 3: Trial duration trends over time
-- ============================================================
-- Among trials with both start and completion dates, how has median
-- time-to-completion trended by start-year cohort?

with duration_by_year as (

    select
        start_year,
        count(*) as trial_count,
        -- Median via APPROX_QUANTILES -- used here as a plain aggregate
        -- under GROUP BY (not a window function), returning an array of
        -- quantile boundaries; requesting 2 quantiles returns
        -- [min, median, max], so offset(1) pulls the median.
        approx_quantiles(trial_duration_days, 2)[offset(1)] as median_duration_days,
        avg(trial_duration_days) as mean_duration_days

    from {{ ref('fct_studies') }}
    where trial_duration_days is not null
      and trial_duration_days > 0  -- guards against any data-entry date inversions
      and start_year is not null
    group by start_year

),

with_trend as (

    select
        *,
        median_duration_days - lag(median_duration_days) over (order by start_year) as yoy_median_change_days

    from duration_by_year
    where trial_count >= 5  -- avoid noisy early/sparse years skewing the trend read

)

select *
from with_trend
order by start_year;
