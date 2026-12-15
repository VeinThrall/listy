#!/usr/bin/env python3
"""Keeps a Mac workflow trying until GitHub gives it a Mac.

GitHub sometimes runs out of free Mac runners. A Mac job then waits about 15 minutes and is
cancelled without running a single step ("not acquired by a runner"). This script runs on a
Linux runner (always available) and re-runs only those never-started jobs, so the real checks
happen as soon as a Mac is free. It never changes code and never re-runs a job that really ran:
if a job ran and failed, that result stands.

  mac-retry.py diag                    what GitHub's status page says about Actions right now
  mac-retry.py watch WORKFLOW REF HOURS [ROUND] [RUN_ID]  keep WORKFLOW (on branch REF) trying for up to HOURS;
                                         if no Mac came, start the next round itself (at most MAX_ROUNDS).
                                         With RUN_ID it sticks to that one run (keeping the jobs that already passed).

Uses GITHUB_TOKEN (needs actions: write). Prints a short log and a summary for the run page.
"""
import datetime
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

API = "https://api.github.com"
MAX_ROUNDS = 7  # 7 rounds of 5.5 hours: about a day and a half of trying, then it stops on its own
REPO = os.environ.get("GITHUB_REPOSITORY", "")
TOKEN = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN", "")


def call(method, path, body=None, auth=True):
    url = path if path.startswith("http") else API + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("X-GitHub-Api-Version", "2022-11-28")
    req.add_header("User-Agent", "listy-mac-retry")
    if auth and TOKEN:
        req.add_header("Authorization", "Bearer " + TOKEN)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                raw = r.read()
                return r.status, (json.loads(raw) if raw.strip() else {})
        except urllib.error.HTTPError as e:
            if e.code >= 500 and attempt < 3:
                time.sleep(10 * (attempt + 1))
                continue
            try:
                return e.code, json.loads(e.read() or b"{}")
            except ValueError:
                return e.code, {}
        except (urllib.error.URLError, TimeoutError, OSError):
            if attempt < 3:
                time.sleep(10 * (attempt + 1))
                continue
            return 0, {}
    return 0, {}


def log(*parts):
    print(time.strftime("%H:%M:%S"), *parts, flush=True)


def summary(text):
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a") as f:
            f.write(text + "\n")


def never_started(job):
    """Cancelled or failed before any step ran, on no runner: GitHub never found it a machine."""
    return (job.get("status") == "completed"
            and job.get("conclusion") in ("cancelled", "failure")
            and not job.get("steps")
            and not job.get("runner_name"))


def diag():
    code, s = call("GET", "https://www.githubstatus.com/api/v2/summary.json", auth=False)
    if code != 200:
        log("GitHub status page did not answer:", code)
        return
    log("GitHub status:", s.get("status", {}).get("description"))
    for c in s.get("components", []):
        if "Actions" in c.get("name", ""):
            log("  component:", c["name"], "->", c.get("status"))
    for i in s.get("incidents", []):
        log("  incident:", i.get("name"), "|", i.get("status"), "| started", i.get("created_at"))
        for u in (i.get("incident_updates") or [])[:2]:
            log("     ", u.get("created_at"), (u.get("body") or "")[:300].replace("\n", " "))
    if not s.get("incidents"):
        log("  no open incidents")


def when(t):
    return datetime.datetime.strptime(t, "%Y-%m-%dT%H:%M:%SZ") if t else None


def others():
    """Are other public projects getting GitHub's Macs right now? Tells a GitHub-wide shortage
    apart from something about this account. Looks at each project's Mac test workflow."""
    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    since = (now - datetime.timedelta(hours=4)).strftime("%Y-%m-%dT%H:%M:%SZ")
    places = [("nodejs/node", "test-macos.yml"), ("python/cpython", "build.yml"), ("neovim/neovim", "test.yml"),
              ("Homebrew/brew", "tests.yml"), ("pointfreeco/swift-composable-architecture", "ci.yml"),
              ("Alamofire/Alamofire", "ci.yml")]
    started = waiting = never = 0
    for repo, wf in places:
        code, d = call("GET", f"/repos/{repo}/actions/workflows/{wf}/runs?per_page=6&created=>{since}")
        if code != 200:
            log(f"  {repo} {wf}: could not be read ({code})")
            continue
        shown = 0
        for r in d.get("workflow_runs", [])[:6]:
            for j in jobs_of_repo(repo, r["id"]) or []:
                labels = " ".join(j.get("labels") or [])
                if "macos" not in labels.lower() or shown >= 4:
                    continue
                shown += 1
                c, st = when(j.get("created_at")), when(j.get("started_at"))
                if j.get("runner_name"):
                    started += 1
                    wait = int((st - c).total_seconds() // 60) if c and st else -1
                    log(f"  {repo}: {labels} got a Mac after {wait} min, at {j.get('started_at')} ({j.get('conclusion') or j.get('status')})")
                elif j.get("status") in ("queued", "waiting", "pending"):
                    waiting += 1
                    log(f"  {repo}: {labels} still waiting since {j.get('created_at')}")
                elif j.get("conclusion") != "skipped":
                    never += 1
                    log(f"  {repo}: {labels} never got a Mac ({j.get('conclusion')}, created {j.get('created_at')})")
        if not shown:
            log(f"  {repo} {wf}: no Mac jobs in the last 4 hours")
    log(f"Other projects in the last 4 hours: {started} Mac jobs started, {waiting} waiting, {never} never got one")
    summary(f"Other projects' Mac jobs in the last 4 hours: {started} started, {waiting} waiting, {never} never got a Mac")


def jobs_of_repo(repo, run_id):
    code, d = call("GET", f"/repos/{repo}/actions/runs/{run_id}/jobs?filter=latest&per_page=100")
    return d.get("jobs", []) if code == 200 else None


def jobs_of(run_id):
    code, d = call("GET", f"/repos/{REPO}/actions/runs/{run_id}/jobs?filter=latest&per_page=100")
    return d.get("jobs", []) if code == 200 else None


ERROR = object()  # GitHub didn't answer: not the same as "there is no run"


def latest_run(workflow, ref, sha):
    code, d = call("GET", f"/repos/{REPO}/actions/workflows/{workflow}/runs?branch={ref}&per_page=20")
    if code != 200 or "workflow_runs" not in d:
        log("could not list runs:", code, d.get("message", ""))
        return ERROR
    runs = [r for r in d.get("workflow_runs", []) if r.get("head_sha") == sha]
    runs.sort(key=lambda r: r.get("created_at", ""), reverse=True)
    return runs[0] if runs else None


def watch(workflow, ref, hours, round_no=1, run_id=""):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+\.ya?ml", workflow) or not re.fullmatch(r"[A-Za-z0-9_./-]+", ref):
        log("not a workflow file name or branch:", workflow, ref)
        sys.exit(2)
    sha = ""
    log(f"Watching {workflow} on {ref} for up to {hours} hours")
    deadline = time.time() + hours * 3600
    retries = 0
    dispatched_at = 0.0
    last_note = ""
    missing = 0         # times in a row that no run for this commit was listed
    pending = None      # (run id, attempt) we just asked GitHub to re-run, until GitHub shows the new attempt
    pending_since = 0.0
    refused = 0
    while time.time() < deadline:
        if run_id:
            code, run = call("GET", f"/repos/{REPO}/actions/runs/{run_id}")
            if code != 200 or "id" not in run:
                log("could not read run", run_id, code)
                time.sleep(60)
                continue
        else:
            code, c = call("GET", f"/repos/{REPO}/commits/{ref}")
            if code == 200 and c.get("sha") != sha:
                sha = c["sha"]
                log(f"Commit {sha[:7]}")
            elif code != 200 and not sha:
                log("could not read branch", ref, code, c.get("message", ""))
                sys.exit(1)
            run = latest_run(workflow, ref, sha)
        if run is ERROR:
            time.sleep(60)
            continue
        if run is None:
            missing += 1
            if missing < 3:  # make sure it's really missing, not a slow list
                time.sleep(30)
                continue
            if time.time() - dispatched_at > 900:
                code, d = call("POST", f"/repos/{REPO}/actions/workflows/{workflow}/dispatches", {"ref": ref})
                log("no run for this commit yet; started one:", code, d.get("message", ""))
                dispatched_at = time.time()
            time.sleep(30)
            continue
        missing = 0
        jobs = jobs_of(run["id"])
        if jobs is None:
            time.sleep(60)
            continue
        ran = [j for j in jobs if j.get("runner_name")]
        if run.get("status") != "completed":
            note = f"run {run['id']} attempt {run.get('run_attempt')}: {run.get('status')}; " + ", ".join(
                f"{j['name']}={'on ' + j['runner_name'] if j.get('runner_name') else j.get('status')}" for j in jobs)
            if note != last_note:
                log(note)
                last_note = note
            time.sleep(60)
            continue
        if pending == (run["id"], run.get("run_attempt")) and time.time() - pending_since < 600:
            time.sleep(60)  # GitHub hasn't shown the re-run yet; don't ask twice
            continue
        stuck = [j for j in jobs if never_started(j)]
        really_failed = [j for j in jobs if j.get("conclusion") in ("failure", "cancelled", "timed_out") and not never_started(j)]
        if not stuck or really_failed:
            # Finished, or a job ran and failed: that result stands, and it needs a fix rather than another Mac.
            lines = [f"- **{j['name']}**: {j.get('conclusion')} on {j.get('runner_name') or 'no runner'}" for j in jobs]
            verdict = "a job ran and failed" if really_failed else run.get("conclusion")
            log(f"Done: run {run['id']} {verdict} after {retries} retries")
            for line in lines:
                log("  " + line)
            summary(f"### {workflow} on {ref}: {verdict}\n\nRun: {run.get('html_url')}\n\nRetries: {retries}\n\n" + "\n".join(lines))
            return
        names = ", ".join(f"{j['name']} ({', '.join(j.get('labels') or [])})" for j in stuck)
        # One request for all of them: GitHub refuses a second job re-run while the first one is going.
        code, d = call("POST", f"/repos/{REPO}/actions/runs/{run['id']}/rerun-failed-jobs", {})
        log(f"{names} never got a Mac; re-running them:", code, d.get("message", ""))
        if code not in (200, 201, 204):
            code, d = call("POST", f"/repos/{REPO}/actions/jobs/{stuck[0]['id']}/rerun", {})
            log(f"re-running {stuck[0]['name']} on its own instead:", code, d.get("message", ""))
        ok = code in (200, 201, 204)
        if ok:
            refused = 0
            pending, pending_since = (run["id"], run.get("run_attempt")), time.time()
        else:
            refused += 1
            if refused >= 3 and not run_id:
                # GitHub keeps refusing to re-run this run (too many attempts): start a fresh run instead.
                code, d = call("POST", f"/repos/{REPO}/actions/workflows/{workflow}/dispatches", {"ref": ref})
                log("started a fresh run instead:", code, d.get("message", ""))
                refused = 0
                dispatched_at = time.time()
        retries += 1
        last_note = ""
        time.sleep(90)
    log(f"No free Mac for {workflow} in {hours} hours ({retries} retries), round {round_no} of {MAX_ROUNDS}.")
    summary(f"### {workflow} on {ref}: no free Mac in {hours} hours ({retries} retries), round {round_no} of {MAX_ROUNDS}")
    if round_no < MAX_ROUNDS:
        code, d = call("POST", f"/repos/{REPO}/actions/workflows/runner-check.yml/dispatches",
                       {"ref": ref, "inputs": {"workflow": workflow, "hours": str(hours), "round": str(round_no + 1), "run_id": run_id}})
        log(f"Started round {round_no + 1}:", code, d.get("message", ""))


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "diag":
        diag()
        others()
    elif len(sys.argv) >= 5 and sys.argv[1] == "watch":
        rounds = sys.argv[5] if len(sys.argv) >= 6 else "1"
        pinned = sys.argv[6] if len(sys.argv) >= 7 and sys.argv[6].isdigit() else ""
        watch(sys.argv[2], sys.argv[3], float(sys.argv[4]), int(rounds) if rounds.isdigit() else 1, pinned)
    else:
        print(__doc__)
        sys.exit(2)
