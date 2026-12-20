#!/usr/bin/env python3
"""T-4731: the Extended proof of a `fix(` PR, dispatched on the PR branch while main is red.

The marker `ci-main-red` (ci.yml, job `full_run_marker`) used to clear only after the fix had merged
AND an extended run of a descendant had finished, ~40 min later. This script holds the DECISIONS of
the scheme as pure functions plus a small CLI the workflow calls, so each rule has a scripted test
(test/letflow/ci_fix_proof_test.exs, real temp git repositories, no network):

  dispatch-check  may the workflow dispatch an Extended proof for this pull request?
                  yes only when: event is pull_request, the title starts with `fix(` or carries
                  `[main-fix]`, the tag ci-main-red exists, the head repository IS the base
                  repository (never a fork) and the head branch is one the engine pushed
                  (`team/T-<n>`, never an external author's branch).
  proof-clears    does a green proof clear the tag? red sha must be an ancestor of the proof head
                  and the proof head (or, for a squash merge, the merge commit of the PR) must be an
                  ancestor of main. An unmerged PR proof never clears the tag.
  reconcile       what to do with the tag once a proof state and a merge state are known:
                  clear | reopen:<merge sha> | none. A fix that was let into the queue while its proof
                  was still running and whose proof then turned RED sets the tag again on the merge
                  commit of the fix PR, which becomes the new suspect.
  gate            merge-queue guard for a fix group: the `extended-proof` status of the PR head must
                  be success or pending; failure, error or missing blocks the group.
  flake-check     T-4739: a red FULL run (schedule/workflow_dispatch) of a sha that has a GREEN full run
                  of the SAME sha is a flake: exit 0 and print the `flake:` line, so the marker sets no
                  tag. Anything else (no green run, other sha, bounded push, unreadable answer) exits 1:
                  fail closed, the tag is set as before.
  twin-check      T-4818: a red dispatched/extended run sets no tag when EVERY failed job of it has a job of
                  the SAME NAME that passed in a PUSH run of the same sha (the twin). A failed job with no
                  green twin (it exists only in the extended run, or its push twin is red or missing)
                  still sets the tag; an empty failed list is not proof; a red PUSH run never reaches this
                  check (the marker always sets the tag). With --clear the same decision, run when a green
                  push twin appears AFTER the tag was set, prints the `cleared:` line naming BOTH run ids.
                  F2 of T-4739 stays true: a push run is bounded and proves nothing for the jobs it does
                  not run, so only a same-named job that really ran green counts.
  proof-line      the `Extended proof: run <id> <conclusion>` line for the PR body, from the status.

The status `extended-proof` is written only by the workflow with its own GITHUB_TOKEN.
"""
import argparse
import re
import subprocess
import sys

ENGINE_BRANCH_RE = re.compile(r"^team/T-[0-9]+$")
FIX_TITLE_RE = re.compile(r"^fix([(:!]|$)|\[main-fix\]", re.I)
SHA_RE = re.compile(r"^[0-9a-f]{40}$")
CONTEXT = "extended-proof"


def is_fix_title(title):
    first = (title or "").strip().splitlines()[0] if (title or "").strip() else ""
    return bool(FIX_TITLE_RE.search(first)) or "[main-fix]" in first.lower()


def dispatch_decision(event, title, tag_exists, base_repo, head_repo, head_ref):
    """Return (dispatch, reason)."""
    if event != "pull_request":
        return False, "not a pull_request event"
    if not is_fix_title(title):
        return False, "title is not fix( or [main-fix]"
    if not tag_exists:
        return False, "main is not red (no ci-main-red tag): nothing to prove"
    if not head_repo or head_repo != base_repo:
        return False, "head repository is not the base repository (fork): no dispatch"
    if not ENGINE_BRANCH_RE.match(head_ref or ""):
        return False, "head branch is not an engine branch (team/T-<n>): no dispatch"
    return True, "ok"


def is_ancestor(repo_dir, a, b):
    if not (SHA_RE.match(a or "") and SHA_RE.match(b or "")):
        return False
    r = subprocess.run(["git", "-C", repo_dir, "merge-base", "--is-ancestor", a, b],
                       capture_output=True)
    return r.returncode == 0


def proof_clears(repo_dir, red, proof_head, main_head, merged=None):
    if not is_ancestor(repo_dir, red, proof_head):
        return False
    if is_ancestor(repo_dir, proof_head, main_head):
        return True
    return bool(merged) and is_ancestor(repo_dir, merged, main_head)


def reconcile(repo_dir, red, main_head, proof_head, proof_state, merged):
    """clear | reopen:<sha> | none. `merged` is the commit the PR landed as ('' when unmerged)."""
    landed = bool(merged) and is_ancestor(repo_dir, merged, main_head)
    if not landed:
        return "none"  # an unmerged PR proof never touches the tag
    if proof_state == "success":
        return "clear" if proof_clears(repo_dir, red, proof_head, main_head, merged) else "none"
    if proof_state in ("failure", "error"):
        return "reopen:" + merged
    return "none"  # pending: the tag stays, the proof is still running


def gate_decision(state):
    if state in ("success", "pending"):
        return True, "extended-proof is %s" % state
    return False, "extended-proof is %s: a fix group needs a green or running proof" % (state or "missing")


def proof_line(run_id, conclusion):
    return "Extended proof: run %s %s" % (run_id, conclusion)


# only these events run the FULL suite (ci_select_tests.py); a push run is bounded and proves nothing
FLAKE_EVENTS = ("schedule", "workflow_dispatch")


def flake_decision(sha, this_run_id, runs_json):
    """T-4739: ('flake', green_run_id) when another FULL run of the SAME sha concluded success.

    `runs_json` is the text of the API answer (`{"workflow_runs": [...]}`). Anything unreadable,
    missing or of another sha is NOT a flake: fail closed, the marker sets the tag as before.
    """
    import json
    try:
        runs = json.loads(runs_json)["workflow_runs"]
        for r in runs:
            if (r.get("head_sha") == sha and r.get("conclusion") == "success"
                    and str(r.get("id")) != str(this_run_id)
                    and r.get("event") in FLAKE_EVENTS):
                return "flake", str(r["id"])
    except (ValueError, KeyError, TypeError, AttributeError):
        return "red", ""
    return "red", ""


def twin_decision(failed_names, twin_jobs):
    """T-4818: ('twin', {job name: push run id}) when every failed job has a green PUSH twin.

    `twin_jobs` is a list of {"run_id", "event", "name", "conclusion"}; only event == push and
    conclusion == success count. Empty or unreadable input is NOT a twin: fail closed.
    """
    names = [n for n in (failed_names or []) if n]
    if not names or not isinstance(twin_jobs, list):
        return "red", {}
    green = {}
    for j in twin_jobs:
        if (isinstance(j, dict) and j.get("event") == "push"
                and j.get("conclusion") == "success" and j.get("name")):
            green.setdefault(j["name"], str(j.get("run_id")))
    if all(n in green for n in names):
        return "twin", {n: green[n] for n in names}
    return "red", {}


def twin_line(sha, red_id, twins, clear=False):
    green_ids = sorted(set(twins.values()))
    return "%s: sha %s red in run %s, every failed job (%s) green in push run %s" % (
        "cleared" if clear else "twin", sha, red_id, ", ".join(sorted(twins)), ", ".join(green_ids))


def flake_line(sha, red_id, green_id, partitions):
    return "flake: sha %s red in run %s, green in run %s (failed: %s)" % (
        sha, red_id, green_id, ", ".join(partitions) or "unknown")


def main(argv):
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="cmd", required=True)
    d = sub.add_parser("dispatch-check")
    d.add_argument("--event", required=True)
    d.add_argument("--title", required=True)
    d.add_argument("--tag-exists", choices=["0", "1"], required=True)
    d.add_argument("--base-repo", required=True)
    d.add_argument("--head-repo", default="")
    d.add_argument("--head-ref", default="")
    c = sub.add_parser("proof-clears")
    c.add_argument("--repo-dir", default=".")
    c.add_argument("--red", required=True)
    c.add_argument("--proof", required=True)
    c.add_argument("--main", required=True)
    c.add_argument("--merged", default="")
    r = sub.add_parser("reconcile")
    r.add_argument("--repo-dir", default=".")
    r.add_argument("--red", required=True)
    r.add_argument("--main", required=True)
    r.add_argument("--proof", required=True)
    r.add_argument("--state", required=True)
    r.add_argument("--merged", default="")
    g = sub.add_parser("gate")
    g.add_argument("--state", default="")
    l = sub.add_parser("proof-line")
    l.add_argument("--run-id", required=True)
    l.add_argument("--conclusion", required=True)
    f = sub.add_parser("flake-check")
    f.add_argument("--sha", required=True)
    f.add_argument("--run-id", required=True)
    f.add_argument("--runs-file", default="")
    f.add_argument("--partitions-file", default="")
    t = sub.add_parser("twin-check")
    t.add_argument("--sha", required=True)
    t.add_argument("--run-id", required=True)
    t.add_argument("--failed-file", default="")
    t.add_argument("--twins-file", default="")
    t.add_argument("--clear", action="store_true")
    a = p.parse_args(argv)

    if a.cmd == "twin-check":
        import json
        try:
            failed = [x.strip() for x in open(a.failed_file).read().splitlines() if x.strip()]
            jobs = json.loads(open(a.twins_file).read())
        except (OSError, ValueError):
            failed, jobs = [], None
        kind, twins = twin_decision(failed, jobs)
        if kind == "twin":
            print(twin_line(a.sha, a.run_id, twins, a.clear))
            return 0
        print("red")
        return 1

    if a.cmd == "flake-check":
        try:
            text = open(a.runs_file).read() if a.runs_file else ""
        except OSError:
            text = ""
        try:
            parts = [x.strip() for x in open(a.partitions_file).read().splitlines() if x.strip()] \
                if a.partitions_file else []
        except OSError:
            parts = []
        kind, green = flake_decision(a.sha, a.run_id, text)
        if kind == "flake":
            print(flake_line(a.sha, a.run_id, green, parts))
            return 0
        print("red")
        return 1

    if a.cmd == "dispatch-check":
        ok, why = dispatch_decision(a.event, a.title, a.tag_exists == "1", a.base_repo,
                                    a.head_repo, a.head_ref)
        print("dispatch=%s reason=%s" % ("true" if ok else "false", why))
        return 0
    if a.cmd == "proof-clears":
        ok = proof_clears(a.repo_dir, a.red, a.proof, a.main, a.merged)
        print("clears=%s" % ("true" if ok else "false"))
        return 0 if ok else 1
    if a.cmd == "reconcile":
        print(reconcile(a.repo_dir, a.red, a.main, a.proof, a.state, a.merged))
        return 0
    if a.cmd == "gate":
        ok, why = gate_decision(a.state)
        print(("ok: " if ok else "BLOCK: ") + why)
        return 0 if ok else 1
    if a.cmd == "proof-line":
        print(proof_line(a.run_id, a.conclusion))
        return 0
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
