-- stg_studies.sql
--
-- Flattens protocolSection's nested modules (identification, status,
-- sponsor, design) into clean, typed columns -- one row per study. This
-- is the real ETL work: the raw table is nested JSON-as-STRUCT (from
-- BigQuery's --autodetect load), and this model is what turns it into
-- something an analyst can actually query without fighting dot-notation
-- and array-handling in every downstream query.
--
-- Arrays (phases, conditions) are handled two ways here: a single
-- "primary" value pulled out for simple filtering/grouping in this
-- study-level table, plus the full array preserved as its own column
-- for anything that needs the complete list. A dedicated bridge table
-- for conditions/interventions (many-to-many) belongs in the
-- intermediate layer, not here -- this model stays at "one row per
-- study" grain deliberately.

with source as (

    select * from {{ source('clinical_trials_raw', 'raw_studies') }}

),

flattened as (

    select
        -- Identification
        protocolSection.identificationModule.nctId as nct_id,
        protocolSection.identificationModule.briefTitle as brief_title,

        -- Status
        protocolSection.statusModule.overallStatus as overall_status,
        safe_cast(protocolSection.statusModule.startDateStruct.date as date) as start_date,
        safe_cast(protocolSection.statusModule.completionDateStruct.date as date) as completion_date,
        safe_cast(protocolSection.statusModule.studyFirstSubmitDate as date) as study_first_submit_date,

        -- Sponsor
        protocolSection.sponsorCollaboratorsModule.leadSponsor.name as lead_sponsor_name,
        protocolSection.sponsorCollaboratorsModule.leadSponsor.class as lead_sponsor_class,

        -- Design: phases is a repeated field -- take the first as the
        -- "primary" phase for simple grouping, but keep the full array too.
        -- A genuinely empty array means no phases field at all (usually an
        -- observational study); an array containing the literal string "NA"
        -- means an interventional study exists but no phase applies --
        -- these are different things and get labeled distinctly, not
        -- collapsed into one "unknown" bucket.
        protocolSection.designModule.phases as phases_array,
        case
            when array_length(protocolSection.designModule.phases) = 0 then 'NO_PHASES_FIELD'
            else protocolSection.designModule.phases[offset(0)]
        end as primary_phase,
        case
            when array_length(protocolSection.designModule.phases) = 0 then false
            when protocolSection.designModule.phases[offset(0)] = 'NA' then false
            else true
        end as is_phase_classified,

        safe_cast(protocolSection.designModule.enrollmentInfo.count as int64) as enrollment_count,

        -- Conditions -- kept as an array here; a proper bridge table for
        -- condition-level analysis is an intermediate-layer concern
        protocolSection.conditionsModule.conditions as conditions_array

    from source

)

select * from flattened
