#!/usr/bin/env python3
"""Promote successful same-repository push CI artifacts with identical trees."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile
from release_candidate import ARTIFACT, git, matching_tree, unpack_outer, verify, source_version

def api(path):
    return json.loads(subprocess.check_output(["gh", "api", path], timeout=45))

def eligible(run, repository, workflow_id):
    return (
        run.get("event") == "push"
        and run.get("status") == "completed" and run.get("conclusion") == "success"
        and run.get("workflow_id") == workflow_id
        and run.get("path") == ".github/workflows/ci.yml"
        and type(run.get("run_attempt")) is int and run["run_attempt"] >= 1
        and (run.get("head_repository") or {}).get("full_name") == repository
        and (run.get("repository") or {}).get("full_name") == repository
        and (run.get("head_branch") == "main" or str(run.get("head_branch") or "").startswith("fix/"))
        and re.fullmatch(r"[0-9a-f]{40}", run.get("head_sha") or "") is not None
    )

def find_candidate(repository, directory):
    workflow = api(f"repos/{repository}/actions/workflows/ci.yml")
    runs = api(f"repos/{repository}/actions/workflows/ci.yml/runs?event=push&status=success&per_page=100")
    current = git("rev-parse", "HEAD")
    tree = git("rev-parse", "HEAD^{tree}")
    version = source_version()
    for run in runs.get("workflow_runs", []):
        if not eligible(run, repository, workflow["id"]):
            continue
        commit, run_id = run["head_sha"], run["id"]
        try:
            if not matching_tree(commit, current, tree):
                continue
            artifacts = api(f"repos/{repository}/actions/runs/{run_id}/artifacts?per_page=100")
            matches = [a for a in artifacts.get("artifacts", []) if a.get("name") == ARTIFACT and not a.get("expired")]
            if len(matches) != 1:
                continue
            artifact = matches[0]
            if not artifact.get("digest"):
                continue
            with tempfile.TemporaryDirectory() as temp:
                tmp = Path(temp)
                archive = tmp / "artifact.zip"
                candidate = tmp / "candidate"
                candidate.mkdir()
                with archive.open("wb") as f:
                    subprocess.run(["gh", "api", f"repos/{repository}/actions/artifacts/{artifact['id']}/zip"],
                                   stdout=f, check=True, timeout=120)
                unpack_outer(archive, candidate, artifact["digest"])
                manifest = verify(candidate, repository, commit, tree, version, run_id, run["run_attempt"])
                # If a release-only retry reused the successful build from a
                # previous attempt, verify that specific attempt's ARM job.
                attempt = manifest["run_attempt"]
                jobs = api(f"repos/{repository}/actions/runs/{run_id}/attempts/{attempt}/jobs?per_page=100")
                if not any(j.get("name") == "Validate (macos-15)" and j.get("conclusion") == "success" and
                           any(s.get("name") == "Package and record source identity" and s.get("conclusion") == "success"
                               for s in j.get("steps", [])) for j in jobs.get("jobs", [])):
                    raise ValueError("origin ARM build attempt not verified")
                shutil.copytree(candidate, directory)
            return commit, run_id, attempt
        except (OSError, ValueError, KeyError, RuntimeError, zipfile.BadZipFile, subprocess.SubprocessError) as e:
            print(f"Candidate run {run_id} rejected: {e}")
            shutil.rmtree(directory, ignore_errors=True)
    return None

def main():
    result = None
    ref = os.environ["GITHUB_REF"]
    if os.environ["GITHUB_EVENT_NAME"] != "pull_request" and (ref == "refs/heads/main" or ref.startswith("refs/tags/v")):
        try:
            result = find_candidate(os.environ["GITHUB_REPOSITORY"], Path("promoted"))
        except (OSError, ValueError, KeyError, RuntimeError, zipfile.BadZipFile, subprocess.SubprocessError) as e:
            print(f"Promotion unavailable; full validation required: {e}")
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        if result:
            commit, run_id, attempt = result
            print(f"Promoting verified candidate from run {run_id} / {commit}")
            output.write(f"reuse=true\ncommit={commit}\nrun_id={run_id}\nrun_attempt={attempt}\n")
        else:
            print("No eligible identical candidate; running both native tests and Universal build")
            output.write("reuse=false\n")

if __name__ == "__main__":
    main()
