#!/usr/bin/env python3
"""T-4665: may a merge_group run skip its heavy legs because the same bytes already passed?

Answers `reuse=true` ONLY when every one of these holds; anything else, including any API,
git or parse error, answers `reuse=false` (the full run, as before):

  * the queue ref names one pull request of this repository, open against `main`;
  * `ci-main-red` does not exist (a fix group for a red main always runs in full);
  * the merge group's base is an ancestor of the PR head (the PR is up to date);
  * the git tree of the merge-group commit equals the git tree of the PR head;
  * the LATEST `pull_request` run of the workflow for that head commit is completed, green,
    first attempt (no rerun), younger than 24 h, and its jobs prove the legs ran: every job
    is `success`, or `skipped` and one of the jobs that a path filter may skip.

Outputs (stdout and $GITHUB_OUTPUT): reuse, frontend, mobile, uat. A leg output is `true`
only if that leg's own job was `success` in the PR run: a leg that the PR run skipped by
path is never skipped on the strength of that run (its own path filter decides again).

Usage: python3 -I -B scripts/ci_merge_group_reuse.py --workflow ci.yml|stock-e2e.yml
Env: GITHUB_REPOSITORY, GITHUB_SHA, MG_HEAD_REF, MG_BASE_SHA, GH_TOKEN (read access).
Exit code is always 0: the answer is the output.
"""

import argparse
import datetime
import json
import os
import re
import subprocess

MAX_AGE = datetime.timedelta(hours=24)
TIMEOUT_S = 30
SHA_RE = re.compile(r"\A[0-9a-f]{40}\Z")
REF_RE = re.compile(r"\Arefs/heads/gh-readonly-queue/main/pr-(\d+)-[0-9a-f]{40}\Z")
SHARD_RE = re.compile(r"\ABackend shard (\d+)/(\d+)\Z")

LEGS = {
    "frontend": "Frontend gate (npm run check)",
    "mobile": "Mobile gate (flutter analyze + test + build)",
    "uat": "UAT tooling tests",
}
CI_MAY_SKIP = set(LEGS.values()) | {
    "Selective CI markers (main)",
    "Merge-group reuse decision",
    "Extended proof dispatch (fix PR)",
    "Extended proof verdict (fix PR)",
}
CI_MUST_PASS = {
    "Detect changed paths",
    "Backend static checks + isolated tails",
    "Backend gate (mix letflow.check)",
}
E2E_JOB = "Stock browser e2e (playwright)"
E2E_STEP = "Click-through of the GATE B flows"
E2E_MAY_SKIP = {"Nightly e2e signal"}


class NoReuse(Exception):
    pass


def require(condition, reason):
    if not condition:
        raise NoReuse(reason)


def run(cmd):
    done = subprocess.run(cmd, capture_output=True, text=True, timeout=TIMEOUT_S)
    require(done.returncode == 0, "`%s` exited %d" % (" ".join(cmd[:3]), done.returncode))
    return done.stdout


def api(path):
    return json.loads(run(["gh", "api", path]))


def check_ci_jobs(jobs):
    by_name = {j["name"]: j["conclusion"] for j in jobs}
    require(len(by_name) == len(jobs), "duplicate job names in the run")
    for name, conclusion in by_name.items():
        ok = conclusion == "success" or (conclusion == "skipped" and name in CI_MAY_SKIP)
        require(ok, "job '%s' was %s" % (name, conclusion))
    for name in sorted(CI_MUST_PASS):
        require(by_name.get(name) == "success", "job '%s' did not pass" % name)
    shards = [m for m in map(SHARD_RE.match, by_name) if m]
    require(shards, "no backend shard jobs")
    total = int(shards[0].group(2))
    require(
        {(int(m.group(1)), int(m.group(2))) for m in shards}
        == {(k, total) for k in range(1, total + 1)},
        "backend shard legs are incomplete",
    )
    return {leg: by_name.get(name) == "success" for leg, name in LEGS.items()}


def check_e2e_jobs(jobs):
    for job in jobs:
        ok = job["conclusion"] == "success" or (
            job["conclusion"] == "skipped" and job["name"] in E2E_MAY_SKIP
        )
        require(ok, "job '%s' was %s" % (job["name"], job["conclusion"]))
    steps = [s for j in jobs if j["name"] == E2E_JOB for s in (j.get("steps") or [])]
    require(
        [s["conclusion"] for s in steps if s["name"] == E2E_STEP] == ["success"],
        "the click-through did not run in the pull_request run",
    )
    return {}


def decide(workflow, env, now):
    repo = env["GITHUB_REPOSITORY"]
    sha, base = env["GITHUB_SHA"], env["MG_BASE_SHA"]
    require(SHA_RE.match(sha) and SHA_RE.match(base), "no usable merge-group shas")
    ref = REF_RE.match(env.get("MG_HEAD_REF", ""))
    require(ref, "queue ref does not name a pull request against main")

    red = run(["git", "ls-remote", "origin", "refs/tags/ci-main-red"])
    require(not red.strip(), "main is red (ci-main-red)")

    pr = api("repos/%s/pulls/%s" % (repo, ref.group(1)))
    head = pr["head"]["sha"]
    require(SHA_RE.match(head), "no usable PR head sha")
    require(pr["state"] == "open" and pr["base"]["ref"] == "main", "PR is not open against main")
    require((pr["head"]["repo"] or {}).get("full_name") == repo, "PR comes from another repository")

    tree_mg = run(["git", "rev-parse", "--verify", sha + "^{tree}"]).strip()
    tree_pr = api("repos/%s/git/commits/%s" % (repo, head))["tree"]["sha"]
    require(SHA_RE.match(tree_mg) and SHA_RE.match(tree_pr), "no usable tree hashes")
    require(tree_mg == tree_pr, "trees differ: merge group %s, PR head %s" % (tree_mg, tree_pr))

    compare = api("repos/%s/compare/%s...%s" % (repo, base, head))
    require(compare["status"] in ("ahead", "identical"), "PR head does not contain the group base")

    runs = api(
        "repos/%s/actions/workflows/%s/runs?event=pull_request&head_sha=%s&per_page=100"
        % (repo, workflow, head)
    )["workflow_runs"]
    runs = [r for r in runs if r["head_sha"] == head and r["event"] == "pull_request"]
    require(runs, "no pull_request run for head %s" % head)
    latest = max(runs, key=lambda r: r["id"])
    rid = latest["id"]
    require(latest["status"] == "completed", "run %s is %s" % (rid, latest["status"]))
    require(latest["conclusion"] == "success", "run %s concluded %s" % (rid, latest["conclusion"]))
    require(latest["run_attempt"] == 1, "run %s was rerun (attempt %s)" % (rid, latest["run_attempt"]))
    created = datetime.datetime.fromisoformat(latest["created_at"].replace("Z", "+00:00"))
    require(now - created <= MAX_AGE, "run %s is older than 24 h" % rid)

    listing = api("repos/%s/actions/runs/%s/jobs?filter=latest&per_page=100" % (repo, rid))
    jobs = listing["jobs"]
    require(jobs and listing["total_count"] == len(jobs), "job list of run %s is incomplete" % rid)
    legs = check_e2e_jobs(jobs) if workflow == "stock-e2e.yml" else check_ci_jobs(jobs)
    return tree_mg, rid, legs


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--workflow", required=True, choices=["ci.yml", "stock-e2e.yml"])
    workflow = parser.parse_args().workflow
    outputs = {"reuse": False, "frontend": False, "mobile": False, "uat": False}
    try:
        tree, rid, legs = decide(workflow, os.environ, datetime.datetime.now(datetime.timezone.utc))
        outputs.update(legs, reuse=True)
        line = "merge_group reuse: tree %s green run %s" % (tree, rid)
    except NoReuse as why:
        line = "merge_group reuse: none (%s)" % why
    except Exception as why:  # fail safe: an unexpected error means the full run
        line = "merge_group reuse: none (unexpected %s)" % type(why).__name__
    line = " ".join(line.split())
    out = "".join("%s=%s\n" % (k, "true" if v else "false") for k, v in outputs.items())
    print(line)
    print(out, end="")
    for var, text in (("GITHUB_OUTPUT", out), ("GITHUB_STEP_SUMMARY", line + "\n")):
        if os.environ.get(var):
            with open(os.environ[var], "a", encoding="utf-8") as f:
                f.write(text)


if __name__ == "__main__":
    main()
