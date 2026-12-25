#!/usr/bin/env python3
"""Restart a release when the iOS / TestFlight job did not finish.

The release workflow already retries the TestFlight upload itself. This
script covers the cases that never reach that step: the xcode-27 runner
never picks up the job, the archive fails, or the upload still fails after
those in-job retries. It re-runs the failed jobs of the Orbixa Release run,
which also re-runs publish so the GitHub Release notes can say iOS is on
TestFlight.

A person cancelling the whole release is left alone. After three attempts
the run stays failed for a person to inspect.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.request

MAX_ATTEMPTS = 3
RETRYABLE_IOS = {"failure", "cancelled", "timed_out"}
API_VERSION = "2022-11-28"


def ios_job(jobs: list[dict]) -> dict | None:
    matches = [job for job in jobs if job.get("name") == "ios"]
    return matches[-1] if matches else None


def retry_decision(run: dict, jobs: list[dict]) -> tuple[bool, str]:
    """Return whether this release run should restart, and why."""
    status = run.get("status")
    conclusion = run.get("conclusion")
    attempt = int(run.get("run_attempt") or 1)

    if status != "completed":
        return False, f"run is {status}, not completed"
    if conclusion == "success":
        return False, "release already succeeded"
    if conclusion == "cancelled":
        return False, "release was cancelled"
    if attempt >= MAX_ATTEMPTS:
        return False, f"already tried {attempt} times"

    job = ios_job(jobs)
    if job is None:
        return False, "no iOS job on this run"
    job_conclusion = job.get("conclusion")
    if job_conclusion == "success":
        return False, "iOS already succeeded"
    if job_conclusion not in RETRYABLE_IOS:
        return False, f"iOS conclusion is {job_conclusion}"
    return True, f"iOS {job_conclusion} on attempt {attempt}"


def api_request(method: str, url: str, token: str) -> tuple[int, object]:
    request = urllib.request.Request(
        url,
        method=method,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {token}",
            "X-GitHub-Api-Version": API_VERSION,
            "User-Agent": "orbixa-retry-testflight",
        },
    )
    try:
        with urllib.request.urlopen(request) as response:
            body = response.read().decode("utf-8")
            return response.status, json.loads(body) if body else {}
    except urllib.error.HTTPError as error:
        body = error.read().decode("utf-8")
        try:
            parsed: object = json.loads(body) if body else {}
        except json.JSONDecodeError:
            parsed = {"message": body}
        return error.code, parsed


def repo_api(path: str) -> str:
    repo = os.environ["GITHUB_REPOSITORY"]
    return f"https://api.github.com/repos/{repo}{path}"


def load_run(run_id: str, token: str) -> dict:
    status, payload = api_request("GET", repo_api(f"/actions/runs/{run_id}"), token)
    if status != 200 or not isinstance(payload, dict):
        raise SystemExit(f"Could not read workflow run {run_id}: HTTP {status} {payload}")
    return payload


def load_jobs(run_id: str, token: str) -> list[dict]:
    jobs: list[dict] = []
    page = 1
    while True:
        status, payload = api_request(
            "GET",
            repo_api(f"/actions/runs/{run_id}/jobs?filter=latest&per_page=100&page={page}"),
            token,
        )
        if status != 200 or not isinstance(payload, dict):
            raise SystemExit(f"Could not read jobs for run {run_id}: HTTP {status} {payload}")
        batch = payload.get("jobs") or []
        jobs.extend(batch)
        if len(batch) < 100:
            return jobs
        page += 1


def latest_release_run(token: str) -> dict | None:
    status, payload = api_request(
        "GET",
        repo_api("/actions/workflows/release.yml/runs?per_page=1"),
        token,
    )
    if status != 200 or not isinstance(payload, dict):
        raise SystemExit(f"Could not list release runs: HTTP {status} {payload}")
    runs = payload.get("workflow_runs") or []
    return runs[0] if runs else None


def rerun_failed_jobs(run_id: str, token: str) -> None:
    status, payload = api_request(
        "POST",
        repo_api(f"/actions/runs/{run_id}/rerun-failed-jobs"),
        token,
    )
    if status not in (201, 200):
        raise SystemExit(f"Could not rerun failed jobs for {run_id}: HTTP {status} {payload}")


def self_test() -> None:
    failed_ios = {
        "status": "completed",
        "conclusion": "failure",
        "run_attempt": 1,
    }
    cancelled_ios = [{"name": "ios", "conclusion": "cancelled"}]
    should, reason = retry_decision(failed_ios, cancelled_ios)
    assert should, reason

    upload_failed = [{"name": "ios", "conclusion": "failure"}]
    should, reason = retry_decision(failed_ios, upload_failed)
    assert should, reason

    succeeded = dict(failed_ios, conclusion="success")
    should, reason = retry_decision(succeeded, [{"name": "ios", "conclusion": "success"}])
    assert not should, reason

    cancelled_run = dict(failed_ios, conclusion="cancelled")
    should, reason = retry_decision(cancelled_run, cancelled_ios)
    assert not should, reason

    exhausted = dict(failed_ios, run_attempt=3)
    should, reason = retry_decision(exhausted, upload_failed)
    assert not should, reason

    android_only = [{"name": "android", "conclusion": "failure"}, {"name": "ios", "conclusion": "success"}]
    should, reason = retry_decision(failed_ios, android_only)
    assert not should, reason

    print("retry_failed_testflight self-test passed")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run-id", help="Orbixa Release workflow run id")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.self_test:
        self_test()
        return 0

    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if not token:
        raise SystemExit("GITHUB_TOKEN is required")
    if "GITHUB_REPOSITORY" not in os.environ:
        raise SystemExit("GITHUB_REPOSITORY is required")

    run_id = args.run_id
    if not run_id:
        latest = latest_release_run(token)
        if latest is None:
            print("No Orbixa Release run found.")
            return 0
        run_id = str(latest["id"])

    run = load_run(run_id, token)
    jobs = load_jobs(run_id, token)
    should, reason = retry_decision(run, jobs)
    print(f"Run {run_id}: {reason}")
    if not should:
        return 0
    if args.dry_run:
        print("Dry run: would rerun failed jobs.")
        return 0
    rerun_failed_jobs(run_id, token)
    print(f"Requested a failed-job rerun for release run {run_id}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
