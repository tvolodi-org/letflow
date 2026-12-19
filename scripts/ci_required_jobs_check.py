#!/usr/bin/env python3
"""T-4749: every job of the CI workflow marked REQUIRED must be a leg of the aggregator.

A job is marked (convention: "REQUIRED leg: required by the aggregator", exact case; ruleset-context
wording elsewhere does not count) when the comment block above it (a blank line may sit between), or its `name:`, contains the word
REQUIRED. The aggregator (default job `backend`) must list it in `needs` and must read its
result (`needs.<job>.result`) in its steps, so a red or skipped leg fails the gate closed.
Text parsing only (no YAML library): the workflow is regular. Exit 1 lists the jobs.
"""
import argparse
import re
import sys


def parse(text):
    lines = text.split("\n")
    start = next(i for i, l in enumerate(lines) if l.rstrip() == "jobs:")
    jobs, order = {}, []
    for i in range(start + 1, len(lines)):
        m = re.match(r"^  ([A-Za-z0-9_-]+):\s*$", lines[i])
        if m:
            order.append((m.group(1), i))
    for n, (name, i) in enumerate(order):
        end = order[n + 1][1] if n + 1 < len(order) else len(lines)
        j, block = i - 1, []
        while j > start and lines[j].strip() == "":
            j -= 1
        while j > start and lines[j].startswith("  #"):
            block.append(lines[j])
            j -= 1
        body = "\n".join(lines[i + 1:end])
        nm = re.search(r"^    name:\s*(.*)$", body, re.M)
        nd = re.search(r"^    needs:\s*(.*)$", body, re.M)
        needs = []
        if nd:
            needs = re.findall(r"[A-Za-z0-9_-]+", nd.group(1).strip("[] "))
        jobs[name] = {
            "required": any("REQUIRED" in b for b in block) or bool(nm and "REQUIRED" in nm.group(1)),
            "needs": needs,
            "body": body,
        }
    return jobs


def check(text, aggregator="backend"):
    jobs = parse(text)
    if aggregator not in jobs:
        return [f"aggregator job '{aggregator}' not found"]
    agg = jobs[aggregator]
    problems = []
    for name, j in jobs.items():
        if not j["required"] or name == aggregator:
            continue
        if name not in agg["needs"]:
            problems.append(f"{name}: marked REQUIRED but not in `needs` of '{aggregator}'")
        elif f"needs.{name}.result" not in agg["body"]:
            problems.append(f"{name}: in `needs` of '{aggregator}' but its result is not read by the aggregator")
        else:
            var = re.search(r"(\w+):\s*\$\{\{\s*needs\.%s\.result" % re.escape(name), agg["body"])
            ok = var and re.search(
                r"require\s+'[^']*'\s+\"\$\{?%s(:-)?\}?\"\s+success" % var.group(1), agg["body"]
            )
            if not ok:
                problems.append(f"{name}: the aggregator has no `require ... success` line for its result")
    return problems


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--workflow", default=".github/workflows/ci.yml")
    ap.add_argument("--aggregator", default="backend")
    a = ap.parse_args(argv)
    with open(a.workflow, encoding="utf-8") as f:
        problems = check(f.read(), a.aggregator)
    for p in problems:
        print("::error::" + p)
    if problems:
        return 1
    print("ci_required_jobs_check: every REQUIRED job is covered by the aggregator")
    return 0


if __name__ == "__main__":
    sys.exit(main())
