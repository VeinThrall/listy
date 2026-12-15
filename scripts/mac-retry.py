#!/usr/bin/env python3
"""Keeps a Mac workflow trying until GitHub gives it a Mac.

GitHub sometimes runs out of free Mac runners. A Mac job then waits about 15 minutes and is
cancelled without running a single step ("not acquired by a runner"). This script runs on a
Linux runner (always available) and re-runs only those never-started jobs, so the real checks
happen as soon as a Mac is free. It never changes code and never re-runs a job that really ran:
if a job ran and failed, that result stands.

  mac-retry.py diag                    what GitHub's status page says about Actions right now
  mac-retry.py watch WORKFLOW REF HOURS  keep WORKFLOW (on branch REF) trying for up to HOURS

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
    apart from something about this account."""
    since = (datetime.datetime.utcnow() - datetime.timedelta(hours=3)).strftime("%Y-%m-%dT%H:%M:%SZ")
    for repo in ("nodejs/node", "python/cpython", "neovim/neovim", "Homebrew/brew"):
        code, d = call("GET", f"/repos/{repo}/actions/runs?per_page=30&created=>{since}")
        if code != 200:
            log(repo, "could not be read:", code)
            continue
        done = [r for r in d.get("workflow_runs", []) if r.get("status") == "completed"][:8]
        seen = 0
        for r in done:
            for j in jobs_of_repo(repo, r["id"]) or []:
                labels = " ".join(j.get("labels") or [])
                if "macos" not in labels.lower():
                    continue
                seen += 1
                c, st = when(j.get("created_at")), when(j.get("started_at"))
                if j.get("runner_name"):
                    wait = int((st - c).total_seconds() // 60) if c and st else -1
                    log(f"  {repo}: {labels} started after {wait} min on {j['runner_name']} ({j.get('conclusion')})")
                else:
                    log(f"  {repo}: {labels} never got a runner ({j.get('conclusion')})")
                if seen >= 6:
                    break
            if seen >= 6:
                break
        if not seen:
            log(f"  {repo}: no Mac jobs in its last {len(done)} finished runs")


def jobs_of_repo(repo, run_id):
    code, d = call("GET", f"/repos/{repo}/actions/runs/{run_id}/jobs?filter=latest&per_page=100")
    return d.get("jobs", []) if code == 200 else None


def jobs_of(run_id):
    code, d = call("GET", f"/repos/{REPO}/actions/runs/{run_id}/jobs?filter=latest&per_page=100")
    return d.get("jobs", []) if code == 200 else None


def latest_run(workflow, ref, sha):
    code, d = call("GET", f"/repos/{REPO}/actions/workflows/{workflow}/runs?branch={ref}&per_page=20")
    if code != 200:
        log("could not list runs:", code, d.get("message", ""))
        return None
    runs = [r for r in d.get("workflow_runs", []) if r.get("head_sha") == sha]
    runs.sort(key=lambda r: r.get("created_at", ""), reverse=True)
    return runs[0] if runs else None


def watch(workflow, ref, hours):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+\.ya?ml", workflow) or not re.fullmatch(r"[A-Za-z0-9_./-]+", ref):
        log("not a workflow file name or branch:", workflow, ref)
        sys.exit(2)
    sha = ""
    log(f"Watching {workflow} on {ref} for up to {hours} hours")
    deadline = time.time() + hours * 3600
    retries = 0
    dispatched_at = 0.0
    last_note = ""
    while time.time() < deadline:
        code, c = call("GET", f"/repos/{REPO}/commits/{ref}")
        if code == 200 and c.get("sha") != sha:
            sha = c["sha"]
            log(f"Commit {sha[:7]}")
        elif code != 200 and not sha:
            log("could not read branch", ref, code, c.get("message", ""))
            sys.exit(1)
        run = latest_run(workflow, ref, sha)
        if run is None:
            if time.time() - dispatched_at > 300:
                code, d = call("POST", f"/repos/{REPO}/actions/workflows/{workflow}/dispatches", {"ref": ref})
                log("no run for this commit yet; started one:", code, d.get("message", ""))
                dispatched_at = time.time()
            time.sleep(30)
            continue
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
        stuck = [j for j in jobs if never_started(j)]
        if not stuck:
            lines = [f"- **{j['name']}**: {j.get('conclusion')} on {j.get('runner_name') or 'no runner'}" for j in jobs]
            log(f"Done: run {run['id']} {run.get('conclusion')} after {retries} retries")
            for line in lines:
                log("  " + line)
            summary(f"### {workflow} on {ref}: {run.get('conclusion')}\n\nRun: {run.get('html_url')}\n\nRetries: {retries}\n\n" + "\n".join(lines))
            return
        for j in stuck:
            code, d = call("POST", f"/repos/{REPO}/actions/jobs/{j['id']}/rerun", {})
            log(f"{j['name']} never got a Mac ({', '.join(j.get('labels') or [])}); re-running it:", code, d.get("message", ""))
            if code not in (200, 201, 204):
                # A run can only be retried so many times; then start a fresh one instead.
                code, d = call("POST", f"/repos/{REPO}/actions/workflows/{workflow}/dispatches", {"ref": ref})
                log("started a fresh run instead:", code, d.get("message", ""))
                break
        retries += 1
        last_note = ""
        time.sleep(90)
    log(f"Gave up after {hours} hours: GitHub had no free Mac for {workflow} ({retries} retries).")
    summary(f"### {workflow} on {ref}: no free Mac in {hours} hours ({retries} retries)")


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "diag":
        diag()
        others()
    elif len(sys.argv) >= 5 and sys.argv[1] == "watch":
        watch(sys.argv[2], sys.argv[3], float(sys.argv[4]))
    else:
        print(__doc__)
        sys.exit(2)
