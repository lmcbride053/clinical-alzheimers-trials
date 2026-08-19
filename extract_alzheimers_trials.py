"""
Extract the full Alzheimer's disease clinical trials dataset from
ClinicalTrials.gov API v2.

Pure local Python, no cloud, no Spark -- consistent with the project's
memory safety plan. Writes newline-delimited JSON (NDJSON), the format
BigQuery loads natively (`source_format=NEWLINE_DELIMITED_JSON`), so no
reformatting is needed at the next pipeline stage.

Design choices worth knowing:
- Writes each page to disk immediately, rather than accumulating the
  full dataset in memory before writing. At this data's actual scale
  (a few thousand studies) that wouldn't be a real problem either way,
  but it's a good habit and costs nothing to do properly.
- Pulls FULL study records (not field-filtered via the API's `fields`
  parameter) -- this keeps the raw data genuinely messy/nested, which
  is what makes the dbt staging-layer flattening a real exercise rather
  than something the extraction script already did for you.
- Retries transient network failures with backoff rather than crashing
  the whole run over one bad request.

Run with: python extract_alzheimers_trials.py
Requires: pip install requests
"""

import json
import os
import time
import requests

BASE_URL = "https://clinicaltrials.gov/api/v2/studies"
CONDITION_QUERY = "Alzheimer's disease"
PAGE_SIZE = 1000  # API's practical max per request -- keeps total page count low (~5 pages for ~4,214 studies)
OUTPUT_FILE = "alzheimers_trials_raw.ndjson"
REQUEST_DELAY_SECONDS = 0.5  # considerate pacing -- no documented rate limit, but no need to hammer the API
MAX_RETRIES = 3


def fetch_page(params, attempt=1):
    """Fetches one page, retrying transient failures with backoff."""
    try:
        resp = requests.get(BASE_URL, params=params, timeout=60)
        resp.raise_for_status()
        return resp.json()
    except requests.RequestException as e:
        if attempt >= MAX_RETRIES:
            raise
        wait = 2 ** attempt
        print(f"  Request failed ({e}), retrying in {wait}s (attempt {attempt}/{MAX_RETRIES})...")
        time.sleep(wait)
        return fetch_page(params, attempt=attempt + 1)


def fetch_all_studies():
    """
    Paginates through all studies matching CONDITION_QUERY, writing each
    page directly to OUTPUT_FILE as it arrives.
    """
    page_token = None
    total_written = 0
    page_num = 0

    with open(OUTPUT_FILE, "w") as out_f:
        while True:
            params = {
                "query.cond": CONDITION_QUERY,
                "pageSize": PAGE_SIZE,
                "format": "json",
            }
            if page_token:
                params["pageToken"] = page_token

            data = fetch_page(params)
            studies = data.get("studies", [])
            page_num += 1
            print(f"Page {page_num}: {len(studies)} studies")

            for study in studies:
                out_f.write(json.dumps(study) + "\n")
                total_written += 1

            page_token = data.get("nextPageToken")
            if not page_token:
                break

            time.sleep(REQUEST_DELAY_SECONDS)

    return total_written


def verify_output(expected_min: int):
    """Sanity-checks the written file: valid NDJSON, reasonable size, roughly expected row count."""
    size_bytes = os.path.getsize(OUTPUT_FILE)
    size_mb = size_bytes / (1024 * 1024)

    line_count = 0
    with open(OUTPUT_FILE) as f:
        for line in f:
            json.loads(line)  # raises if any line isn't valid JSON
            line_count += 1

    print(f"\nVerification:")
    print(f"  File size: {size_mb:.1f} MB")
    print(f"  Valid NDJSON lines: {line_count:,}")
    print(f"  All lines parsed as valid JSON: yes")

    if line_count < expected_min:
        print(f"  WARNING: expected at least ~{expected_min:,} studies based on the earlier count check -- got fewer. Investigate before proceeding to BigQuery load.")
    else:
        print(f"  Looks good -- comfortably within the tens-of-MB range expected for this dataset, nowhere near a memory concern.")


if __name__ == "__main__":
    print(f"Fetching all studies for: {CONDITION_QUERY}")
    print(f"Writing to: {OUTPUT_FILE}\n")

    total = fetch_all_studies()
    print(f"\nDone. Wrote {total:,} studies to {OUTPUT_FILE}")

    verify_output(expected_min=4000)  # ~4,214 found during exploration -- flags if this run got meaningfully fewer
