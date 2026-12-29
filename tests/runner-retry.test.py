#!/usr/bin/env python3
"""Replay scheduler outcomes without making GitHub requests."""
from contextlib import ExitStack, redirect_stdout
from io import StringIO
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import retry_runner

REPO = "owner/ChapterBar"
BASE = f"repos/{REPO}/actions"
RUN = dict(id=27, workflow_id=15, run_attempt=1, status="completed", conclusion="failure",
           head_sha="a" * 40, event="push", head_branch="main")
# Run 52524465452 attempt 1 had a failed workflow but a cancelled Intel job.
JOB = dict(id=82, run_id=27, run_attempt=1, head_sha=RUN["head_sha"], status="completed",
           conclusion="cancelled", runner_id=0, runner_name="", steps=[], labels=["macos-15-intel"],
           started_at="2026-12-29T12:51:55Z", check_run_url=f"https://api.github.com/repos/{REPO}/check-runs/82")
ERROR = dict(annotation_level="failure",
             message="The job was not acquired by Runner of type hosted even after multiple attempts")


class RunnerRetryTest(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        self.get = stack.enter_context(patch("retry_runner.get"))
        self.post = stack.enter_context(patch("retry_runner.subprocess.run"))
        stack.enter_context(redirect_stdout(StringIO()))

    def replay(self, *, run=RUN, jobs=None, annotations=None, current=None, latest=27):
        self.post.reset_mock()
        self.get.reset_mock()
        self.get.side_effect = [
            [{"jobs": jobs if jobs is not None else [JOB]}],
            [annotations if annotations is not None else [ERROR]],
            {"workflow_runs": [{"id": latest}]},
            current or run,
        ]
        retry_runner.retry(REPO, run)

    def assert_job_only(self, job_id=82):
        self.post.assert_called_once_with(
            ["gh", "api", "--method", "POST", f"{BASE}/jobs/{job_id}/rerun"], check=True, timeout=60)

    def test_real_outcome_and_runner_types(self):
        for label, kind, conclusion in [
            ("macos-15-intel", "hosted", "cancelled"), ("ubuntu-latest", "hosted", "failure"),
            ("windows-latest", "hosted", "timed_out"), ("custom", "self-hosted", "failure"),
            ("pool", "scale-set", "cancelled"),
        ]:
            with self.subTest(label=label):
                self.replay(jobs=[dict(JOB, labels=[label], conclusion=conclusion)],
                            annotations=[dict(ERROR, message=ERROR["message"].replace("hosted", kind))])
                self.assert_job_only()

    def test_no_runner_is_insufficient(self):
        for reason in ("The operation was canceled.", "Internal server error.",
                       "Canceling since a higher priority waiting request for this group exists",
                       "Due to capacity constraints, jobs may experience longer queue times.",
                       "The job exceeded the maximum execution time.", "Billing limit reached"):
            self.replay(annotations=[dict(ERROR, message=reason)])
            self.post.assert_not_called()
        for annotations in ([], [dict(ERROR, annotation_level="warning")]):
            self.replay(annotations=annotations)
            self.post.assert_not_called()

    def test_explicit_assignment_error_on_a_cancelled_run(self):
        self.replay(run=dict(RUN, conclusion="cancelled"),
                    annotations=[dict(ERROR, message="The job was not assigned to a runner.")])
        self.assert_job_only()
        self.replay(run=dict(RUN, conclusion="timed_out"),
                    annotations=[dict(ERROR, message="Timed out waiting for an available runner.")])
        self.assert_job_only()

    def test_never_retry_started_or_unrelated_jobs(self):
        for change in (dict(steps=[{"conclusion": "failure"}]), dict(runner_id=18),
                       dict(runner_name="runner"), dict(status="queued"), dict(conclusion="skipped"),
                       dict(conclusion="success"), dict(run_id=28), dict(run_attempt=2), dict(head_sha="b"*40)):
            self.replay(jobs=[dict(JOB, **change)])
            self.post.assert_not_called()
            self.assertEqual(self.get.call_count, 1)

    def test_only_one_post_despite_mixed_results_and_pagination(self):
        self.get.side_effect = [
            [{"jobs": [dict(JOB, id=1, conclusion="success"), dict(JOB, id=2, runner_id=9, conclusion="failure")]},
             {"jobs": [JOB, dict(JOB, id=83)]}],
            [[], [ERROR]], {"workflow_runs": [RUN]}, RUN,
        ]
        retry_runner.retry(REPO, RUN)
        self.assert_job_only()
        self.assertEqual(self.get.call_args_list[0].args[0], f"{BASE}/runs/27/attempts/1/jobs?per_page=100")
        self.assertEqual(self.get.call_args_list[1].args[0], f"repos/{REPO}/check-runs/82/annotations?per_page=100")
        self.assertTrue(all(call.kwargs["pages"] for call in self.get.call_args_list[:2]))

    def test_retry_limit_and_fresh_attempt_ids(self):
        # Attempt two includes a newer failure and a carried-over one. Only
        # the older outstanding job gets the remaining retry, using its new ID.
        self.replay(run=dict(RUN, run_attempt=2), jobs=[
            dict(JOB, id=96, run_attempt=2, completed_at="2026-12-29T13:22:07Z"),
            dict(JOB, id=97, run_attempt=2, completed_at="2026-12-29T13:06:56Z"),
        ])
        self.assert_job_only(97)
        for change in (dict(run_attempt=3), dict(conclusion="success"), dict(status="in_progress")):
            self.replay(run=dict(RUN, **change))
            self.get.assert_not_called()
            self.post.assert_not_called()

    def test_races_and_branch_encoding(self):
        for change in (dict(status="in_progress"), dict(run_attempt=2), dict(conclusion="success"),
                       dict(head_sha="b"*40), dict(workflow_id=16)):
            self.replay(current=dict(RUN, **change))
            self.post.assert_not_called()
        self.replay(run=dict(RUN, head_branch="fix/a&b"), latest=28)
        self.post.assert_not_called()
        self.assertIn("branch=fix%2Fa%26b&event=push", self.get.call_args.args[0])

    def test_no_branch_still_checks_the_live_attempt(self):
        run = dict(RUN, head_branch=None)
        self.get.side_effect = [[{"jobs": [JOB]}], [[ERROR]], run]
        retry_runner.retry(REPO, run)
        self.assert_job_only()
        self.assertEqual(self.get.call_args.args[0], f"{BASE}/runs/27")

    def test_api_errors_do_not_broaden_retry(self):
        self.get.side_effect = subprocess.CalledProcessError(1, "gh")
        with self.assertRaises(subprocess.CalledProcessError):
            retry_runner.retry(REPO, RUN)
        self.post.assert_not_called()
        self.post.side_effect = subprocess.TimeoutExpired("gh", 60)
        with self.assertRaises(subprocess.TimeoutExpired):
            self.replay()
        self.assert_job_only()


if __name__ == "__main__":
    unittest.main(verbosity=2)
