#!/usr/bin/env python3
"""Retry a GitHub runner acquisition failure, never a failure inside a job."""
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import urlencode

MAX_RETRIES = 2  # The initial run is attempt 1. Manual retries count too.
FAILED = {"failure", "cancelled", "timed_out"}
# Match the scheduler's reason, independent of runner type, label, OS or job name.
# A bare cancellation, queue delay or "Internal server error" is ambiguous.
UNASSIGNED = re.compile(
    r"\bjob was not (?:acquired by|assigned to) (?:(?:a|any) )?runner\b"
    r"|\btimed out (?:while )?waiting for (?:a |an )?(?:available )?runner\b",
    re.IGNORECASE,
)


def get(path, *, pages=False):
    args = ["gh", "api", path]
    if pages:
        args += ["--paginate", "--slurp"]
    return json.loads(subprocess.check_output(args, timeout=60))


def unassigned(repo, job):
    # GitHub sets started_at to the queue time even when it never assigned a VM.
    if (job["status"] != "completed" or job["conclusion"] not in FAILED
            or job["steps"] or job["runner_id"] or job["runner_name"]):
        return False
    check_id = job["check_run_url"].rsplit("/", 1)[-1]
    if not check_id.isdecimal():
        raise ValueError("Invalid check run ID")
    pages = get(f"repos/{repo}/check-runs/{check_id}/annotations?per_page=100", pages=True)
    return any(a["annotation_level"] == "failure" and UNASSIGNED.search(a["message"])
               for page in pages for a in page)


def still_current(base, run):
    # An old retry can cancel a newer build in the branch's concurrency group.
    if run["head_branch"]:
        query = urlencode({"branch": run["head_branch"], "event": run["event"], "per_page": 1})
        latest = get(f"{base}/workflows/{run['workflow_id']}/runs?{query}")["workflow_runs"]
        if not latest or latest[0]["id"] != run["id"]:
            return False
    # Someone may already have retried manually, even on the same commit.
    current = get(f"{base}/runs/{run['id']}")
    return all(current[key] == run[key] for key in
               ("id", "run_attempt", "head_sha", "workflow_id", "status", "conclusion"))


def retry(repo, run):
    attempt = run["run_attempt"]
    if (run["status"] != "completed" or run["conclusion"] not in FAILED
            or not 1 <= attempt <= MAX_RETRIES):
        print("Run is ineligible or the retry limit was reached.")
        return
    run_id = run["id"]
    base = f"repos/{repo}/actions"
    pages = get(f"{base}/runs/{run_id}/attempts/{attempt}/jobs?per_page=100", pages=True)
    jobs = (job for page in pages for job in page["jobs"])
    # Rerunning one job starts a new attempt with fresh job IDs. If several
    # machines were unavailable, give the oldest outstanding failure priority.
    for job in sorted(jobs, key=lambda j: j.get("completed_at") or ""):
        if (job["run_id"] != run_id or job["run_attempt"] != attempt
                or job["head_sha"] != run["head_sha"] or not unassigned(repo, job)):
            continue
        if not still_current(base, run):
            print(f"Run {run_id} was superseded or already retried.")
            return
        job_id = job["id"]
        print(f"Retrying unassigned job {job_id} in run {run_id} (attempt {attempt}).", flush=True)
        subprocess.run(["gh", "api", "--method", "POST", f"{base}/jobs/{job_id}/rerun"],
                       check=True, timeout=60)
        return
    print(f"No runner acquisition failure in run {run_id} attempt {attempt}.")


if __name__ == "__main__":
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    retry(os.environ["GITHUB_REPOSITORY"], event["workflow_run"])
