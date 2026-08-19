"""
Explore neurological clinical trials data from ClinicalTrials.gov API v2.

Pure local Python, no cloud, no Docker, no Spark -- just `requests`.
Goal: understand real volume, field completeness, and structure for a
few candidate neurological condition scopes, BEFORE committing to a
specific focus area or designing analytical questions.

Run with: python explore_neuro_trials.py
Requires: pip install requests
"""

import json
import time
import requests

BASE_URL = "https://clinicaltrials.gov/api/v2/studies"

# Candidate neurological condition scopes to compare -- broad umbrella
# term first, then a few specific well-known categories. Comparing counts
# across these helps pick a scope that's substantial enough to be
# interesting but focused enough to stay manageable (avoiding "cancer" -
# level breadth, per your call).
CANDIDATE_QUERIES = {
    "neurological disorders (broad)": "neurological disorders",
    "Alzheimer's disease": "Alzheimer's disease",
    "Parkinson's disease": "Parkinson's disease",
    "multiple sclerosis": "multiple sclerosis",
    "epilepsy": "epilepsy",
    "stroke": "stroke",
    "migraine": "migraine",
    "autism spectrum disorder": "autism spectrum disorder",
    "ALS (amyotrophic lateral sclerosis)": "amyotrophic lateral sclerosis",
}


def get_total_count(condition_query: str) -> int:
    """Fetches just the total count for a condition query, not the records themselves."""
    params = {
        "query.cond": condition_query,
        "pageSize": 1,
        "countTotal": "true",
        "format": "json",
    }
    resp = requests.get(BASE_URL, params=params, timeout=30)
    resp.raise_for_status()
    data = resp.json()
    return data.get("totalCount", 0)


def fetch_sample(condition_query: str, n: int = 30) -> list:
    """Fetches a small sample of full study records for structural inspection."""
    params = {
        "query.cond": condition_query,
        "pageSize": n,
        "format": "json",
    }
    resp = requests.get(BASE_URL, params=params, timeout=30)
    resp.raise_for_status()
    return resp.json().get("studies", [])


def summarize_sample(studies: list, label: str):
    """Prints field-completeness and distribution diagnostics for a sample."""
    print(f"\n--- Sample summary: {label} ({len(studies)} studies) ---")

    statuses, phases, sponsor_classes = [], [], []
    missing_completion_date = 0
    missing_enrollment = 0

    for s in studies:
        proto = s.get("protocolSection", {})
        status_mod = proto.get("statusModule", {})
        design_mod = proto.get("designModule", {})
        sponsor_mod = proto.get("sponsorCollaboratorsModule", {})

        statuses.append(status_mod.get("overallStatus", "UNKNOWN"))
        phase_list = design_mod.get("phases", [])
        if not phase_list:
            phases.append("NO_PHASES_FIELD")   # likely observational study -- phases doesn't apply at all
        else:
            phases.append(phase_list[0])   # could be an actual phase (PHASE1-4) or the literal value "NA" (interventional, but no applicable phase)

        lead_sponsor = sponsor_mod.get("leadSponsor", {})
        sponsor_classes.append(lead_sponsor.get("class", "UNKNOWN"))

        if not status_mod.get("completionDateStruct", {}).get("date"):
            missing_completion_date += 1
        if not design_mod.get("enrollmentInfo", {}).get("count"):
            missing_enrollment += 1

    def counts(items):
        out = {}
        for item in items:
            out[item] = out.get(item, 0) + 1
        return dict(sorted(out.items(), key=lambda kv: -kv[1]))

    print("Status distribution:", counts(statuses))
    print("Phase distribution:", counts(phases))
    print("Sponsor class distribution:", counts(sponsor_classes))
    print(f"Missing completion date: {missing_completion_date} / {len(studies)}")
    print(f"Missing enrollment count: {missing_enrollment} / {len(studies)}")


if __name__ == "__main__":
    print("=" * 60)
    print("STEP 1: Comparing total counts across candidate scopes")
    print("=" * 60)

    counts_by_query = {}
    for label, query in CANDIDATE_QUERIES.items():
        try:
            total = get_total_count(query)
            counts_by_query[label] = total
            print(f"{label:45s} {total:>8,} studies")
        except requests.RequestException as e:
            print(f"{label:45s} ERROR: {e}")
        time.sleep(0.5)  # be a considerate API citizen -- no documented rate limit, but no need to hammer it

    print("\n" + "=" * 60)
    print("STEP 2: Sampling the most promising scope(s) for structure")
    print("=" * 60)
    print("Edit CANDIDATE_QUERIES above or the line below once you've seen")
    print("the counts and picked a scope worth inspecting more closely.\n")

    # Adjust this to whichever scope from Step 1 looks like the right size --
    # not too small to be uninteresting, not so large it approaches "cancer"-scale breadth.
    # Set to Alzheimer's disease: ties directly to prior thesis work (AD mouse model,
    # single-cell RNA-seq), and 4,214 studies is a well-sized, focused scope.
    SCOPE_TO_INSPECT = "Alzheimer's disease"

    sample = fetch_sample(CANDIDATE_QUERIES[SCOPE_TO_INSPECT], n=60)
    summarize_sample(sample, SCOPE_TO_INSPECT)

    # Save the raw sample locally for structural review -- small, just for inspection
    with open("sample_studies.json", "w") as f:
        json.dump(sample, f, indent=2)
    print(f"\nSaved raw sample to sample_studies.json ({len(sample)} studies) for structural review.")
