-- int_studies_categorized.sql
--
-- Business-logic layer on top of stg_studies: adds the derived
-- categorizations each of the three analytical questions actually needs,
-- so the marts/analysis layer can stay simple aggregation rather than
-- repeating CASE logic in every downstream query.

with staged as (

    select * from {{ ref('stg_studies') }}

),

categorized as (

    select
        *,

        -- Question 1: termination/outcome classification.
        -- TERMINATED and WITHDRAWN both represent a trial stopping
        -- before reaching its planned conclusion -- grouped together as
        -- "stopped early" since the analytical question is about
        -- failure/attrition broadly, not the specific administrative
        -- distinction between the two statuses.
        case
            when overall_status in ('TERMINATED', 'WITHDRAWN', 'SUSPENDED') then 'STOPPED_EARLY'
            when overall_status = 'COMPLETED' then 'COMPLETED'
            when overall_status in ('RECRUITING', 'NOT_YET_RECRUITING',
                                      'ACTIVE_NOT_RECRUITING', 'ENROLLING_BY_INVITATION') then 'ACTIVE_OR_PENDING'
            else 'UNKNOWN_OTHER'
        end as outcome_category,

        -- Question 2: phase classification, with EARLY_PHASE1 grouped
        -- with PHASE1 (both represent genuine early-stage interventional
        -- trials -- the distinction matters clinically but not for this
        -- project's phase-classified vs. not question), and NA/
        -- NO_PHASES_FIELD kept as their already-distinct categories from
        -- staging.
        case
            when primary_phase in ('PHASE1', 'EARLY_PHASE1') then 'PHASE1'
            when primary_phase = 'PHASE2' then 'PHASE2'
            when primary_phase = 'PHASE3' then 'PHASE3'
            when primary_phase = 'PHASE4' then 'PHASE4'
            when primary_phase = 'NA' then 'NA'
            when primary_phase = 'NO_PHASES_FIELD' then 'NO_PHASES_FIELD'
            else 'OTHER'
        end as phase_group,

        -- Question 3: duration and year-cohort fields
        date_diff(completion_date, start_date, day) as trial_duration_days,
        extract(year from start_date) as start_year

    from staged

)

select * from categorized
