-- fct_studies.sql
--
-- The final, analysis-ready fact table -- one row per Alzheimer's
-- clinical trial. This is a thin pass-through from int_studies_categorized
-- rather than adding new logic: the marts layer exists as a deliberate,
-- named "this is the stable, consumable output" boundary, separate from
-- the business-logic layer above it, even when (as here) that boundary
-- doesn't require much transformation of its own. Analysts and BI tools
-- should query this table, not stg_ or int_ models directly.

select
    nct_id,
    brief_title,
    overall_status,
    outcome_category,
    lead_sponsor_name,
    lead_sponsor_class,
    primary_phase,
    phase_group,
    is_phase_classified,
    enrollment_count,
    start_date,
    start_year,
    completion_date,
    trial_duration_days,
    conditions_array

from {{ ref('int_studies_categorized') }}
