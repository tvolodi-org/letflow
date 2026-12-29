#!/usr/bin/env bash
# Runs the suite as N parallel `mix test --partitions N` processes and
# aggregates their real reported counts into one combined total.
#
# Why bash and not POSIX sh (a deliberate deviation from
# scripts/timed_test.sh's `#!/bin/sh` precedent, not a silent
# inconsistency): this script needs PID-indexed bookkeeping across N
# background jobs (`pids[i]`, `exits[i]`, per-partition counts), which is
# materially simpler with bash arrays than with POSIX-sh workarounds.
# bash is present on every host this repo's dev/CI guide names (Linux,
# per docs/guides/backend_developer_guide.md).
#
# What this does, in order (see lib/letflow/design/req113-parallel-test-
# runner.md for the full design/rationale this implements):
#   0. Derive N: $TEST_PARALLEL_N env override, else `nproc`, else
#      `getconf _NPROCESSORS_ONLN`, else hard-fail (never a hardcoded
#      fallback number).
#   1. `MIX_ENV=test mix compile` exactly once, before any partition is
#      launched, so no two partition processes ever race to compile the
#      same _build/test artifacts.
#   2. Launch N background `MIX_TEST_PARTITION=<i> mix test --partitions N
#      --no-color "$@"` processes (1-based partition indices, as required
#      by Mix's own MIX_TEST_PARTITION contract), each partition's
#      stdout+stderr captured to its own log file under a `mktemp -d`
#      temp directory.
#   3. Wait for each one individually (`wait "$pid"` per PID, not a bare
#      `wait`) so each partition's own exit code is recoverable.
#   4. Parse each partition's log for its ExUnit summary -- a
#      `"Result: <passed>[/<total>] passed [(<type breakdown>)]"` line
#      (always present) plus an optional `"Failed: <n> <type>[, ...]"`
#      line (present only when that partition had real failures) -- and
#      sum properties/tests/failures across all partitions into one
#      combined total, cross-checking each partition's parsed failure
#      count against its process exit code (see design doc section 2.2:
#      on this toolchain exit 2, not 1, is the normal "had ExUnit
#      failures" code).
#   5. The parsed failure count (not the raw per-partition exit code) is
#      the authoritative success signal: exit 0 only if every partition
#      has a Result: line and 0 parsed failures; exit 1 otherwise.
#
# Usage: scripts/test_parallel.sh [args passed through to every
# partition's `mix test` invocation, e.g. a path filter or --seed]
#
# Overridable knob: TEST_PARALLEL_N=<positive integer> to force the
# partition count instead of deriving it from nproc/getconf.
#
# Q-1037 / GH #2364 sharding (backend gate split across several CI runners;
# default-off -- with none of these set, TOTAL=N and OFFSET=0, i.e. exactly
# the single-runner behaviour above):
#   ExUnit assigns test FILES to partitions round-robin over the sorted file
#   list (Mix.Tasks.Test: rem(index, total) == MIX_TEST_PARTITION - 1; the
#   partition must be in 1..total and `--partitions` only sets total). So M
#   shards that each run N consecutive partition numbers of a TOTAL = N*M
#   partition space execute disjoint, exhaustive slices of the suite.
#   TEST_PARALLEL_TOTAL   (default N) size of the whole partition space; the
#       value handed to every partition as `mix test --partitions`.
#   TEST_PARALLEL_OFFSET  (default 0) this runner executes global partitions
#       OFFSET+1 .. OFFSET+N (requires OFFSET+N <= TOTAL).
#   TEST_PARALLEL_SHARD=K/M  sugar for TOTAL=N*M, OFFSET=(K-1)*N (1 <= K <= M);
#       explicit TOTAL/OFFSET are ignored when SHARD is set.
#   N MUST be identical on every shard (CI pins TEST_PARALLEL_N=4), otherwise
#   the shards' slices do not tile the partition space.
#   Everything keyed by the partition index is GLOBAL (MIX_TEST_PARTITION, DB
#   letflow_test<i>, _build/test-partition-<i>, create-<i>.log,
#   partition-<i>.log, partition-<i>.ready, the `partition <i>:` summary
#   lines); pool-size / connection arithmetic stays on the local N, since each
#   runner has its own Postgres. Only when sliced, an extra `test_parallel:
#   slice F..L of T` line is printed and the last line ends
#   `... partitions reported (slice F..L of T)`; unsliced output is unchanged.
#
# GH #2380 step 2 (balanced shards, opt-in): TEST_PARALLEL_MANIFEST=<file> gives each global
#   partition its own list of test files instead of Mix's round-robin over the sorted file list.
#   The manifest (test/shard_manifest.txt, built by scripts/test_shard_plan.sh) has the
#   header `# partitions: P`, which must equal TOTAL (N*M), and each partition of this runner's
#   slice must get at least one file; otherwise the run exits 1 before anything is compiled. A
#   test file on disk the manifest does not list runs in one partition chosen by a hash of its
#   path, and a line for a file that is gone is skipped; both are logged, not errors (see the
#   manifest block below). A partition then runs `mix test <its files>` with no `--partitions`,
#   since Mix would filter an explicit file list again. Unset, nothing changes.
#
# Q-1037 / GH #2364 observability + diagnostic hooks (all default-off or
# log-only; with nothing set the partitions' mix commands are unchanged):
#   TEST_PARALLEL_EXTRA_ARGS   (default empty) whitespace-split words appended
#       to every partition's `mix test` command AFTER "$@" (no glob expansion).
#       Intended throwaway setting for timing investigations:
#         TEST_PARALLEL_EXTRA_ARGS="--slowest 40 --slowest-modules 25"
#   TEST_PARALLEL_PRINT_SLOWEST (default 0) when 1, Step 4 echoes each
#       partition log's ExUnit "slowest" blocks to the job log, every line
#       prefixed `test_parallel: partition N slowest: ` (needs --slowest /
#       --slowest-modules in the extra args to have anything to print).
#   Always printed (stdout): one `test_parallel: runner nproc=.. cpu=..
#       memtotal_kb=.. loadavg=..` line, one `test_parallel: partition N
#       elapsed=<s>s start=<utc> end=<utc>` line per partition, and one
#       `test_parallel: phase elapsed=<s>s` line. CAVEAT: partitions are
#       waited in index order, so `end` is stamped when this script's own
#       `wait` for that partition returns; `wait` on an already-finished
#       child returns immediately, so a later partition's end/elapsed is an
#       upper bound (>= its true end) whenever an earlier partition finished
#       after it.
#
# Overridable knob: TEST_PARALLEL_KEEP_LOGS=<any non-empty value> to keep the
# per-partition tmp_dir (create/migrate + test logs) even after a fully clean
# (exit 0) run -- see ISS-0699 below. Unset by default, meaning a clean run's
# tmp_dir is removed automatically; a run with any real failures always
# preserves it regardless of this var.
#
# T-2652 (CI hang diagnosis): two more bounds, so a stalled step fails LOUDLY
# and names itself instead of letting the shard run into the CI job limit:
#   TEST_PARALLEL_FILE_TIMEOUT_S (default 120) -- per-TEST-FILE stall limit.
#       A test file that starts no test and finishes no test for this many
#       seconds is killed, and the file's name is printed. The limit is a
#       STALL limit (time since the file's last test start), not a total file
#       duration: in the measured corpus the slowest FILE takes ~288 s (nightly
#       run 45000653967, shard 1/8, --slowest-modules) while the slowest single
#       TEST takes ~26 s, so a total-duration limit would kill healthy files and
#       a stall limit does not. 0 disables the limit.
#       T-3319: a single test that is legitimately longer than the limit says so
#       with `@moduletag file_stall_limit_s: <seconds>` (or `@tag`); the marker
#       publishes it as `limit=`, and while that test runs the watchdog uses the
#       LARGER of the two. Keep it under TEST_PARALLEL_OUTPUT_TIMEOUT_S: a test
#       running alone prints nothing. (Run 46198142800: a one-test file needing
#       63 s on an idle host was killed after 121 s on a loaded runner.)
#   TEST_PARALLEL_CREATE_TIMEOUT_S (default 300) -- bound on the whole
#       create+migrate phase (Step 1.7). A `mix ecto.create`/`ecto.migrate`
#       that never returns used to hang the shard until the CI job limit (see
#       run 45010058431, shard 3/8, 2026-11-22: the shard burned its whole
#       2700 s in this phase, before any partition had launched).
#       The bound covers the phase in full, INCLUDING the admission wait
#       inside the launch loop: with more partitions than the create cap the
#       loop waits for a create job to finish before the last partition is
#       even launched, so the bound is armed before that loop starts.
#       0 disables the limit.
#   The file-level limit needs to know which file is running right now; the
#   suite publishes that into $tmp_dir/markers/current-<partition>.txt (see
#   test/support/file_timeout_marker.ex), and TEST_PARALLEL_FILE_MARKER_DIR is
#   exported for the partitions so the marker formatter is installed.
#
# T-2692 (CI partition watchdog): one more bound, on the PARTITION's OUTPUT
# rather than on the suite's own progress marker:
#   TEST_PARALLEL_OUTPUT_TIMEOUT_S (default 480) -- a partition whose log has
#       not grown for this many seconds is killed, and the kill is reported BY
#       NAME: the last test that started, the ExUnit seed that run used, and
#       the runner's load at that moment. Why this exists: push CI run
#       45184714218 (2026-11-23) lost a job to the 30-minute job timeout in
#       the isolated tails, and extended run 45221672326 (attempt 1, shard
#       6/8, partition 23) hung with a Postgrex "owner timed out ... owned the
#       connection for longer than 120000ms" on letflow_test23 and nothing
#       named the test that was running. A partition that says nothing for
#       eight minutes is not making progress, and the job timeout is a far
#       worse way to learn that than a named, bounded kill.
#       The signal is the partition LOG's byte count, not its line count:
#       ExUnit's CLI formatter writes one "." per finished test and NO
#       newline (see ex_unit/lib/ex_unit/cli_formatter.ex), so a healthy
#       partition grows its log without ever adding a line -- counting lines
#       would fire on every healthy partition. The byte count is flushed per
#       write (verified: a redirected `IO.write(".")` lands in the file
#       immediately), so it is an honest progress signal.
#       The limit is a bound on SILENCE, and a partition's boot (the schema
#       preflight and the tenant-template build in test/test_helper.exs) is
#       silent by nature -- a host whose boot is slower than the limit should
#       raise it. The default is four times the per-file stall limit above,
#       which the suite has shipped since T-2652, so the margin here is the
#       more generous of the two.
#       0 disables the limit.
#
# Overridable knob: TEST_PER_PARTITION_HEADROOM=<non-negative integer>
# (default 0, a deliberate no-op -- N*0=0 leaves Step 1.5's formula
# unchanged) -- ISS-0287 §4.1, adds an N-scaling connection-budget margin
# (N * TEST_PER_PARTITION_HEADROOM) to Step 1.5's pool clamp, for once a
# real per-partition overshoot has been measured (see
# lib/letflow/design/iss0287-pool-headroom-n-scaling.md §4.1/OQ-2).
#
# Overridable knob: TEST_PARALLEL_SAMPLE_CONNECTIONS=<any non-empty value>
# (default unset/off) -- ISS-0287 §4.3, opt-in pg_stat_activity
# connection-count sampler logged to the run's own tmp_dir, purely
# diagnostic (see design doc §4.3). Zero cost when unset.
#
# ISS-0222: running this script again immediately after a prior full-suite run
# on the same host (no gap between two consecutive launches) can produce a
# transient "too_many_connections"/DBConnection.ConnectionError in one
# partition -- a launch-time connection-count spike, not steady-state pool
# exhaustion (pg_stat_activity showed the DB well under max_connections both
# during and immediately after the failure). If you hit this, wait a few
# seconds and re-run rather than assuming a real regression.
#
# ISS-0219: on a host whose `nproc`-derived N exceeds what its Postgres
# instance/CPU budget can sustain, every partition can crash outright during
# `ecto.create`/`ecto.migrate` (DBConnection.ConnectionError + a build-
# directory lock contention message), before any partition ever reaches a
# Result: line. This is NOT fixed by capping N in this script's own
# derivation logic -- req113-parallel-test-runner.md's AC4 (see design doc
# section 4.1) requires N to derive from a real signal (env override or
# nproc/getconf) and explicitly forbids a hardcoded fallback number anywhere
# in this script's body, so silently capping the auto-derived value here
# would re-decide that acceptance criterion rather than respect it. If N
# derived from nproc/getconf crashes every partition before any Result: line,
# set TEST_PARALLEL_N explicitly to a smaller value for this host (4 has
# been verified clean on the host this note was written from) rather than
# assuming a code regression.

set -u

# ISS-0917 §3.2 step 1: enable bash job control (`set -m`) so every
# backgrounded job launched from here on (Step 2's partitions in
# particular) gets its OWN process group, with pgid == the job's own pid
# (bash's own job-control convention, not something this script computes).
# This is the "equivalent job-control idiom" the design allows in place of
# an external `setsid` binary -- deliberately NOT `setsid`: this script also
# runs on Windows/Git-Bash hosts (this issue's own title names one), where
# `setsid` does not exist, while `set -m` is a bash builtin. It is what
# makes `kill -- -$pid` (a negative pid = "the whole process group", not
# just the immediate child) reach the real `erl.exe`/`beam.smp` grandchild a
# plain `kill $pid` or a default `timeout` invocation cannot -- the
# documented gap in docs/anti-patterns.md's zombie-BEAM entry. Side effect:
# bash may print its own "[N]+ Done/Terminated ..." job-control notices to
# this script's stderr as jobs complete -- harmless noise, not parsed by
# anything (the aggregator in Step 4 reads each partition's own redirected
# log file, never this script's own stdout/stderr).
set -m

# --- Step 0: derive N (AC4 -- never hardcoded) ---------------------------

n_source=""
if [ -n "${TEST_PARALLEL_N:-}" ] && printf '%s' "$TEST_PARALLEL_N" | grep -Eq '^[1-9][0-9]*$'; then
  N="$TEST_PARALLEL_N"
  n_source="env override"
elif command -v nproc >/dev/null 2>&1; then
  N=$(nproc)
  n_source="nproc"
elif command -v getconf >/dev/null 2>&1 && getconf _NPROCESSORS_ONLN >/dev/null 2>&1; then
  N=$(getconf _NPROCESSORS_ONLN)
  n_source="getconf"
else
  echo "test_parallel: ERROR could not derive partition count (no TEST_PARALLEL_N, no nproc, no getconf)" >&2
  exit 1
fi

if ! printf '%s' "$N" | grep -Eq '^[1-9][0-9]*$'; then
  echo "test_parallel: ERROR derived N='$N' (source: $n_source) is not a positive integer" >&2
  exit 1
fi

echo "test_parallel: N=$N (source: $n_source)"

# --- Step 0b: shard slice of the partition space (Q-1037 / GH #2364) -----
# See the header. Default (nothing set): TOTAL=N, OFFSET=0, FIRST=1, LAST=N,
# and no extra output line / summary suffix (output byte-identical to before).
TOTAL="$N"
OFFSET=0
if [ -n "${TEST_PARALLEL_SHARD:-}" ]; then
  if ! printf '%s' "$TEST_PARALLEL_SHARD" | grep -Eq '^[1-9][0-9]*/[1-9][0-9]*$'; then
    echo "test_parallel: ERROR TEST_PARALLEL_SHARD='$TEST_PARALLEL_SHARD' is not of the form K/M (positive integers)" >&2
    exit 1
  fi
  _shard_k="${TEST_PARALLEL_SHARD%%/*}"
  _shard_m="${TEST_PARALLEL_SHARD##*/}"
  if [ "$_shard_k" -gt "$_shard_m" ]; then
    echo "test_parallel: ERROR TEST_PARALLEL_SHARD='$TEST_PARALLEL_SHARD' has K=$_shard_k greater than M=$_shard_m" >&2
    exit 1
  fi
  TOTAL=$((N * _shard_m))
  OFFSET=$(((_shard_k - 1) * N))
else
  if [ -n "${TEST_PARALLEL_TOTAL:-}" ]; then
    if ! printf '%s' "$TEST_PARALLEL_TOTAL" | grep -Eq '^[1-9][0-9]*$'; then
      echo "test_parallel: ERROR TEST_PARALLEL_TOTAL='$TEST_PARALLEL_TOTAL' is not a positive integer" >&2
      exit 1
    fi
    TOTAL="$TEST_PARALLEL_TOTAL"
  fi
  if [ -n "${TEST_PARALLEL_OFFSET:-}" ]; then
    if ! printf '%s' "$TEST_PARALLEL_OFFSET" | grep -Eq '^[0-9]+$'; then
      echo "test_parallel: ERROR TEST_PARALLEL_OFFSET='$TEST_PARALLEL_OFFSET' is not a non-negative integer" >&2
      exit 1
    fi
    OFFSET="$TEST_PARALLEL_OFFSET"
  fi
fi
if [ $((OFFSET + N)) -gt "$TOTAL" ]; then
  echo "test_parallel: ERROR OFFSET=$OFFSET + N=$N exceeds TOTAL=$TOTAL -- this runner's slice does not fit the partition space" >&2
  exit 1
fi
FIRST=$((OFFSET + 1))
LAST=$((OFFSET + N))
slice_suffix=""
# Partitions this run launches (and so must report a Result: line). Equals N unless a selective plan
# (TEST_PARALLEL_PLAN) lowers LAST below OFFSET+N; full mode always checks all N.
expected_reports="$N"
if [ "$TOTAL" -ne "$N" ] || [ "$OFFSET" -ne 0 ]; then
  slice_suffix=" (slice $FIRST..$LAST of $TOTAL)"
  echo "test_parallel: slice $FIRST..$LAST of $TOTAL (TOTAL=$TOTAL OFFSET=$OFFSET)"
fi

# GH #2380 step 2: TEST_PARALLEL_MANIFEST=<file> assigns each test file to a global partition
# (built by scripts/test_shard_plan.sh) instead of Mix's round-robin over the sorted file list.
# Opt-in: unset, the partitions run `mix test --partitions TOTAL` exactly as before. Set, the
# manifest must be for this TOTAL, and every partition of this runner's slice must end up with
# at least one file. Checked here, before anything is compiled or launched, so a mismatched
# manifest never runs a partial slice.
#
# The manifest is a balance hint, not the list of what runs: a test file added or removed on main
# while a branch waits to merge must neither fail the run nor be dropped. So the effective
# assignment is built from the files on disk (`find test -name '*_test.exs'`, the set Mix itself
# would run): a listed file keeps its manifest partition; a file the manifest does not list goes to
# partition (h mod TOTAL) + 1, where h is the path's polynomial hash (h = (h*31 + code) mod
# 1000003 over its characters; printable ASCII counts by its code, any other character as 0); a
# manifest line whose file is gone is skipped. Every file on disk thus runs in exactly one partition of exactly one shard.
# Unlisted and stale files are logged, with their count, as the signal that the manifest needs
# `scripts/test_shard_plan.sh --append` for balance; they are not an error.
# test/support/test_shard_manifest.ex mirrors this rule for the coverage tests: keep them in step.
manifest_path="${TEST_PARALLEL_MANIFEST:-}"
manifest_effective=""
if [ -n "$manifest_path" ]; then
  if [ ! -r "$manifest_path" ]; then
    echo "test_parallel: ERROR TEST_PARALLEL_MANIFEST='$manifest_path' is not readable" >&2
    exit 1
  fi
  manifest_total=$(tr -d '\r' < "$manifest_path" | sed -n 's/^# partitions: \([1-9][0-9]*\)$/\1/p' | head -n 1)
  if [ -z "$manifest_total" ] || [ "$manifest_total" -ne "$TOTAL" ]; then
    echo "test_parallel: ERROR TEST_PARALLEL_MANIFEST='$manifest_path' is for ${manifest_total:-no} partitions but this run has TOTAL=$TOTAL -- refusing to run a partial or mismatched slice (regenerate it with scripts/test_shard_plan.sh)" >&2
    exit 1
  fi
  # One "<partition> <path> <listed|unlisted|stale>" line per manifest line and per file on disk.
  manifest_effective=$(
    {
      tr -d '\r' < "$manifest_path" | awk '!/^#/ && NF >= 2 { print "L " $1 " " $2 }'
      if [ -d test ]; then find test -name '*_test.exs' | LC_ALL=C sort | sed 's/^/D /'; fi
    } | awk -v T="$TOTAL" '
      BEGIN { for (c = 32; c < 127; c++) ord[sprintf("%c", c)] = c }
      $1 == "L" { if (!($3 in part)) { part[$3] = $2; order[++n] = $3 }; next }
      $1 == "D" { path = substr($0, 3); disk[path] = 1; if (!(path in part)) unlisted[++u] = path }
      END {
        for (k = 1; k <= n; k++) {
          path = order[k]
          print part[path], path, ((path in disk) ? "listed" : "stale")
        }
        for (k = 1; k <= u; k++) {
          path = unlisted[k]; h = 0
          for (c = 1; c <= length(path); c++) h = (h * 31 + ord[substr(path, c, 1)]) % 1000003
          print h % T + 1, path, "unlisted"
        }
      }
    '
  )
  i="$FIRST"
  while [ "$i" -le "$LAST" ]; do
    manifest_count=$(printf '%s\n' "$manifest_effective" | awk -v p="$i" '$1 == p && $3 != "stale" { n++ } END { print n + 0 }')
    if [ "$manifest_count" -eq 0 ]; then
      echo "test_parallel: ERROR TEST_PARALLEL_MANIFEST='$manifest_path' lists no test file for partition $i -- refusing to run an empty partition" >&2
      exit 1
    fi
    i=$((i + 1))
  done
  echo "test_parallel: partitions $FIRST..$LAST take their files from $manifest_path"
  printf '%s\n' "$manifest_effective" | awk -v f="$FIRST" -v l="$LAST" '
    $3 == "unlisted" && $1 >= f && $1 <= l { print "test_parallel: unlisted file " $2 " -> partition " $1 }
    $3 == "stale" && $1 >= f && $1 <= l { print "test_parallel: stale manifest line " $2 " (partition " $1 ") skipped, file not on disk" }
  '
  manifest_drift=$(printf '%s\n' "$manifest_effective" | awk '$3 != "listed" { n++ } END { print n + 0 }')
  if [ "$manifest_drift" -gt 0 ]; then
    echo "test_parallel: manifest drift: $manifest_drift test file(s) unlisted or stale in $manifest_path (all partitions); balance only, run scripts/test_shard_plan.sh --append"
  fi
fi

# T-1297: TEST_PARALLEL_PLAN=<file> replaces the manifest's file lists with an explicit plan made
# by scripts/ci_select_tests.py (selective CI run): lines `<global partition> <test path>`. Only the
# lines for this runner's slice count; they must fill FIRST..FIRST+k-1 without a gap, and LAST is
# lowered to that k, so a shard with less to do runs fewer partitions (no empty partition, which
# `mix test` would turn into "run everything"). No line for the slice: nothing to run, exit 0.
# Needs the manifest (its header still has to match TOTAL). Unset, nothing changes.
plan_path="${TEST_PARALLEL_PLAN:-}"
# T-5420: the plan is this run's alone. A test that runs this script again (the unit tier, in every
# pull-request shard) must not inherit it.
unset TEST_PARALLEL_PLAN
if [ -n "$plan_path" ]; then
  if [ -z "$manifest_path" ] || [ ! -r "$plan_path" ]; then
    echo "test_parallel: ERROR TEST_PARALLEL_PLAN='$plan_path' needs a readable plan file and TEST_PARALLEL_MANIFEST" >&2
    exit 2
  fi
  manifest_effective=$(tr -d '\r' < "$plan_path" | awk -v f="$FIRST" -v l="$LAST" 'NF >= 2 && $1 >= f && $1 <= l { print $1, $2, "listed" }')
  plan_k=$(printf '%s\n' "$manifest_effective" | awk 'NF { seen[$1] = 1 } END { n = 0; for (k in seen) n++; print n }')
  if [ "$plan_k" -eq 0 ]; then
    echo "test_parallel: plan $plan_path has no test for partitions $FIRST..$LAST; nothing to run in this slice"
    exit 0
  fi
  plan_last=$((FIRST + plan_k - 1))
  if [ "$(printf '%s\n' "$manifest_effective" | awk -v l="$plan_last" 'NF && $1 > l { n++ } END { print n + 0 }')" -ne 0 ]; then
    echo "test_parallel: ERROR plan $plan_path leaves a gap: partitions must be $FIRST..$plan_last without holes" >&2
    exit 2
  fi
  LAST="$plan_last"
  expected_reports=$((LAST - FIRST + 1))
  # T-1318: the plan lowered LAST, so only FIRST..LAST partitions are launched and can report.
  echo "test_parallel: selective plan $plan_path: partitions $FIRST..$LAST, $(printf '%s\n' "$manifest_effective" | grep -c .) test file(s)"
fi

# --- Step 1: pre-compile MIX_ENV=test exactly once (AC5) -----------------

_tp_cpu="unknown"; _tp_mem="unknown"; _tp_load="unknown"
[ -r /proc/cpuinfo ] && _tp_cpu=$(grep -m1 -E '^model name' /proc/cpuinfo 2>/dev/null | sed 's/^[^:]*: *//')
[ -n "$_tp_cpu" ] || _tp_cpu="unknown"
[ -r /proc/meminfo ] && _tp_mem=$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null)
[ -n "$_tp_mem" ] || _tp_mem="unknown"
if [ -r /proc/loadavg ]; then _tp_load=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)
elif command -v uptime >/dev/null 2>&1; then _tp_load=$(uptime 2>/dev/null | sed 's/.*load average[s]*: *//')
fi
[ -n "$_tp_load" ] || _tp_load="unknown"
echo "test_parallel: runner nproc=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo unknown) partitions=$N cpu=\"$_tp_cpu\" memtotal_kb=$_tp_mem loadavg=\"$_tp_load\""

echo "test_parallel: pre-compiling MIX_ENV=test (single compile, before any partition launches)"
MIX_ENV=test mix compile
compile_exit=$?
if [ "$compile_exit" -ne 0 ]; then
  echo "test_parallel: ERROR pre-compile failed with exit $compile_exit -- no partition launched" >&2
  exit "$compile_exit"
fi

# --- Step 1.4: verify host Postgres ceiling assumptions (ISS-0287 §4.2) ----
#
# Step 1.5 below treats TEST_MAX_CONNECTIONS/TEST_SUPERUSER_RESERVED as
# known facts about the real server (defaults 100/3), but they are
# hardcoded assumptions, not measurements -- decision 0009 already flags
# TEST_MAX_CONNECTIONS as host/container-config-dependent, and
# lib/letflow/design/iss0287-pool-headroom-n-scaling.md §3.1(3) names an
# unverified-ceiling mismatch as a candidate cause of the ISS-0287 N=8
# reopening. This step queries the real, live Postgres instance (if
# reachable) via `psql` and WARNs -- never hard-fails -- on a mismatch: a
# config-drift gap, not an arithmetic gap, and no formula change fixes a
# wrong input to a correct formula (design doc §4.2). It is best-effort
# evidence gathering, not a gate: missing `psql`, an unreachable DB, or any
# query failure all degrade to a single WARN and the script continues
# exactly as it would have before this step existed.
_test_parallel_db_port="${LETFLOW_DB_PORT:-}"
if [ -z "$_test_parallel_db_port" ] && [ -f ".env" ]; then
  _test_parallel_db_port=$(grep -E '^LETFLOW_DB_PORT=' ".env" | tail -n 1 | cut -d= -f2- | tr -d '[:space:]')
fi
_test_parallel_db_port="${_test_parallel_db_port:-5462}"
_test_parallel_db_host="${LETFLOW_DB_HOST:-localhost}"
_test_parallel_db_user="${LETFLOW_DB_USER:-letflow}"
_test_parallel_db_password="${LETFLOW_DB_PASSWORD:-letflow}"

if ! command -v psql >/dev/null 2>&1; then
  echo "test_parallel: WARN psql not found -- skipping host Postgres ceiling verification (ISS-0287 §4.2); TEST_MAX_CONNECTIONS/TEST_SUPERUSER_RESERVED assumptions unverified against the live server" >&2
else
  _live_max_conn=$(PGPASSWORD="$_test_parallel_db_password" psql -h "$_test_parallel_db_host" -p "$_test_parallel_db_port" -U "$_test_parallel_db_user" -d postgres -tAc "show max_connections;" 2>/dev/null | tr -d '[:space:]')
  _live_superuser_reserved=$(PGPASSWORD="$_test_parallel_db_password" psql -h "$_test_parallel_db_host" -p "$_test_parallel_db_port" -U "$_test_parallel_db_user" -d postgres -tAc "show superuser_reserved_connections;" 2>/dev/null | tr -d '[:space:]')

  if [ -z "$_live_max_conn" ] || [ -z "$_live_superuser_reserved" ]; then
    echo "test_parallel: WARN could not reach Postgres at $_test_parallel_db_host:$_test_parallel_db_port to verify host ceiling assumptions (ISS-0287 §4.2) -- continuing with configured/default TEST_MAX_CONNECTIONS/TEST_SUPERUSER_RESERVED unverified" >&2
  else
    _assumed_max_conn="${TEST_MAX_CONNECTIONS:-100}"
    _assumed_superuser_reserved="${TEST_SUPERUSER_RESERVED:-3}"
    _host_check_mismatch=0
    if [ "$_live_max_conn" != "$_assumed_max_conn" ]; then
      echo "test_parallel: WARN live Postgres max_connections=$_live_max_conn does not match assumed TEST_MAX_CONNECTIONS=$_assumed_max_conn -- set TEST_MAX_CONNECTIONS=$_live_max_conn explicitly if this is intentional (config-drift, not an arithmetic defect; see decision 0009's ISS-0287 §4.2 addendum)" >&2
      _host_check_mismatch=1
    fi
    if [ "$_live_superuser_reserved" != "$_assumed_superuser_reserved" ]; then
      echo "test_parallel: WARN live Postgres superuser_reserved_connections=$_live_superuser_reserved does not match assumed TEST_SUPERUSER_RESERVED=$_assumed_superuser_reserved -- set TEST_SUPERUSER_RESERVED=$_live_superuser_reserved explicitly if this is intentional (config-drift, not an arithmetic defect; see decision 0009's ISS-0287 §4.2 addendum)" >&2
      _host_check_mismatch=1
    fi
    if [ "$_host_check_mismatch" -eq 0 ]; then
      echo "test_parallel: host ceiling verified -- live max_connections=$_live_max_conn, superuser_reserved_connections=$_live_superuser_reserved match assumed/configured defaults"
    fi
  fi
fi

# --- Step 1.5: clamp per-partition pool_size to fit Postgres's ceiling ----
#
# ISS-0194: config/test.exs sizes each partition's own Ecto pool as
# schedulers_online()*2. N partitions launched concurrently (step 2 below)
# each open that many connections at once, and N*pool_size regularly
# exceeds Postgres max_connections (measured 2026-08-21: N=16, pool_size=32
# on a 16-core host -- 512 wanted against a max_connections of 100). See
# docs/migration/decisions/0009-test-parallel-pool-sizing.md for the
# tradeoff this clamp encodes and why a floor (never silently disabling
# parallelism entirely) was chosen over a hard failure.
#
# ISS-0287: TEST_MAX_CONNECTIONS - TEST_CONNECTION_HEADROOM alone treats
# TEST_MAX_CONNECTIONS as the full usable ceiling. It isn't: Postgres reserves
# superuser_reserved_connections off the top (TEST_SUPERUSER_RESERVED), and
# exactly one test in this suite opens a real Postgrex connection outside
# Letflow.Repo's Ecto pool, invisible to the N*TEST_POOL_SIZE arithmetic
# (TEST_NONPOOL_CONNECTION_RESERVE). See
# docs/migration/decisions/0009-test-parallel-pool-sizing.md's ISS-0287
# addendum for the full rationale and verification arithmetic.
#
# ISS-0515/ISS-0426: a second, distinct source now also falls outside this
# arithmetic -- executor_test.exs's isolated-partition self-check spawns a
# NESTED `mix test` subprocess (its own OS process/BEAM VM), which that
# test's own System.cmd/3 call now caps to a small, fixed-size Ecto pool
# (TEST_POOL_SIZE=4 passed via :env -- NOT 1; a pool of exactly 1 was tried
# first and caused its own DBConnection checkout-queue timeout under this
# file's `async: true`, see the test's own comment) rather than an entire
# uncapped sibling-partition-sized pool. TEST_NONPOOL_CONNECTION_RESERVE's
# default is bumped from 3 to 5 to reserve room for both named sources at once:
# the ISS-0287 reaper-test connection (at most 1 concurrently) plus this
# nested subprocess's full capped pool (up to 4 concurrently, by the cap
# above). They don't overlap in practice, but the reserve is sized for the
# worst case, not the common case. See
# docs/migration/decisions/0009-test-parallel-pool-sizing.md's ISS-0515
# addendum.
#
# GH #2630: hosted CI measured MORE connections than the reserve of 5 covers (a fifth process
# holding 19 idle connections on shard 1; one process at 30 against a pool of 20 on shard 2).
# Hypothesis, not proven: the owner of the fifth process is a test-spawned `mix` child that
# starts the app (login_directory key_status/retire_key, migrate_tenant_admins) and inherited
# TEST_POOL_SIZE. Those two sites are now capped to 4 slots by test/support/nested_mix.ex, at most
# one per partition, so the worst case is N*4. The shard-2 30-connection process is UNEXPLAINED
# and not addressed by that cap; the spare of 11 absorbs one such partition (92 of 97), not two.
# No run yet shows the cause gone (acceptance: 3 consecutive hosted runs, zero 53300). The default
# here stays 5 (local runs); ci.yml's "Run test shard" step sets TEST_NONPOOL_CONNECTION_RESERVE=16.
# Arithmetic (max 100, superuser 3, headroom 10, N=4): budget = 97 - 10 - 16 = 71, pool = 17,
# worst case 4*17 + 4*4 + 2 external = 86 of 97. See decision 0009's GH #2630 addendum.
#
# TEST_POOL_SIZE, if the caller already set it, is never overridden here --
# an explicit choice always wins over this clamp. ISS-0287 §4.1 (lib/letflow/design/iss0287-pool-headroom-n-scaling.md): TEST_PER_PARTITION_HEADROOM adds an N-scaling margin below, default 0 (no-op: N×0=0 reduces to today's formula exactly).
if [ -z "${TEST_POOL_SIZE:-}" ]; then
  max_conn="${TEST_MAX_CONNECTIONS:-100}"
  headroom="${TEST_CONNECTION_HEADROOM:-10}"
  min_pool="${TEST_MIN_POOL_SIZE:-2}"
  superuser_reserved="${TEST_SUPERUSER_RESERVED:-3}"
  nonpool_reserve="${TEST_NONPOOL_CONNECTION_RESERVE:-5}"
  per_partition_headroom="${TEST_PER_PARTITION_HEADROOM:-0}"

  if ! printf '%s' "$max_conn" | grep -Eq '^[1-9][0-9]*$'; then
    echo "test_parallel: ERROR TEST_MAX_CONNECTIONS='$max_conn' is not a positive integer" >&2
    exit 1
  fi

  if ! printf '%s' "$superuser_reserved" | grep -Eq '^[0-9]+$'; then
    echo "test_parallel: ERROR TEST_SUPERUSER_RESERVED='$superuser_reserved' is not a non-negative integer" >&2
    exit 1
  fi

  if ! printf '%s' "$nonpool_reserve" | grep -Eq '^[0-9]+$'; then
    echo "test_parallel: ERROR TEST_NONPOOL_CONNECTION_RESERVE='$nonpool_reserve' is not a non-negative integer" >&2
    exit 1
  fi

  if ! printf '%s' "$per_partition_headroom" | grep -Eq '^[0-9]+$'; then echo "test_parallel: ERROR TEST_PER_PARTITION_HEADROOM='$per_partition_headroom' is not a non-negative integer" >&2; exit 1; fi
  usable_ceiling=$((max_conn - superuser_reserved))
  budget=$((usable_ceiling - headroom - nonpool_reserve - (N * per_partition_headroom)))
  if [ "$budget" -lt "$min_pool" ]; then
    echo "test_parallel: ERROR TEST_MAX_CONNECTIONS=$max_conn minus TEST_SUPERUSER_RESERVED=$superuser_reserved minus TEST_CONNECTION_HEADROOM=$headroom minus TEST_NONPOOL_CONNECTION_RESERVE=$nonpool_reserve minus (N=$N times TEST_PER_PARTITION_HEADROOM=$per_partition_headroom) leaves no room for even the TEST_MIN_POOL_SIZE=$min_pool floor" >&2
    exit 1
  fi

  computed_pool=$((budget / N))
  if [ "$computed_pool" -lt "$min_pool" ]; then
    echo "test_parallel: WARN N=$N partitions would need pool_size=$computed_pool to fit within $budget connections (max_connections=$max_conn - superuser_reserved=$superuser_reserved - headroom=$headroom - nonpool_reserve=$nonpool_reserve - N*per_partition_headroom=$((N * per_partition_headroom))); clamping to the TEST_MIN_POOL_SIZE floor of $min_pool instead. This means N*pool_size ($((N * min_pool))) may still exceed the connection budget -- reduce N (TEST_PARALLEL_N=<n>) if you hit too_many_connections." >&2
    export TEST_POOL_SIZE="$min_pool"
  else
    export TEST_POOL_SIZE="$computed_pool"
  fi
  echo "test_parallel: TEST_POOL_SIZE=$TEST_POOL_SIZE (computed: N=$N, max_connections=$max_conn, superuser_reserved=$superuser_reserved, headroom=$headroom, nonpool_reserve=$nonpool_reserve, per_partition_headroom=$per_partition_headroom)"
else
  echo "test_parallel: TEST_POOL_SIZE=$TEST_POOL_SIZE (caller override, not computed)"
fi

# ISS-0297: exclude tests that need pool_size >= 100 (impossible at N >= 2)
if [ "$TEST_POOL_SIZE" -lt 100 ]; then
  high_pool_demand_exclude="--exclude high_pool_demand"
else
  high_pool_demand_exclude=""
fi

# --- Step 1.6: seed N per-partition build paths (sequential, before any ---
# --- partition backgrounds) -- ISS-0377 -----------------------------------
#
# Step 1 above compiles _build/test exactly once (AC5). Without this step,
# every partition launched in Step 2 would still point at that one shared
# _build/test tree for its *entire* run (not just the pre-compile), and
# each mix test process's own startup manifest/lock/consolidation-cache
# touches on that shared path race against sibling partitions -- tolerated
# (mostly) on POSIX, but a hard abort ("could not create hard link ...
# permission denied") on Windows/NTFS. Fix: give each partition its own
# _build/test-partition-<i> tree, seeded from the single compiled _build/
# test tree via a hardlink-preferring recursive copy, done sequentially
# (no concurrency) so the seed pass itself introduces no race. This is
# filesystem duplication of an already-compiled tree, not a recompile --
# it does not reintroduce the N-independent-compiles cost req113's AC5
# exists to avoid. See lib/letflow/design/iss0377-cross-platform-test-fixes.md
# Part B for the full rationale.
echo "test_parallel: seeding $N per-partition build paths from _build/test (sequential)"

i="$FIRST"
while [ "$i" -le "$LAST" ]; do
  partition_build_path="_build/test-partition-$i"
  rm -rf "$partition_build_path"

  if cp -al "_build/test" "$partition_build_path" 2>/dev/null; then
    : # hardlink-preserving copy succeeded (near-zero extra disk cost)
  elif cp -r "_build/test" "$partition_build_path"; then
    : # fallback: plain recursive copy on filesystems without hardlink support
  else
    echo "test_parallel: ERROR failed to seed $partition_build_path from _build/test -- no partition launched" >&2
    exit 1
  fi

  i=$((i + 1))
done

# --- Step 1.7: capped-concurrency pre-create/pre-migrate (ISS-0698) -------
#
# Root cause (see lib/letflow/design/iss0698-test-parallel-create-burst-fix.md
# for the full design): Step 2 below backgrounds all N partitions' `mix test`
# processes with no stagger. Each of those, via mix.exs's `test:` alias, used
# to independently run `ecto.create --quiet` then `ecto.migrate --quiet`
# before ever reaching the test phase -- and `ecto.migrate` calls
# Mix.Ecto.ensure_started/2, which starts a full Letflow.Repo pool at that
# partition's own TEST_POOL_SIZE. All N partitions hit this pool-open at the
# same wall-clock instant, transiently exceeding Postgres's max_connections
# even though Step 1.5's clamp already bounds steady-state N*TEST_POOL_SIZE
# test-phase demand -- this is a distinct, launch-time-synchronized pool-open
# the clamp was never sized to cover. Fix: run ecto.create+ecto.migrate here,
# sequentially within each partition but capped in flight across partitions,
# fully before Step 2 ever backgrounds a single test-phase process; Step 2's
# `mix test` invocations then pass LETFLOW_SKIP_ECTO_SETUP=1 so mix.exs's
# `test:` alias does not redundantly re-run (and re-burst) create/migrate.
#
# ISS-0699: tmp_dir below was never removed on any exit path, leaking one
# directory (partition create/test logs) per invocation -- ~280 accumulated
# on the host that filed this issue. Fix: a single `trap ... EXIT` registered
# right after tmp_dir is created (see lib/letflow/design/iss0699-test-
# parallel-tmpdir-cleanup-fix.md for the full design/rationale) removes it
# only on a clean (exit 0) run, unless TEST_PARALLEL_KEEP_LOGS is set --
# every nonzero-exit path (including the create/migrate failures at lines
# below that cite "$tmp_dir/create-$i.log" in their own error message)
# preserves it so that citation stays inspectable.

# The pids of the crash retry's own background jobs (T-4518, Step 3.6). Declared
# here, BEFORE the EXIT trap below can fire, so the trap's sweep never meets an
# unbound name (the same care the trap takes with the arrays it declares later).
declare -a crash_retry_pids=()

cleanup_tmp_dir() {
  local exit_code=$?          # MUST be the first statement -- capturing $?
                               # here is what recovers this script's own real
                               # exit status; any earlier statement would
                               # clobber it before it can be read.

  # ISS-1080 (RC-A): this trap is INHERITED by every `( ... ) &` subshell the
  # script forks (the per-partition watchdogs, the connection sampler). A
  # subshell that receives a fatal signal in the window between fork() and
  # bash resetting its inherited handlers runs this function IN THE CHILD with
  # $?=0, and the clean-exit branch at the bottom would `rm -rf "$tmp_dir"`
  # under the still-running parent (seen on CI: every partition-N.log "No such
  # file or directory", then "0/4 partitions reported"). Only the main shell
  # may clean up. BASHPID is the real pid of the current (sub)shell; $$ would
  # still be the main shell's pid inside a subshell. A killed subshell still
  # dies by its signal -- only the cleanup body is skipped.
  [ "${BASHPID:-$$}" = "$_tp_main_pid" ] || return 0

  # ISS-0287 §4.3: defensive kill of the opt-in connection sampler (started
  # in Step 2 below, if enabled) on ANY exit path, not just the normal one
  # after Step 3 -- so a background polling loop never outlives this script.
  if [ -n "${_test_parallel_sampler_pid:-}" ]; then
    kill "$_test_parallel_sampler_pid" 2>/dev/null
  fi

  # ISS-0917 §3.2 step 3 / AC6: reap any partition PID still alive at trap
  # time, on EVERY exit path (normal completion, the new Fix 2 hard-fail,
  # an external interruption, or any pre-existing `exit 1` path) -- not
  # just the tmp-dir/sampler cleanup above. `pids[]` is declared later in
  # the script (Step 2) but expands to an empty list here under `set -u` if
  # this trap fires before Step 2 is ever reached (e.g. an early Step 1
  # failure), so this is safe at every exit point, not just the late ones.
  # `kill -TERM -- "-$pid"` targets the WHOLE process group (pgid == pid,
  # per Step 2's `set -m`), not just the immediate child -- reaching the
  # real erl.exe/beam.smp grandchild the zombie-BEAM anti-pattern entry
  # names as the actual gap in a plain `kill $pid`.
  _reap_pgid=0
  for _idx in "${!pids[@]}"; do
    _pid="${pids[$_idx]}"
    if kill -0 "$_pid" 2>/dev/null; then
      echo "test_parallel: EXIT trap reaping still-alive partition $_idx (pid=$_pid) -- sending TERM to its process group" >&2
      kill -TERM -- "-$_pid" 2>/dev/null
      _reap_pgid=1
    fi
  done
  if [ "$_reap_pgid" -eq 1 ]; then
    sleep "${TEST_PARALLEL_PARTITION_KILL_GRACE_S:-10}"
    for _idx in "${!pids[@]}"; do
      _pid="${pids[$_idx]}"
      if kill -0 "$_pid" 2>/dev/null; then
        echo "test_parallel: EXIT trap partition $_idx still alive after TERM+grace -- escalating to KILL on its process group" >&2
        kill -KILL -- "-$_pid" 2>/dev/null
      fi
    done
  fi

  # T-4518: the crash retry's own job (Step 3.6) is a background job like the
  # partitions, so the same sweep reaches it: under `set -m` it has its own
  # process group, and `kill -- -$pid` signals the whole tree (mix + the
  # erl.exe/beam.smp grandchild). A script that dies while a retry is running
  # must not leave that BEAM behind -- it would keep running the partition's
  # tests (holding its DB schema) after the runner moved on.
  _crash_reap=0
  for _idx in "${!crash_retry_pids[@]}"; do
    _pid="${crash_retry_pids[$_idx]}"
    if kill -0 "$_pid" 2>/dev/null; then
      echo "test_parallel: EXIT trap reaping still-alive crash-retry job (pid=$_pid) -- sending TERM to its process group" >&2
      kill -TERM -- "-$_pid" 2>/dev/null
      _crash_reap=1
    fi
  done
  if [ "$_crash_reap" -eq 1 ]; then
    sleep "${TEST_PARALLEL_PARTITION_KILL_GRACE_S:-10}"
    for _idx in "${!crash_retry_pids[@]}"; do
      _pid="${crash_retry_pids[$_idx]}"
      if kill -0 "$_pid" 2>/dev/null; then
        echo "test_parallel: EXIT trap crash-retry job still alive after TERM+grace -- escalating to KILL on its process group" >&2
        kill -KILL -- "-$_pid" 2>/dev/null
      fi
    done
  fi

  # Per-partition watchdogs (Step 2) are no longer needed once we're
  # tearing down -- kill any still-sleeping ones so they don't linger past
  # this script's own exit. Kill the watchdog's whole PROCESS GROUP (its
  # pgid == its pid under `set -m`), not just the subshell: the subshell's
  # `sleep "$partition_timeout_s"` child would otherwise survive as an
  # orphan that keeps this script's inherited stdout/stderr pipe open for
  # up to partition_timeout_s, and a reader of that pipe (the Elixir
  # `mix letflow.check.test` Port) does not see EOF / the exit status
  # until the orphan exits. A plain pid kill follows the group kill unconditionally (GH #2457):
  # the group signal can report success yet miss the subshell on git-bash, and the
  # subshell's TERM trap is what kills its sleep.
  for _idx in "${!watchdog_pids[@]}"; do
    kill -- "-${watchdog_pids[$_idx]}" 2>/dev/null
    kill "${watchdog_pids[$_idx]}" 2>/dev/null
  done
  # T-2652: the create-phase deadline sentinel (Step 1.7) and the per-partition
  # file-timeout watchdogs (Step 2) must not outlive this script either.
  if [ -n "${create_deadline_pid:-}" ]; then
    kill -- "-${create_deadline_pid}" 2>/dev/null
    kill "${create_deadline_pid}" 2>/dev/null
  fi
  for _idx in "${!file_watchdog_pids[@]}"; do
    kill -- "-${file_watchdog_pids[$_idx]}" 2>/dev/null
    kill "${file_watchdog_pids[$_idx]}" 2>/dev/null
  done
  # T-2692: the per-partition output-silence watchdogs must not outlive this
  # script either -- same reasoning as the file watchdogs above.
  for _idx in "${!output_watchdog_pids[@]}"; do
    kill -- "-${output_watchdog_pids[$_idx]}" 2>/dev/null
    kill "${output_watchdog_pids[$_idx]}" 2>/dev/null
  done
  # Signal delivery is asynchronous: the subshell's TERM trap (which kills its sleep) runs
  # only after we return. Give the watchdogs up to ~5 s to finish so the sleeps are gone
  # before this script exits (GH #2457); bounded, never waits on a watchdog that ignored it.
  _wd_polls=0
  while [ "$_wd_polls" -lt 50 ]; do
    _wd_alive=0
    for _idx in "${!watchdog_pids[@]}"; do
      # re-send TERM: the first one can be lost or leave a subshell stuck in a fork
      if kill -0 "${watchdog_pids[$_idx]}" 2>/dev/null; then
        _wd_alive=1
        kill "${watchdog_pids[$_idx]}" 2>/dev/null
      fi
    done
    [ "$_wd_alive" -eq 0 ] && break
    sleep 0.1
    _wd_polls=$((_wd_polls + 1))
  done

  if [ "$exit_code" -eq 0 ] && [ -z "${TEST_PARALLEL_KEEP_LOGS:-}" ]; then
    rm -rf "$tmp_dir"
  else
    echo "test_parallel: preserving $tmp_dir (exit_code=$exit_code, TEST_PARALLEL_KEEP_LOGS=${TEST_PARALLEL_KEEP_LOGS:-unset})" >&2
  fi
}

tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/letflow_test_parallel.XXXXXX")
_tp_main_pid=${BASHPID:-$$}   # ISS-1080: plain variable, deliberately NOT exported
# T-2652: declared BEFORE the trap below, so the trap's own reference to them is
# never an unbound-variable lookup under `set -u` (the same reason ISS-1080 moved
# the trap's own pid capture here).
create_deadline_pid=""
declare -A file_watchdog_pids=()
# T-2692: the per-partition OUTPUT-silence watchdogs (Step 2). Declared here,
# next to the file watchdogs, so the EXIT trap below can reap them on every
# exit path (a watchdog that outlives the script would keep the CI job's
# stdout pipe open).
declare -A output_watchdog_pids=()
trap cleanup_tmp_dir EXIT
echo "test_parallel: partition logs in $tmp_dir"

# T-2652: the marker directory the suites publish their currently running test
# file into. Exported so the partitions' ExUnit run installs the marker
# formatter (test/support/file_timeout_marker.ex); the per-file watchdog below
# reads the marker to decide WHICH file stalled.
marker_dir="$tmp_dir/markers"
mkdir -p "$marker_dir"
export TEST_PARALLEL_FILE_MARKER_DIR="$marker_dir"

# T-2652: per-test-file stall limit (seconds). 0 disables it.
file_timeout_s="${TEST_PARALLEL_FILE_TIMEOUT_S:-120}"
if ! printf '%s' "$file_timeout_s" | grep -Eq '^[0-9]+$'; then
  echo "test_parallel: ERROR TEST_PARALLEL_FILE_TIMEOUT_S='$file_timeout_s' is not a non-negative integer" >&2
  exit 1
fi

# T-2652: bound on the create+migrate phase (Step 1.7). 0 disables it.
create_timeout_s="${TEST_PARALLEL_CREATE_TIMEOUT_S:-300}"
if ! printf '%s' "$create_timeout_s" | grep -Eq '^[0-9]+$'; then
  echo "test_parallel: ERROR TEST_PARALLEL_CREATE_TIMEOUT_S='$create_timeout_s' is not a non-negative integer" >&2
  exit 1
fi

# T-2692: per-partition OUTPUT-silence limit (seconds). 0 disables it.
# The header explains the signal (the partition log's byte count) and why a
# line count would be wrong (ExUnit writes dots without newlines).
output_timeout_s="${TEST_PARALLEL_OUTPUT_TIMEOUT_S:-480}"
if ! printf '%s' "$output_timeout_s" | grep -Eq '^[0-9]+$'; then
  echo "test_parallel: ERROR TEST_PARALLEL_OUTPUT_TIMEOUT_S='$output_timeout_s' is not a non-negative integer" >&2
  exit 1
fi

max_concurrent_creates="${TEST_PARALLEL_MAX_CONCURRENT_CREATES:-4}"
if ! printf '%s' "$max_concurrent_creates" | grep -Eq '^[1-9][0-9]*$'; then
  echo "test_parallel: ERROR TEST_PARALLEL_MAX_CONCURRENT_CREATES='$max_concurrent_creates' is not a positive integer" >&2
  exit 1
fi

echo "test_parallel: seeding+migrating $N partition databases (capped at $max_concurrent_creates concurrent)"

declare -A create_pid_to_partition
in_flight=0

# T-2652: the bound on the create+migrate phase.
#
# The bound has to be armed BEFORE the launch loop below, not after it: the
# loop's admission step waits for a running create job whenever the number of
# in-flight jobs has reached the create cap (`in_flight >=
# max_concurrent_creates` -> reap_one_create). With more partitions than the
# cap -- the CI default is 4 partitions against a cap of 4, so any N > cap
# reaches this branch -- the loop blocks INSIDE the launch, before the last
# partition's database is even created, and a bound installed after the loop
# could therefore never fire in exactly the case it exists for.
#
# The sentinel is a plain background job that writes a flag file once the
# bound is reached. `wait -n` inside reap_one_create returns as soon as ANY
# background job finishes, so the sentinel's exit is what interrupts the
# blocking wait; the flag file is what both wait paths test, and the sentinel
# writes it BEFORE it exits, so it is visible to the main shell the moment
# `wait -n` returns.
create_deadline_flag="$tmp_dir/create-deadline.exceeded"
create_start_epoch=$(date +%s)
create_sentinel_rearms=0

# 0 when the create+migrate phase is over its bound.
create_deadline_reached() {
  [ "$create_timeout_s" -gt 0 ] || return 1
  [ -f "$create_deadline_flag" ] && return 0
  [ $(( $(date +%s) - create_start_epoch )) -gt "$create_timeout_s" ] && return 0
  return 1
}

# Starts the deadline sentinel. Re-armable: a sentinel that dies before the
# bound is reached (it must not, but a signal could do it) is replaced, so the
# phase always keeps its bound.
start_create_deadline_sentinel() {
  create_deadline_pid=""
  [ "$create_timeout_s" -gt 0 ] || return 0
  (
    _term=
    trap '_term=1' TERM
    while [ -z "$_term" ]; do
      sleep 1
      [ -n "$_term" ] && break
      if [ $(( $(date +%s) - create_start_epoch )) -gt "$create_timeout_s" ]; then
        : > "$create_deadline_flag"
        break
      fi
    done
  ) &
  create_deadline_pid=$!
}

# The create+migrate phase is over its bound: say so, kill the in-flight
# create jobs (so the shard leaves no half-created partition database behind)
# and end the run. Called from the main shell only, so `exit` ends the script.
create_deadline_fail() {
  echo "test_parallel: ERROR the create+migrate phase exceeded TEST_PARALLEL_CREATE_TIMEOUT_S=${create_timeout_s}s -- killing the in-flight partition database job(s)" >&2
  for _p in "${!create_pid_to_partition[@]}"; do
    _part="${create_pid_to_partition[$_p]}"
    echo "test_parallel: ---- last 20 lines of create-$_part.log ----" >&2
    tail -n 20 "$tmp_dir/create-$_part.log" 2>/dev/null >&2
    echo "test_parallel: ---- end create-$_part.log ----" >&2
    kill -TERM -- "-$_p" 2>/dev/null
  done
  # A create job that ignores TERM must not keep the shard hanging: escalate
  # to KILL on its process group after a short grace, the same shape as the
  # partition watchdog's TERM-then-KILL escalation.
  sleep 2
  for _p in "${!create_pid_to_partition[@]}"; do
    kill -KILL -- "-$_p" 2>/dev/null
  done
  exit 1
}

# ISS-1080 (RC-C): reaps exactly ONE finished create/migrate job (both wait
# sites below call this, so there is a single copy of the logic). On CI
# (shard 1/3, loadavg 11) `wait -n -p finished_pid` returned without setting
# the variable and the `set -u` lookup aborted the whole run
# ("finished_pid: unbound variable") before any partition launched. `wait -n -p`
# also UNSETS the variable on a failed wait, hence the `:-` expansions. When the
# variable is empty after the wait, do NOT wait again (a repeated wait -n on
# bash < 5.1 prints its usage at 20 Hz): poll the tracked pids instead and take
# the exit status from `wait <pid>` on the first one that is gone (bash keeps
# the status of an already-collected job and returns it again). A pid reported
# by wait -n that is not one of ours is ignored without touching in_flight.
# A failed create/migrate is reported and ends the run (exit 1) exactly as before.
#
# T-2652: BOTH wait paths are bounded by the create+migrate deadline. The
# blocking `wait -n` is interrupted by the deadline sentinel (the only
# background job in this phase that is not a create job), and the polling
# fallback tests the same flag -- so the phase cannot hang past its bound
# even when the wait happens inside the launch loop's admission step, where
# more partitions than the create cap keep the loop waiting for a create job
# before the last partition is ever launched.
reap_one_create() {
  local finished_pid="" finished_exit finished_partition p _polls
  while :; do
    finished_pid=""
    wait -n -p finished_pid
    finished_exit=$?
    if [ -n "${finished_pid:-}" ]; then
      if [ -n "${create_pid_to_partition[$finished_pid]:-}" ]; then
        break
      fi
      # A job that is not one of ours finished. The only such job in this
      # phase is the deadline sentinel: the phase is over its bound.
      if create_deadline_reached; then
        create_deadline_fail
      fi
      # The sentinel exited without the bound being reached (it must not
      # happen): re-arm it, so the phase keeps its bound.
      if [ "$finished_pid" = "${create_deadline_pid:-}" ] && [ "$create_sentinel_rearms" -lt 5 ]; then
        create_sentinel_rearms=$((create_sentinel_rearms + 1))
        start_create_deadline_sentinel
      fi
      continue
    fi
    # `wait -n -p` reported no pid: poll the tracked pids instead. The
    # deadline flag is tested in the same loop, so this path is bounded too.
    _polls=0
    while :; do
      if [ -f "$create_deadline_flag" ]; then
        create_deadline_fail
      fi
      # The sentinel writes the flag, but re-check the clock once a second as
      # well, so a sentinel that died before the bound still ends the phase
      # instead of blocking it.
      _polls=$((_polls + 1))
      if [ $((_polls % 20)) -eq 0 ] && create_deadline_reached; then
        create_deadline_fail
      fi
      for p in "${!create_pid_to_partition[@]}"; do
        if ! kill -0 "$p" 2>/dev/null; then
          wait "$p"
          finished_exit=$?
          finished_pid=$p
          break 2
        fi
      done
      sleep 0.05
    done
    break
  done

  finished_partition="${create_pid_to_partition[$finished_pid]}"
  unset 'create_pid_to_partition[$finished_pid]'
  in_flight=$((in_flight - 1))
  if [ "$finished_exit" -ne 0 ]; then
    echo "test_parallel: ERROR partition $finished_partition ecto.create/ecto.migrate failed with exit $finished_exit -- no partition launched (see $tmp_dir/create-$finished_partition.log)" >&2
    echo "test_parallel: ---- create-$finished_partition.log content (ISS-0779: printed inline since this dir is not a CI artifact) ----" >&2
    cat "$tmp_dir/create-$finished_partition.log" >&2
    echo "test_parallel: ---- end create-$finished_partition.log ----" >&2
    exit 1
  fi
}

# The bound must be armed BEFORE the launch loop: the loop's admission step
# can block in reap_one_create (see the comment above).
start_create_deadline_sentinel

i="$FIRST"
while [ "$i" -le "$LAST" ]; do
  if [ "$in_flight" -ge "$max_concurrent_creates" ]; then
    reap_one_create
  fi

  # The phase is over its bound: do not start one more create job (the bound
  # has to end the phase, not be papered over by a fresh job).
  if create_deadline_reached; then
    create_deadline_fail
  fi

  (
    MIX_ENV=test MIX_TEST_PARTITION="$i" MIX_BUILD_PATH="_build/test-partition-$i" mix ecto.create --quiet &&
      MIX_ENV=test MIX_TEST_PARTITION="$i" MIX_BUILD_PATH="_build/test-partition-$i" mix ecto.migrate --quiet
  ) > "$tmp_dir/create-$i.log" 2>&1 &
  create_pid_to_partition[$!]=$i
  in_flight=$((in_flight + 1))

  i=$((i + 1))
done

# Drain remaining in-flight create/migrate jobs.
while [ "$in_flight" -gt 0 ]; do
  reap_one_create
done

if [ -n "${create_deadline_pid:-}" ]; then
  kill -- "-${create_deadline_pid}" 2>/dev/null
  kill "${create_deadline_pid}" 2>/dev/null
  wait "${create_deadline_pid}" 2>/dev/null
  create_deadline_pid=""
fi

echo "test_parallel: all $N partition databases created+migrated"

# --- Step 1.8: capped-concurrency template-build admission control (ISS-0917) -
#
# See lib/letflow/design/iss0917-test-parallel-template-contention.md §1.3.
# Root cause: Step 2 below used to launch all N partitions' `mix test`
# processes with no stagger at all, and each one's test_helper.exs
# immediately calls ensure_template!/0 -- which, on this partition's first
# run, does a full CREATE SCHEMA + 53-migration replay pinned to ONE
# checked-out connection for the whole build. At N partitions simultaneously,
# that is N full migration replays hitting Postgres at the same instant -- a
# real CPU/IO/lock-manager contention burst, not a connection-count overflow
# (Step 1.5's clamp already prevents that part). Under that load, a
# straggler partition's pinned connection can exceed Repo.checkout/2's
# default 15000ms client-side timeout and abort before ever producing a
# Result: line. Same idiom as Step 1.7's ecto.create/ecto.migrate burst fix
# (ISS-0698), one phase later: cap how many partitions are simultaneously
# INSIDE their own template build, without serializing the whole suite --
# every partition still gets launched by the end of this step, just not all
# at once.
#
# tenant_template.ex's own advisory lock (build_template!/0 -> ensure_template!/0)
# is unchanged and unaffected by this -- it serializes callers WITHIN one
# partition database, which is a different (already-solved) problem; this
# step serializes ACROSS partitions, at the launch level, before any of
# them ever calls that lock.
template_ready_dir="$tmp_dir/template-ready"
mkdir -p "$template_ready_dir"
export TEST_PARALLEL_TEMPLATE_READY_DIR="$template_ready_dir"

# OQ-1 (design doc §7): default re-measured against this host's own N=nproc
# full-suite run (not assumed from ISS-0698's reused value without
# verification) -- see docs/issues/ISS-0917.yaml's resolution notes / this
# change's own PR description for the measurement this default is based on.
max_concurrent_template_builds="${TEST_PARALLEL_MAX_CONCURRENT_TEMPLATE_BUILDS:-4}"
if ! printf '%s' "$max_concurrent_template_builds" | grep -Eq '^[1-9][0-9]*$'; then
  echo "test_parallel: ERROR TEST_PARALLEL_MAX_CONCURRENT_TEMPLATE_BUILDS='$max_concurrent_template_builds' is not a positive integer" >&2
  exit 1
fi

echo "test_parallel: template-build admission control capped at $max_concurrent_template_builds concurrent (ready dir: $template_ready_dir)"

# partition index -> pid, tracked ONLY while that partition's own template
# build is in flight (its ready-file has not yet appeared). Populated by
# Step 2's launch loop below.
declare -A building_partition_pid
in_flight_builders=0

# Polls the ready-dir/PID-liveness once. Decrements in_flight_builders for
# every newly-seen ready-file. If a tracked partition's OWN process has
# exited without ever producing a ready-file (design §1.3 mechanism 5 --
# e.g. it crashed during its own build, or Step 3.2's own per-partition
# watchdog killed it for running past TEST_PARALLEL_PARTITION_TIMEOUT_S),
# that is an immediate, loud, script-level failure -- admission control
# must not hang forever waiting for a ready-file that will never arrive.
poll_template_ready_dir() {
  local progressed=0
  local idx pid
  for idx in "${!building_partition_pid[@]}"; do
    pid="${building_partition_pid[$idx]}"
    # ISS-1080 (RC-B): sample liveness FIRST, test the ready-file SECOND. The old
    # order (ready-file, then kill -0) could observe "no ready-file yet", get
    # preempted while the partition wrote it AND exited, then see a dead pid and
    # report a crash. A process that is dead at sample time wrote its ready-file
    # earlier, so this order cannot miss it; a ready+dead partition is ready.
    local alive=1
    kill -0 "$pid" 2>/dev/null || alive=0
    if [ -e "$template_ready_dir/partition-$idx.ready" ]; then
      unset 'building_partition_pid[$idx]'
      in_flight_builders=$((in_flight_builders - 1))
      progressed=1
    elif [ "$alive" -eq 0 ]; then
      echo "test_parallel: ERROR partition $idx's process exited during its own template build, before producing a ready-file ($template_ready_dir/partition-$idx.ready) -- no further partitions admitted (see $tmp_dir/partition-$idx.log)" >&2
      exit 1
    fi
  done
  if [ "$progressed" -eq 0 ]; then
    sleep 0.2
  fi
}

# Blocks (via the bounded ready-file/PID-liveness poll above -- never an
# unbounded spin, since a genuinely-stuck partition is itself bounded by its
# own wall-clock deadline, §3.2) until fewer than the cap are mid-build.
wait_for_build_admission_slot() {
  while [ "$in_flight_builders" -ge "$max_concurrent_template_builds" ]; do
    poll_template_ready_dir
  done
}

# --- Step 2: launch N background partitions -------------------------------

# ISS-0217: a single tag shared by every partition THIS invocation launches, so
# config/test.exs can fold it into each partition's application_name and
# TenantSchemaReaper's ISS-0110 liveness guard can recognise these N partitions
# as expected siblings of each other rather than as N separate external
# invocations (which made the guard defer every sweep unconditionally under any
# N>1 run -- see docs/issues/ISS-0217.yaml). $$ is this script's own shell PID:
# unique per test_parallel.sh invocation, no external dependency, and every
# partition process it forks below inherits it as an exported env var.
export TEST_PARALLEL_GROUP="tp$$"
echo "test_parallel: TEST_PARALLEL_GROUP=$TEST_PARALLEL_GROUP (shared by all $N partitions)"

declare -a pids
declare -a exits
declare -a properties
declare -a tests_count
declare -a failures
# ISS-0917 §3.2: partition index -> watchdog-process pid (the background
# sleep-then-maybe-kill job Step 2 launches alongside each partition).
declare -A watchdog_pids

# ISS-0917 §3.2 / OQ-3: per-partition wall-clock deadline. Must be generous
# enough to never false-positive on a genuinely slow-but-healthy partition.
# Measured directly (not guessed): a full, clean run on this host (8-core,
# TEST_PARALLEL_N=8, the full 5079-test suite) completed end to end in
# ~495s wall-clock, and a TEST_PARALLEL_N=6 run in ~520s -- i.e. every real
# partition finishes in well under 10 minutes here. 1800s (30 minutes) is
# set as the default: a >3x margin over this host's own slowest observed
# partition, generous enough to absorb a materially slower/busier CI host
# without false-positiving, while still bounding a genuinely-stuck
# partition to well under an hour rather than hanging indefinitely.
partition_timeout_s="${TEST_PARALLEL_PARTITION_TIMEOUT_S:-1800}"
if ! printf '%s' "$partition_timeout_s" | grep -Eq '^[1-9][0-9]*$'; then
  echo "test_parallel: ERROR TEST_PARALLEL_PARTITION_TIMEOUT_S='$partition_timeout_s' is not a positive integer" >&2
  exit 1
fi
# Grace window between TERM and KILL, both for the per-partition watchdog
# below and for the EXIT trap's own sweep (cleanup_tmp_dir, Step 1.7 area).
partition_kill_grace_s="${TEST_PARALLEL_PARTITION_KILL_GRACE_S:-10}"

# ISS-0287 §4.3: opt-in pg_stat_activity connection-count sampler, gated
# behind TEST_PARALLEL_SAMPLE_CONNECTIONS=1 (default unset/off -- adds zero
# cost to an ordinary run). Diagnostic-only, not a fix: while partitions run
# (this step and Step 3), polls pg_stat_activity every 1s and appends a
# timestamped count to $tmp_dir/connection_samples.log, to measure whether
# real concurrent connection count ever exceeds the formula's modeled worst
# case -- see lib/letflow/design/iss0287-pool-headroom-n-scaling.md §4.3.
# Each poll is a short-lived `psql` connection (opened, queried, closed),
# NOT a connection this script's own TEST_POOL_SIZE arithmetic budgets for
# -- noted, not silently assumed harmless, per the design's own OQ-4: this
# adds a small, transient, one-connection-at-a-time load of its own,
# informally covered by TEST_CONNECTION_HEADROOM's existing ad-hoc-tooling
# margin, same as a human's own interactive psql session would be.
_test_parallel_sampler_pid=""
if [ -n "${TEST_PARALLEL_SAMPLE_CONNECTIONS:-}" ]; then
  if ! command -v psql >/dev/null 2>&1; then
    echo "test_parallel: WARN TEST_PARALLEL_SAMPLE_CONNECTIONS set but psql not found -- sampler not started" >&2
  else
    _test_parallel_sampler_log="$tmp_dir/connection_samples.log"
    echo "test_parallel: connection sampler enabled -- logging to $_test_parallel_sampler_log every 1s"
    (
      while true; do
        _sample_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
        _sample_count=$(PGPASSWORD="$_test_parallel_db_password" psql -h "$_test_parallel_db_host" -p "$_test_parallel_db_port" -U "$_test_parallel_db_user" -d postgres -tAc "SELECT count(*) FROM pg_stat_activity WHERE application_name LIKE 'letflow_mixtest_%';" 2>/dev/null | tr -d '[:space:]')
        echo "$_sample_ts count=${_sample_count:-ERROR}" >> "$_test_parallel_sampler_log"
        sleep 1
      done
    ) &
    _test_parallel_sampler_pid=$!
  fi
fi

# Q-1037: TEST_PARALLEL_EXTRA_ARGS -> array (read -a does not glob-expand).
declare -a extra_args=()
read -r -a extra_args <<< "${TEST_PARALLEL_EXTRA_ARGS:-}"
declare -a part_start_epoch part_end_epoch
# T-4517: what a partition was ASKED to run, kept per partition, so that the
# retry of a partition this script's watchdog killed (Step 3.4) runs the SAME
# partition -- the same files, the same partition index -- and not something
# else. `partition_use_partitions` is 1 when the partition takes its files
# from Mix's own --partitions filter and 0 when it takes an explicit file list
# (the manifest / selective plan); `partition_file_lines` holds that explicit
# list, newline separated (a test path holds no newline).
declare -a partition_use_partitions partition_file_lines
phase_start_epoch=$(date +%s)

# T-1139: TEST_PARALLEL_SKIP_HEAVY=1 drops the heavy files (exam tests and :slow-tagged files,
# listed by scripts/ci_heavy_paths.sh files) from every partition's file list. CI sets it on a
# pull request or merge-queue run that touches nothing the heavy files depend on; the nightly
# run, push to main and workflow_dispatch leave it unset. Needs a manifest (explicit file lists).
heavy_skip_list=""
if [ "${TEST_PARALLEL_SKIP_HEAVY:-}" = "1" ] && [ -z "${plan_path:-}" ]; then
  if [ -z "$manifest_path" ]; then
    echo "test_parallel: ERROR TEST_PARALLEL_SKIP_HEAVY=1 needs TEST_PARALLEL_MANIFEST (explicit file lists)" >&2
    exit 2
  fi
  heavy_skip_list=$(bash scripts/ci_heavy_paths.sh files) || { echo "test_parallel: ERROR cannot list heavy files" >&2; exit 2; }
  echo "test_parallel: skipped by path: exam and :slow test files are not run in this run ($(printf '%s\n' "$heavy_skip_list" | grep -c .) files; run the nightly or workflow_dispatch full suite for them)"
fi

# Q-1037 / GH #2364: diagnostics printed ONLY on the watchdog-fired path,
# just before the TERM, so a timed-out job log says where each partition was.
# Best-effort throughout: every command is guarded and bounded, nothing here
# can change an exit code or block the TERM/KILL logic.
test_parallel_diag_t() {
  if command -v timeout >/dev/null 2>&1; then timeout 5 "$@"; else "$@"; fi
}

test_parallel_diag_run() {
  if command -v timeout >/dev/null 2>&1; then
    timeout 5 "$@" 2>&1 || true
  else
    "$@" 2>&1 || true
  fi
}

# RC-E (Q-1087 / GH #2448): emit one finished DIAG block ($1, a file) to stderr as
# ONE write, serialised by a bounded mkdir lock.
#
# Why: three partition watchdogs fire together and share one stderr pipe. A block
# streamed through `tail | cut | sed` is written by sed in 4096-byte stdio chunks at
# arbitrary (mid-line) offsets, so another watchdog's chunk landed inside it. The
# blocks are therefore assembled into a regular file first (the 4096-byte chunking
# is then harmless) and emitted here with a single `cat`.
#
# What is guaranteed (do not claim more): the PRIMARY guarantee is the mkdir lock: the
# `cat` runs inside it whenever the lock is acquired, so cooperating emitters (the
# partition and host blocks of one runner) are serialised. SECONDARY: the single
# write(2) of `cat` is contiguous on Linux pipe_write when the pipe has free space (a block is ~13 KB, above PIPE_BUF=4096,
# so POSIX gives no atomicity guarantee for it). That secondary property is NOT verified
# on the Windows git-bash host. A regular-file stderr is safe: the inherited open file
# description serialises each write(2). Never replace the cat by printf of a variable:
# bash printf goes through stdio and splits a > 4 KB string into several writes
# (measured mid-line cuts).
#
# KNOWN RESIDUAL (not guaranteed by this helper):
#  - a watchdog killed while it holds the lock (between mkdir and rmdir) leaves a stale
#    lock; later emits then wait the full bound and then write unlocked;
#  - a reader stalled for more than the bound (~3 s) makes waiters give up and write
#    unlocked, so blocks can interleave again (accepted: the bound keeps the TERM path alive);
#  - a `cat` blocked on a stalled reader holds the lock with no timeout, which can delay
#    the TERM that follows while the reader is stalled;
#  - the lock lives under $tmp_dir, so a nested runner sharing the same stderr is not
#    serialised with this one;
#  - a WARNING/job-control line landing at a page boundary on a full pipe.
#
# Bounded, never waiting forever: 30 tries x 0.1 s (an iteration count, not wall clock:
# about 3 s of sleeping plus fork time, ~5 s on a loaded git-bash). A stale lock costs
# that full bound on EVERY emit, so one watchdog can spend up to ~6 s (partition block +
# host block) before its TERM. After the bound the block is emitted anyway (still one
# write). Every variable is initialised (the script runs under `set -u` inside a `( )`
# watchdog whose death would mean no TERM). No new TEST_* knob. Always 0.
test_parallel_diag_emit() {
  local blockfile="${1:-}" got=0 n=0
  while [ "$n" -lt 30 ]; do
    if mkdir "$tmp_dir/diag-emit.lock" 2>/dev/null; then
      got=1
      break
    fi
    n=$((n + 1))
    sleep 0.1
  done
  cat -- "$blockfile" >&2 || true
  if [ "$got" -eq 1 ]; then
    rmdir -- "$tmp_dir/diag-emit.lock" 2>/dev/null
  fi
  rm -f -- "$blockfile"
  return 0
}

test_parallel_watchdog_diag() {
  local idx="$1" log="$tmp_dir/partition-$1.log" pfx k now start blk
  pfx="test_parallel: DIAG partition $idx: "
  blk="$tmp_dir/diag-block-$idx.txt"
  {
    echo "${pfx}last 40 lines of $log:"
    tail -n 40 "$log" 2>/dev/null | cut -c1-300 | sed "s/^/${pfx}  /"
    k=$(test_parallel_diag_t grep -E '^[.F*]+$' "$log" 2>/dev/null | tr -d '\n' | wc -c | tr -d '[:space:]')
    echo "${pfx}approx tests finished: ${k:-0}"
    # T-2652: which file was running, and which tests had started in it (the
    # suite's own marker; see test/support/file_timeout_marker.ex). Without this
    # the reader of a hung shard sees only a wall of dots.
    if [ -f "$tmp_dir/markers/current-$idx.txt" ]; then
      echo "${pfx}running test file marker:"
      sed 's/^/'"${pfx}"'  /' "$tmp_dir/markers/current-$idx.txt" 2>/dev/null | cut -c1-300
    else
      echo "${pfx}running test file marker: none published"
    fi
    now=$(date +%s)
    start="${part_start_epoch[$idx]:-$now}"
    echo "${pfx}running for $((now - start))s of TEST_PARALLEL_PARTITION_TIMEOUT_S=${partition_timeout_s}s"
  } > "$blk" 2>/dev/null || true
  if [ -s "$blk" ]; then
    test_parallel_diag_emit "$blk"
  else
    rm -f -- "$blk"
    echo "${pfx}diagnostics unavailable: could not write $blk" >&2
  fi
  if mkdir "$tmp_dir/diag-host.lock" 2>/dev/null; then
    blk="$tmp_dir/diag-host-block.txt"
    {
      local h="test_parallel: DIAG host: "
      {
        test_parallel_diag_run uptime
        [ -r /proc/loadavg ] && test_parallel_diag_run cat /proc/loadavg
        command -v free >/dev/null 2>&1 && test_parallel_diag_run free -m
        test_parallel_diag_run df -h /tmp .
        if command -v ps >/dev/null 2>&1; then
          ( test_parallel_diag_t ps -eo pid,ppid,pcpu,pmem,etimes,comm --sort=-pcpu 2>/dev/null || test_parallel_diag_t ps 2>&1 ) | head -9
        fi
        command -v nproc >/dev/null 2>&1 && test_parallel_diag_run nproc
      } | cut -c1-300 | sed "s/^/${h}/"
    } > "$blk" 2>/dev/null || true
    if [ -s "$blk" ]; then
      test_parallel_diag_emit "$blk"
    else
      rm -f -- "$blk"
      echo "test_parallel: DIAG host: diagnostics unavailable: could not write $blk" >&2
    fi
  fi
  return 0
}

# T-2692: the ONE report a stalled partition produces, shared by the per-file
# watchdog and the per-partition output watchdog below, so that both name a
# hang the same way: WHICH test was running, WHICH ExUnit seed that run used,
# and HOW loaded the runner was when it stopped. A hang that shows its test
# instead of only costing a job timeout is the whole point of the bound.
#
# $1 partition index
# $2 reason, already worded (e.g. "no new output for 481s
#    (TEST_PARALLEL_OUTPUT_TIMEOUT_S=480s)")
# $3 the partition log the seed and the tail are read from
# $4 the marker file the kill is recorded in (T-4517: the retry of a killed
#    partition records its own kill in a file of its own, so that the first
#    attempt's reason stays the one the summary names).
test_parallel_stall_report() {
  local idx="$1" reason="$2" log="$3" kill_marker="${4:-$tmp_dir/killed-$idx.txt}"
  local pfx seed marker_file last_test load blk marker_body
  pfx="test_parallel: ERROR partition $idx: "
  blk="$tmp_dir/stall-block-$idx.txt"
  # T-3319: kept for the end-of-run summary, which is printed long after this
  # report and would otherwise only say "no Result: line".
  printf '%s\n' "$reason" > "$kill_marker" 2>/dev/null || true
  {
    echo "${pfx}${reason} -- killing the partition"
    # The ExUnit seed: "Running ExUnit with seed: 424242, max_cases: 8" on
    # this toolchain ("Randomized with seed 424242" on older ones) -- both
    # shapes are matched, so the report names the seed that reproduces the
    # very run that hung.
    seed=$(grep -oE 'seed:? [0-9]+' "$log" 2>/dev/null | head -n 1 | grep -oE '[0-9]+')
    echo "${pfx}ExUnit seed: ${seed:-unknown}"
    # The last test that started: the suite's own marker (see
    # test/support/file_timeout_marker.ex), which names the running file and
    # the tests that had started in it.
    if [ -f "$marker_dir/current-$idx.txt" ]; then
      # T-4501: ONE read of the marker, so that the file and the test it names
      # come from the SAME snapshot. The suite rewrites the marker on every
      # ExUnit event (write-then-rename, test/support/file_timeout_marker.ex),
      # and two reads can straddle that rewrite: the report then names the file
      # of one entry and the test of the next one, which is what run
      # 48992374096 (12 Dec 2026, shard 1/8) printed -- "running test file:
      # .../tenants_first_admin_reset_test.exs" next to "last test started:
      # ... Letflow.PlatformProcesses.Rehearsal3ScenarioProofTest.test R3 ...".
      marker_body=$(cat "$marker_dir/current-$idx.txt" 2>/dev/null)
      marker_file=$(printf '%s\n' "$marker_body" | sed -n 's/^file=//p' | head -n 1)
      last_test=$(printf '%s\n' "$marker_body" | sed -n 's/^tests=//p' | head -n 1)
    fi
    echo "${pfx}running test file: ${marker_file:-unknown}"
    echo "${pfx}last test started: ${last_test:-unknown}"
    # The runner's load at the moment of the kill: a hang under load and a
    # hang on an idle machine are different bugs, and the load is the first
    # thing a reader of a hung shard asks for.
    if [ -r /proc/loadavg ]; then
      load=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)
    else
      load=$(uptime 2>/dev/null | sed -e 's/.*load average[s]*: *//')
    fi
    echo "${pfx}runner load: ${load:-unknown}"
    echo "${pfx}last 40 lines of the partition log:"
    tail -n 40 "$log" 2>/dev/null | cut -c1-300 | sed "s/^/${pfx}  /"
  } > "$blk" 2>/dev/null || true
  if [ -s "$blk" ]; then
    test_parallel_diag_emit "$blk"
  else
    rm -f -- "$blk"
    echo "${pfx}stall report unavailable: could not write $blk" >&2
  fi
  return 0
}

# T-4517: the per-partition OUTPUT-silence watchdog, as a FUNCTION, for the
# same reason as the file-stall watchdog above: the retry of a killed partition
# is watched like the first run.
#
# $1 partition index, $2 the partition's pid, $3 the partition's log file,
# $4 the file the kill is recorded in (the summary reads it).
test_parallel_output_watchdog() {
  local _w_idx="$1" _w_pid="$2" _w_log="$3" _w_marker_file="${4:-$tmp_dir/killed-$1.txt}"
  (
    _part_pid="$_w_pid"
    _plog="$_w_log"
    _last_size=-1
    _last_change=$(date +%s)
    _term=
    trap '_term=1' TERM
    while [ -z "$_term" ]; do
      sleep 1
      [ -n "$_term" ] && break
      kill -0 "$_part_pid" 2>/dev/null || break
      _size=$(wc -c < "$_plog" 2>/dev/null | tr -d '[:space:]')
      [ -n "$_size" ] || _size=0
      if [ "$_size" != "$_last_size" ]; then
        # The partition said something: restart the silence clock.
        _last_size="$_size"
        _last_change=$(date +%s)
        continue
      fi
      _now=$(date +%s)
      _silent=$((_now - _last_change))
      if [ "$_silent" -gt "$output_timeout_s" ]; then
        # A partition that already reported is never killed (it may have
        # finished between this poll and the check).
        if grep -q '^Result: ' "$_plog" 2>/dev/null; then break; fi
        test_parallel_stall_report "$_w_idx" "no new output for ${_silent}s (TEST_PARALLEL_OUTPUT_TIMEOUT_S=${output_timeout_s}s)" "$_plog" "$_w_marker_file"
        kill -TERM -- "-$_part_pid" 2>/dev/null
        sleep "$partition_kill_grace_s"
        if kill -0 "$_part_pid" 2>/dev/null; then
          kill -KILL -- "-$_part_pid" 2>/dev/null
        fi
        break
      fi
    done
  ) &
  _watchdog_pid=$!
}

# T-4517: the per-test-file stall watchdog, as a FUNCTION, so that the retry of
# a partition this script killed (Step 3.4) is watched exactly like the first
# run: a file that stalls AGAIN kills the retry too, instead of the retry
# hanging on until the wall-clock bound (the extended run's bound is 3000 s --
# longer than the shard's own job budget).
#
# $1 partition index, $2 the partition's pid, $3 the partition's log file,
# $4 the file the kill is recorded in (the summary reads it).
# Prints nothing; the pid of the watchdog it started is left in $_watchdog_pid.
test_parallel_file_watchdog() {
  local _w_idx="$1" _w_pid="$2" _w_log="$3" _w_marker_file="${4:-$tmp_dir/killed-$1.txt}"
  local _w_marker="${5:-$marker_dir/current-$1.txt}"
  (
    _part_pid="$_w_pid"
    _marker="$_w_marker"
    _plog="$_w_log"
    _term=
    trap '_term=1' TERM
    while [ -z "$_term" ]; do
      sleep 1
      [ -n "$_term" ] && break
      kill -0 "$_part_pid" 2>/dev/null || break
      [ -f "$_marker" ] || continue
      # T-4501: ONE read of the marker, so that the three fields below come
      # from the SAME snapshot. The suite rewrites the marker on every
      # ExUnit event (write-then-rename, test/support/file_timeout_marker.ex),
      # and three separate reads can STRADDLE that rewrite: the `progress` of
      # a test that has just finished (the clock starts at the test's START)
      # together with the `limit` of the NEXT test, or of none.
      # The straddle kills a healthy partition. Measured in extended CI run
      # 48992374096 (12 Dec 2026 15:35 UTC, scheduled run of main), shard
      # 1/8, partition 1: the rehearsal file
      # test/letflow/platform_processes/rehearsal3_scenario_proof_test.exs
      # declares `file_stall_limit_s: 360` (T-3319) and its R3 test took
      # 153.3 s; the partition was killed at "154s" of stall by the 120 s
      # default, because the `limit=360` line was read a moment AFTER the
      # file's entry had been replaced (the kill's own report, read a
      # millisecond later, already named the NEXT file). Without the
      # straddle the stall was 154 s against the declared 360 s and the
      # partition was healthy.
      _marker_body=$(cat "$_marker" 2>/dev/null)
      _progress=$(printf '%s\n' "$_marker_body" | sed -n 's/^progress=//p' | head -n 1)
      _file=$(printf '%s\n' "$_marker_body" | sed -n 's/^file=//p' | head -n 1)
      [ -n "$_progress" ] || continue
      [ -n "$_file" ] || continue
      _now=$(date +%s)
      _stall=$((_now - _progress))
      # T-3319: the running test's own declared limit, only ever a LONGER one.
      _limit=$file_timeout_s
      _limit_name=TEST_PARALLEL_FILE_TIMEOUT_S
      _declared=$(printf '%s\n' "$_marker_body" | sed -n 's/^limit=\([0-9]\{1,6\}\)$/\1/p' | head -n 1)
      if [ -n "$_declared" ] && [ "$_declared" -gt "$_limit" ]; then
        _limit=$_declared
        _limit_name=file_stall_limit_s
      fi
      if [ "$_stall" -gt "$_limit" ]; then
        # The partition may have finished between the marker write and this
        # poll; a partition that already reported is never killed.
        if grep -q '^Result: ' "$_plog" 2>/dev/null; then break; fi
        # T-2692: the report is the shared one, so a stalled FILE and a
        # silent PARTITION are reported the same way -- with the seed and
        # the runner load next to the file's name.
        test_parallel_stall_report "$_w_idx" "test file $_file has not completed a test for ${_stall}s (${_limit_name}=${_limit}s)" "$_plog" "$_w_marker_file"
        kill -TERM -- "-$_part_pid" 2>/dev/null
        sleep "$partition_kill_grace_s"
        if kill -0 "$_part_pid" 2>/dev/null; then
          kill -KILL -- "-$_part_pid" 2>/dev/null
        fi
        break
      fi
    done
  ) &
  _watchdog_pid=$!
}

i="$FIRST"
while [ "$i" -le "$LAST" ]; do
  # ISS-0917 §1.3 step 3: admission control -- blocks here (bounded, never
  # forever, see wait_for_build_admission_slot/poll_template_ready_dir
  # above) until fewer than max_concurrent_template_builds partitions are
  # still mid-template-build, so at most that many partitions are ever
  # simultaneously inside ensure_template!/0's migration replay.
  wait_for_build_admission_slot

  # MIX_BUILD_PATH is set per-invocation (command-scoped), not exported
  # globally, because every partition must see a *different* value --
  # unlike TEST_PARALLEL_GROUP/TEST_POOL_SIZE above, which are deliberately
  # global-exported since every partition shares the same value there.
  #
  # ISS-0917 §3.2 step 1: launched under `set -m` (top of script), so this
  # job gets its own process group with pgid == its own pid -- what makes
  # the watchdog below (and the EXIT trap) able to signal the WHOLE tree
  # (mix + erl.exe/beam.smp), not just this immediate child.
  # GH #2380 step 2: with a manifest, the partition's files are passed explicitly and
  # `--partitions` is dropped. Mix applies its round-robin filter after explicit paths are added,
  # so `--partitions` with a file list would still run only a slice of that list.
  partition_args=(--partitions "$TOTAL")
  partition_files=()
  if [ -n "$manifest_path" ]; then
    partition_args=()
    mapfile -t partition_files < <(printf '%s\n' "$manifest_effective" | awk -v p="$i" '$1 == p && $3 != "stale" { print $2 }')
    if [ -n "$heavy_skip_list" ]; then
      mapfile -t partition_files < <(printf '%s\n' "${partition_files[@]}" | grep -vxFf <(printf '%s\n' "$heavy_skip_list") || true)
      if [ "${#partition_files[@]}" -eq 0 ] || [ -z "${partition_files[0]}" ]; then
        echo "test_parallel: ERROR partition $i has only heavy files and TEST_PARALLEL_SKIP_HEAVY=1 would leave it empty (mix test would then run everything)" >&2
        exit 2
      fi
    fi
  fi
  # T-4517: remember what this partition runs, for its retry (Step 3.4).
  # T-4518: the crash retry (Step 3.6) re-runs the same partition with the SAME
  # files, and reads them from THESE two arrays -- one copy of the fact, kept by
  # the step that landed first.
  if [ "${#partition_args[@]}" -gt 0 ]; then
    partition_use_partitions[$i]=1
    partition_file_lines[$i]=""
  else
    partition_use_partitions[$i]=0
    if [ "${#partition_files[@]}" -gt 0 ]; then
      partition_file_lines[$i]=$(printf '%s\n' "${partition_files[@]}")
    else
      partition_file_lines[$i]=""
    fi
  fi
  MIX_TEST_PARTITION="$i" MIX_BUILD_PATH="_build/test-partition-$i" LETFLOW_SKIP_ECTO_SETUP=1 \
    mix test ${partition_args[@]+"${partition_args[@]}"} --no-color $high_pool_demand_exclude "$@" ${extra_args[@]+"${extra_args[@]}"} ${partition_files[@]+"${partition_files[@]}"} \
    > "$tmp_dir/partition-$i.log" 2>&1 &
  pids[$i]=$!
  part_start_epoch[$i]=$(date +%s)
  building_partition_pid[$i]=$!
  in_flight_builders=$((in_flight_builders + 1))

  # ISS-0917 §3.2 step 2: per-partition wall-clock deadline, enforced by a
  # small background watchdog rather than an external `timeout` binary --
  # `timeout` only signals its own immediate child by default and would
  # miss the grandchild erl.exe the same way a bare background job does;
  # this watchdog signals the process GROUP instead (TERM, then KILL after
  # a grace window if TERM is ignored), same as the EXIT trap's own sweep.
  # Killed off in Step 3 as soon as its partition's own `wait` returns, so
  # it does not linger for the rest of partition_timeout_s once the
  # partition finishes normally.
  (
    _watchdog_pid=${pids[$i]}
    # GH #2457: the sleep gets /dev/null for stdin/stdout/stderr so that, if the group
    # kill ever misses it (seen as an orphan with PPID 1 on a git-bash host), it still
    # cannot hold this script's stdout pipe open for partition_timeout_s. Delivery of
    # the kill is then no longer what pipe release depends on. The WARNING echoes below
    # run in the subshell itself, which the kill does reach, and keep stderr.
    #
    # The sleep also runs as a tracked child: a TERM that reaches this subshell (group or
    # plain pid kill) kills the sleep by its own pid, so cleanup does not depend on the
    # group kill reaching the sleep, which a git-bash host was seen to miss.
    # Root cause of GH #2457 (orphaned sleep, PPID 1): the abort path signals the watchdog
    # within milliseconds of starting it, while the subshell may still be forking the sleep
    # (slow on git-bash/Cygwin, slower under load). A group signal sent then does not reach
    # the child that is not yet running, and the old subshell died with no trap, leaving the
    # sleep behind. The trap therefore only records the TERM (and kills the sleep if its pid
    # is already known); the code after `&` handles a TERM that landed during the fork, so
    # the pid is never read while still unassigned and `$!` (inherited from the parent
    # shell before the first async command) is never used.
    _term=
    _sleep_pid=
    trap '_term=1; [ -n "$_sleep_pid" ] && kill "$_sleep_pid" 2>/dev/null' TERM
    sleep "$partition_timeout_s" </dev/null >/dev/null 2>&1 &
    _sleep_pid=$!
    # Measured with --repeat-until-failure: the group TERM can also hit a subshell while it
    # is itself in a fork (the group kill reaches the forkee, and the parent then blocks in
    # fork() on git-bash), so the subshell lives on holding the pipe until a further TERM
    # arrives. The subshell therefore forks nothing after the sleep (`wait` is a builtin),
    # and cleanup_tmp_dir re-sends the plain TERM while it waits for the watchdogs.
    [ -z "$_term" ] && wait "$_sleep_pid" 2>/dev/null
    if [ -n "$_term" ]; then
      kill "$_sleep_pid" 2>/dev/null
      wait "$_sleep_pid" 2>/dev/null
      exit 0
    fi
    trap - TERM
    if kill -0 "$_watchdog_pid" 2>/dev/null; then
      echo "test_parallel: WARNING partition $i exceeded TEST_PARALLEL_PARTITION_TIMEOUT_S=${partition_timeout_s}s -- sending TERM to its process group" >&2
      # T-4501: the SAME marker the per-file and output-silence watchdogs write
      # (see test_parallel_stall_report/3), so the end-of-run summary names
      # THIS kill too. Without it the summary said only "no Result: line (compile/
      # config/crash abort)" and printed the BEAM's shutdown noise, in which the
      # `:ex_unit` application's ExUnit.Server ETS table is already gone: the
      # in-flight test's on_exit teardown then raises
      #   ** (ArgumentError) errors were found at the given arguments:
      #     * 1st argument: the table identifier does not refer to an existing ETS table
      #       (stdlib) :ets.take(ExUnit.Server, #PID<...>)
      # and the shard fails with a VM-level crash that reads like a product bug.
      # It is the kill, not the product: the partition was killed for the
      # wall-clock reason named here.
      printf '%s\n' "wall-clock bound reached: TEST_PARALLEL_PARTITION_TIMEOUT_S=${partition_timeout_s}s" > "$tmp_dir/killed-$i.txt" 2>/dev/null || true
      test_parallel_watchdog_diag "$i" || true
      kill -TERM -- "-$_watchdog_pid" 2>/dev/null
      sleep "$partition_kill_grace_s"
      if kill -0 "$_watchdog_pid" 2>/dev/null; then
        echo "test_parallel: WARNING partition $i still alive after TERM+grace -- escalating to KILL on its process group" >&2
        kill -KILL -- "-$_watchdog_pid" 2>/dev/null
      fi
    fi
  ) &
  watchdog_pids[$i]=$!

  # T-2652: per-test-file stall watchdog. The suite publishes its currently
  # running file into $marker_dir/current-<i>.txt (see
  # test/support/file_timeout_marker.ex); when that file has neither started nor
  # finished a test for TEST_PARALLEL_FILE_TIMEOUT_S seconds, the file is
  # STUCK (a hung test, a deadlock, a blocked DB call) and the partition is
  # killed with the file's name in the job log -- instead of the shard sitting
  # there until the CI job limit kills the whole run.
  #
  # The limit is a STALL limit (time since the file's last test start), not the
  # file's total duration: in the measured corpus the slowest FILE takes ~288 s
  # (nightly run 45000653967, shard 1/8) while the slowest single TEST takes
  # ~26 s, so a total-duration limit would kill healthy files and a stall limit
  # does not.
  if [ "$file_timeout_s" -gt 0 ]; then
    test_parallel_file_watchdog "$i" "${pids[$i]}" "$tmp_dir/partition-$i.log" "$tmp_dir/killed-$i.txt"
    file_watchdog_pids[$i]=$_watchdog_pid
  fi

  # T-2692: per-partition OUTPUT-silence watchdog. The per-file watchdog above
  # can only see a hang the suite's marker knows about: it needs a marker file
  # with a `progress=` clock, i.e. a test module that actually started. A
  # partition that hangs BEFORE any test starts (a boot-time deadlock, a
  # blocked DB call in test_helper.exs) or that hangs while the suite itself
  # is wedged publishes no progress at all -- and then the only signal left is
  # the partition's own silence, which is what this watchdog watches.
  #
  # The signal is the log's BYTE count, not its line count: ExUnit's CLI
  # formatter writes one "." per finished test and no newline, so a healthy
  # partition grows its log without ever adding a line (counting lines would
  # fire on every healthy partition). The bytes are flushed per write, so the
  # count is an honest "the suite is still saying something" signal.
  #
  # The kill is reported BY NAME through the shared report: the last test that
  # started, the ExUnit seed, and the runner's load.
  if [ "$output_timeout_s" -gt 0 ]; then
    test_parallel_output_watchdog "$i" "${pids[$i]}" "$tmp_dir/partition-$i.log" "$tmp_dir/killed-$i.txt"
    output_watchdog_pids[$i]=$_watchdog_pid
  fi

  i=$((i + 1))
done

# --- Step 3: wait for each partition individually --------------------------

i="$FIRST"
while [ "$i" -le "$LAST" ]; do
  wait "${pids[$i]}"
  exits[$i]=$?
  part_end_epoch[$i]=$(date +%s)
  # This partition is done (one way or another) -- its own watchdog is no
  # longer needed. Kill it now rather than letting it sleep uselessly for
  # the rest of partition_timeout_s (ISS-0917 §3.2).
  # Kill the watchdog's whole process group (pgid == pid under `set -m`),
  # not just its subshell: the subshell's `sleep` child would otherwise
  # outlive it, holding this script's stdout/stderr pipe open for the rest
  # of partition_timeout_s (a pipe reader sees no EOF until then -- an
  # ~8-minute stall of the CI gate after the partitions finish). The plain
  # pid kill is sent unconditionally after it (GH #2457): the group signal can miss.
  if [ -n "${watchdog_pids[$i]:-}" ]; then
    kill -- "-${watchdog_pids[$i]}" 2>/dev/null
    kill "${watchdog_pids[$i]}" 2>/dev/null
    wait "${watchdog_pids[$i]}" 2>/dev/null
  fi
  # T-2692: the same for this partition's file-stall and output-silence
  # watchdogs -- a watchdog that outlives its partition would keep polling a
  # finished log and could report a stall that never happened.
  if [ -n "${file_watchdog_pids[$i]:-}" ]; then
    kill -- "-${file_watchdog_pids[$i]}" 2>/dev/null
    kill "${file_watchdog_pids[$i]}" 2>/dev/null
    wait "${file_watchdog_pids[$i]}" 2>/dev/null
  fi
  if [ -n "${output_watchdog_pids[$i]:-}" ]; then
    kill -- "-${output_watchdog_pids[$i]}" 2>/dev/null
    kill "${output_watchdog_pids[$i]}" 2>/dev/null
    wait "${output_watchdog_pids[$i]}" 2>/dev/null
  fi
  i=$((i + 1))
done

phase_end_epoch=$(date +%s)
echo "test_parallel: phase elapsed=$((phase_end_epoch - phase_start_epoch))s"

# --- Step 3.4: T-4517 retry of a partition this script's watchdog killed -----
#
# A partition that one of this script's watchdogs killed (the wall-clock bound,
# the per-test-file stall limit, the output-silence limit) never reports a
# Result: line: the BEAM is TERMed mid-run and its ExUnit summary never
# reaches the log. The end-of-run summary used to report that shape as "no
# Result: line (compile/config/crash abort), exit=0" -- a diagnosis that is
# wrong (nothing crashed; the runner killed it), and a verdict that never
# mentions the one thing that could still be done: run the partition again.
#
# Extended CI run 49018001703 (12 Dec 2026, scheduled run of main), Backend
# shard 6/8: partitions 22 and 23 were killed by the per-test-file stall limit
# ("test file .../admission_runtime_config_test.exs has not completed a test
# for 121s (TEST_PARALLEL_FILE_TIMEOUT_S=120s)") and the shard went red with
# "only 2/4 partitions reported a Result: line -- missing partition(s): 22 23".
# Both files open with a setup_all that compiles the project under MIX_ENV=prod
# -- a cold compile on the runner's four cores, two of them at the same time --
# so no test of the file completed inside the stall limit. The kill was the
# runner's own bound, not a product failure.
#
# So a killed partition is retried ONCE here: the same partition (same index,
# same files, same build path), bounded by the same wall-clock bound. The
# retry is the point: what made the partition slow is usually a one-off (a
# cold build, a loaded runner), and the second attempt runs it to the end and
# reports a Result: line like any other partition.
#
# A real failure is NOT weakened by this:
#   * a partition that reports failures keeps them (the retry's log carries the
#     Failed: line, and the flake retry of Step 3.5 may look at it);
#   * a partition that is killed AGAIN, or whose rerun does not report, keeps
#     the run red -- the retry is one attempt, not a licence;
#   * a partition that died without a Result: line and WITHOUT a kill marker
#     (a real crash) is not retried at all: nothing here knows why it died.
#
# The retries run in PARALLEL with each other (one background job per killed
# partition, waited for below): the shard's wall clock is the sum of its
# partitions, and a serial retry of two killed partitions would add twice the
# shard's own duration to the job -- past the extended run's 60-minute job
# budget. The retry is bounded by `timeout` (the same bound the flake retry
# of Step 3.5 uses): a rerun that hangs is killed, and the partition stays red.
declare -a retry_pids retry_indices retry_exits
declare -a retried_partition retry_note
declare -a retry_file_watchdog_pids retry_output_watchdog_pids
retry_started=0
# T-4517: the rerun gets what is left of the partition's own time budget. The
# extended run's shard job has 60 minutes and its partition bound is 50: a
# rerun that starts when the bound is spent cannot finish inside the job
# either, and it would cost the run the very summary that names the kill. A
# partition in that case is NOT rerun -- the kill stays named and the run
# stays red.
retry_budget=$((partition_timeout_s - (phase_end_epoch - phase_start_epoch)))
i="$FIRST"
while [ "$i" -le "$LAST" ]; do
  if [ -f "$tmp_dir/killed-$i.txt" ]; then
    kill_reason=$(cat "$tmp_dir/killed-$i.txt" 2>/dev/null || true)
    kill_elapsed=$(( ${part_end_epoch[$i]:-0} - ${part_start_epoch[$i]:-0} ))
    if [ "$retry_budget" -le 0 ]; then
      echo "test_parallel: ERROR partition $i was killed by this script's watchdog after ${kill_elapsed}s (${kill_reason}) -- the partition's time budget (${partition_timeout_s}s) is spent, so it is not retried" >&2
      i=$((i + 1))
      continue
    fi
    echo "test_parallel: retry: partition $i was killed by this script's watchdog after ${kill_elapsed}s (${kill_reason}) -- re-running it once (${retry_budget}s of the ${partition_timeout_s}s budget are left)"
    if [ "${partition_use_partitions[$i]:-1}" = "1" ]; then
      retry_args=(--partitions "$TOTAL")
    else
      retry_args=()
    fi
    retry_files=()
    if [ -n "${partition_file_lines[$i]:-}" ]; then
      mapfile -t retry_files <<< "${partition_file_lines[$i]}"
    fi
    # T-4517: the rerun publishes its progress marker into a directory of its
    # OWN: the marker file carries the partition index, so the rerun would
    # otherwise find the FIRST attempt's marker (a clock from minutes ago) and
    # the file-stall watchdog would kill the rerun before it ran a test.
    retry_marker_dir="$marker_dir/retry-$i"
    mkdir -p "$retry_marker_dir" 2>/dev/null || true
    MIX_TEST_PARTITION="$i" MIX_BUILD_PATH="_build/test-partition-$i" LETFLOW_SKIP_ECTO_SETUP=1 \
      TEST_PARALLEL_FILE_MARKER_DIR="$retry_marker_dir" \
      timeout -k "$partition_kill_grace_s" "$retry_budget" \
      mix test ${retry_args[@]+"${retry_args[@]}"} --no-color $high_pool_demand_exclude "$@" ${extra_args[@]+"${extra_args[@]}"} ${retry_files[@]+"${retry_files[@]}"} \
      > "$tmp_dir/partition-$i.killretry.log" 2>&1 &
    retry_pids+=("$!")
    retry_indices+=("$i")
    retry_started=1
    # T-4517: the rerun is watched like the first run: a file that stalls
    # AGAIN kills the rerun too (the rerun's own kill is recorded in a file of
    # its own, so the first attempt's reason stays the one the summary names).
    if [ "$file_timeout_s" -gt 0 ]; then
      test_parallel_file_watchdog "$i" "${retry_pids[${#retry_pids[@]}-1]}" "$tmp_dir/partition-$i.killretry.log" "$tmp_dir/killed-retry-$i.txt" "$retry_marker_dir/current-$i.txt"
      retry_file_watchdog_pids[$i]=$_watchdog_pid
    fi
    if [ "$output_timeout_s" -gt 0 ]; then
      test_parallel_output_watchdog "$i" "${retry_pids[${#retry_pids[@]}-1]}" "$tmp_dir/partition-$i.killretry.log" "$tmp_dir/killed-retry-$i.txt"
      retry_output_watchdog_pids[$i]=$_watchdog_pid
    fi
  fi
  i=$((i + 1))
done

if [ "$retry_started" = "1" ]; then
  k=0
  while [ "$k" -lt "${#retry_pids[@]}" ]; do
    wait "${retry_pids[$k]}"
    retry_exits[$k]=$?
    # T-4517: the rerun's own watchdogs are done with it -- a watchdog that
    # outlived its partition would keep polling a finished log and could
    # report a stall that never happened.
    _ridx="${retry_indices[$k]}"
    if [ -n "${retry_file_watchdog_pids[$_ridx]:-}" ]; then
      kill -- "-${retry_file_watchdog_pids[$_ridx]}" 2>/dev/null
      kill "${retry_file_watchdog_pids[$_ridx]}" 2>/dev/null
      wait "${retry_file_watchdog_pids[$_ridx]}" 2>/dev/null
    fi
    if [ -n "${retry_output_watchdog_pids[$_ridx]:-}" ]; then
      kill -- "-${retry_output_watchdog_pids[$_ridx]}" 2>/dev/null
      kill "${retry_output_watchdog_pids[_ridx]}" 2>/dev/null
      wait "${retry_output_watchdog_pids[_ridx]}" 2>/dev/null
    fi
    k=$((k + 1))
  done

  k=0
  while [ "$k" -lt "${#retry_pids[@]}" ]; do
    i="${retry_indices[$k]}"
    retry_exit="${retry_exits[$k]}"
    retry_log="$tmp_dir/partition-$i.killretry.log"
    kill_reason=$(cat "$tmp_dir/killed-$i.txt" 2>/dev/null || true)
    kill_elapsed=$(( ${part_end_epoch[$i]:-0} - ${part_start_epoch[$i]:-0} ))
    if [ "$retry_exit" -eq 0 ] && grep -qE '^Result: ' "$retry_log" 2>/dev/null \
       && ! grep -qE '^Failed: ' "$retry_log" 2>/dev/null; then
      # The rerun reported and reported no failure: the partition's verdict is
      # the rerun's, and the kill marker goes away with the first run's log.
      # The first run's log (the evidence of the kill) is kept beside it.
      if [ -f "$tmp_dir/partition-$i.log" ]; then
        mv -f "$tmp_dir/partition-$i.log" "$tmp_dir/partition-$i.killed.log" 2>/dev/null || true
      fi
      cp "$retry_log" "$tmp_dir/partition-$i.log"
      exits[$i]=0
      rm -f "$tmp_dir/killed-$i.txt"
      retried_partition[$i]=1
      retry_note[$i]="$kill_reason"
      echo "test_parallel: retry: partition $i reported on the rerun ($(grep -E '^Result: ' "$retry_log" | tail -n 1)) -- the partition counts as passed"
    else
      # The rerun is the partition's verdict -- its failures must be counted,
      # not hidden behind a log that never reported. The first run's log (the
      # evidence of the kill) is kept beside it.
      if [ -f "$tmp_dir/partition-$i.log" ]; then
        mv -f "$tmp_dir/partition-$i.log" "$tmp_dir/partition-$i.killed.log" 2>/dev/null || true
      fi
      cp "$retry_log" "$tmp_dir/partition-$i.log" 2>/dev/null || true
      exits[$i]="$retry_exit"
      if grep -qE '^Failed: ' "$retry_log" 2>/dev/null; then
        why="the rerun reported failures"
      elif [ -f "$tmp_dir/killed-retry-$i.txt" ]; then
        why="the rerun was killed by this script's watchdog again ($(cat "$tmp_dir/killed-retry-$i.txt"))"
      elif [ "$retry_exit" -eq 124 ] || [ "$retry_exit" -eq 137 ]; then
        why="the rerun hit the wall-clock bound (exit $retry_exit)"
      elif [ "$retry_exit" -gt 128 ] 2>/dev/null; then
        why="the rerun was killed (exit $retry_exit)"
      else
        why="the rerun reported no Result: line (exit $retry_exit)"
      fi
      echo "test_parallel: ERROR partition $i was killed by this script's watchdog after ${kill_elapsed}s and $why -- the partition stays red" >&2
    fi
    k=$((k + 1))
  done
fi

# --- Step 3.5: T-4159 flake retry (EXTENDED run only, opt-in) ---------------
#
# TEST_PARALLEL_RETRY_FAILED=1 (set by ci.yml ONLY for schedule/workflow_dispatch runs;
# push CI, PR checks and the merge queue never set it, so a flake there still fails).
# A partition that ended with ExUnit failures (it printed Result: and Failed:) is re-run ONCE
# with `mix test --failed` (same partition build path, so ExUnit's failure manifest is the one
# it just wrote). Only if that rerun is clean (exit 0, at least as many tests passed as failed)
# is the partition treated as passed, and every test that failed first goes in the flake ledger
# TEST_PARALLEL_FLAKE_LEDGER (tab separated: utc time, shard, partition, test, first failure
# line). The rerun runs under `timeout` (partition bound). `mix test --failed` reads the partition's
# own failure manifest (<build_path>/lib/letflow/.mix/.mix_test_failures). A real failure fails twice: no ledger line, the partition stays red.
if [ "${TEST_PARALLEL_RETRY_FAILED:-0}" = "1" ]; then
  i="$FIRST"
  while [ "$i" -le "$LAST" ]; do
    log="$tmp_dir/partition-$i.log"
    if grep -qE '^Result: ' "$log" 2>/dev/null && grep -qE '^Failed: ' "$log" 2>/dev/null; then
      n_failed=$(grep -cE '^[[:space:]]+[0-9]+\) (test|property|doctest) ' "$log")
      echo "test_parallel: retry: partition $i had $n_failed failed test(s); re-running once with --failed"
      # Bounded like the first run: wall-clock limit with TERM, then KILL after the grace.
      # A killed rerun exits 124/137, so the partition stays red (else branch below).
      MIX_TEST_PARTITION="$i" MIX_BUILD_PATH="_build/test-partition-$i" LETFLOW_SKIP_ECTO_SETUP=1 \
        timeout -k "$partition_kill_grace_s" "$partition_timeout_s" \
        mix test --failed --no-color $high_pool_demand_exclude "$@" \
        > "$tmp_dir/partition-$i.retry.log" 2>&1
      retry_exit=$?
      retry_passed=$(grep -E '^Result: ' "$tmp_dir/partition-$i.retry.log" | tail -n 1 | grep -oE '^Result: [0-9]+' | grep -oE '[0-9]+')
      retry_passed=${retry_passed:-0}
      if [ "$retry_exit" -eq 0 ] && ! grep -qE '^Failed: ' "$tmp_dir/partition-$i.retry.log" \
         && [ "$retry_passed" -ge "$n_failed" ] && [ "$n_failed" -gt 0 ]; then
        now_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
        ledger_lines=$(awk -v now="$now_utc" -v shard="${TEST_PARALLEL_SHARD:-1/1}" -v part="$i" '
          /^[[:space:]]+[0-9]+\) (test|property|doctest) / { name=$0; sub(/^[[:space:]]+[0-9]+\) /, "", name); want=1; next }
          want && /^[[:space:]]*$/ { next }
          want && /^[[:space:]]+[^[:space:]]+:[0-9]+$/ { next }
          want { first=$0; sub(/^[[:space:]]+/, "", first); printf "%s\t%s\t%s\t%s\t%s\n", now, shard, part, name, first; want=0 }
        ' "$log")
        if [ -n "${TEST_PARALLEL_FLAKE_LEDGER:-}" ]; then
          printf '%s\n' "$ledger_lines" >> "$TEST_PARALLEL_FLAKE_LEDGER"
        fi
        printf '%s\n' "$ledger_lines" | while IFS= read -r l; do echo "test_parallel: FLAKE $l"; done
        # Treat the partition as passed: drop the first run's Failed: line, exit 0.
        grep -vE '^Failed: ' "$log" > "$log.clean" && mv "$log.clean" "$log"
        exits[$i]=0
      else
        echo "test_parallel: retry: partition $i not counted as green, no ledger line (rerun exit $retry_exit, passed $retry_passed, first-run failures identified $n_failed; exit 124/137 = rerun hit the time bound)"
      fi
    fi
    i=$((i + 1))
  done
fi

# --- Step 3.6: T-4518 crash-only retry (EXTENDED run only, opt-in) --------------
#
# TEST_PARALLEL_RETRY_CRASHED=1 (set by ci.yml ONLY for schedule/workflow_dispatch
# runs; push CI, PR checks and the merge queue never set it, so a crash there still
# fails the run as it does today).
#
# WHAT THIS STEP IS: the safety net for a shard that failed WITHOUT a test failing.
# A partition that ended with no "Result: " line at all, or with one but 0 REPORTED
# failures and an exit code that is neither 0 nor the "had ExUnit failures" code 2,
# was CRASHED (the BEAM died, or the runner killed it) -- no test in it failed.
# Extended run 49018001703 (13 Dec 2026, shard 6/8) printed "partitions 22 23
# have no Result: line, exit=0, only 2/4 partitions reported"; run 48992374096 (12
# Dec 15:35, shards 1/8 and 7/8) printed "partition exit code / parsed count mismatch
# (exit=1, failures=0)". Both reds had NO failing test.
#
# WHEN: only when EVERY partition of this shard reports 0 failures AND at least
# one of them is crash-shaped. "Reports a failure" is read from the "Failed: "
# line of the partition's log, in ANY shape ("Failed: 1 test", "Failed: 2
# properties", "Failed: 1 doctest"): the presence of that line is the signal,
# the count is every number on it (see partition_reported_failures/1 below). The
# crashed partitions are then re-run ONCE, with the same command, the same file
# list and the same build path as the first run. A partition whose retry prints a
# "Result: " line with 0 failures and exits 0 replaces the crashed run's log (the
# crashed log is kept as partition-<i>.crash.log, in the crash retry's own
# directory) and counts as green; a retry that crashes again leaves the shard
# red, exactly as the first crash did.
#
# WHAT THIS STEP IS NOT:
#   * a retry of a real test failure. A partition with failures (> 0) is NEVER
#     re-run here -- the shard fails as it does today. The T-4159 flake retry above
#     owns that class (it re-runs the failed TESTS of such a partition once); this
#     step covers the class that step cannot see: a partition that never reported
#     a failure at all.
#   * a retry of a partition this script's OWN watchdog killed (the wall-clock
#     bound, the per-file stall limit, the output-silence limit). That is
#     T-4517's class, and its Step 3.4 re-runs such a partition once; a partition
#     that still carries a kill marker (killed-<i>.txt) when this step runs is one
#     that retry already handled or deliberately skipped, and this step does NOT
#     run it a second time -- one retry per partition, no duplicated work in the
#     same job. T-4518 is the net UNDER T-4517, not a second copy of it.
#
# The retry runs inside the job's remaining budget: scripts/ci_job_deadline.py stops
# the whole shard command at CI_JOB_DEADLINE_S, so a retry that cannot finish would
# take the job down with it and leave the run without a verdict. The retry is
# therefore bounded by the partition bound AND by the time left in the job; the
# remaining time is RECOMPUTED BEFORE EVERY RETRY (the budget belongs to the
# whole shard, so the second retry of a two-crash shard must not start with the
# bound the first one spent). When there is not enough time left, THAT retry is
# not started, the shard stays red (honestly) and the summary names the
# partitions that were not retried.
#
# The retry never hides WHY a partition died: when the retry succeeds, the tail of
# the crashed log is printed before the crashed log is replaced by the green one --
# the aggregate reads the replaced log, so it would never print it for a retried
# partition. (A partition killed by this script's watchdog carries its reason in
# killed-<i>.txt; that class is T-4517's, and the aggregate names the reason for
# it there.)
#
# TEST_PARALLEL_CRASH_RETRY_LOG (optional path): the runner appends ONE line per
# retried shard there, naming the shard and the reason, so the CI job can put it in
# the run summary (a retry is visible, not hidden).

# The number of ExUnit failures a partition's log reports ("Failed: <n> tests" /
# "Failed: <n> properties"), parsed the way the aggregate in Step 4 parses it. 0 when
# the log carries no "Failed: " line at all (a partition that never got to report a
# failure). ONE definition, used by the classification below and by the aggregate, so
# the two can never disagree.
partition_failed_count() {
  local plog="$1" pfailed_line pcount
  pfailed_line=$(grep -E '^Failed: ' "$plog" 2>/dev/null | tail -n 1)
  if [ -z "$pfailed_line" ]; then
    echo 0
    return 0
  fi
  pcount=$(printf '%s' "$pfailed_line" | grep -oE '[0-9]+ (propert(y|ies)|tests?)' | grep -oE '^[0-9]+' | awk '{s+=$1} END{print s+0}' || true)
  echo "${pcount:-0}"
}

# The number of ExUnit failures a partition's log reports, counting EVERY shape of
# the "Failed: " line: "Failed: 1 test", "Failed: 2 properties", "Failed: 1
# doctest", "Failed: 1 test, 1 doctest".
#
# Why a SECOND parse, when partition_failed_count above already parses the same
# line: that one is the aggregate's parse and it only knows the "tests" and
# "properties" shapes (design section 2.2/OQ-5), so a DOCTEST failure parses as 0
# there. The crash retry must never read "no failure" out of a partition that DID
# report one, so it uses this parse: the PRESENCE of a "Failed: " line is the
# shape-agnostic signal -- the very signal the sibling flake retry uses in Step 3.5
# (`grep -qE '^Failed: '`) -- and the count is every number on that line.
#
# The two parses can only disagree in the SAFE direction: this one counts a
# superset of what the aggregate counts (every partition the aggregate calls
# failed, this one calls failed too, plus the shapes the aggregate misses). A
# shard this parse calls failure-free is therefore a shard the aggregate also
# calls failure-free.
partition_reported_failures() {
  local plog="$1" pfailed_line pcount
  pfailed_line=$(grep -E '^Failed: ' "$plog" 2>/dev/null | tail -n 1)
  if [ -z "$pfailed_line" ]; then
    echo 0
    return 0
  fi
  pcount=$(printf '%s' "$pfailed_line" | grep -oE '[0-9]+' | awk '{s+=$1} END{print s+0}' || true)
  echo "${pcount:-0}"
}

# The bound of the NEXT retry: the partition bound, capped by the time the job
# has left. Sets two globals:
#   retry_timeout_s   -- the bound (seconds) for the next retry
#   retry_budget_note -- the human-readable reason, when the bound was capped
#
# T-4518 rework: this is recomputed BEFORE EVERY RETRY, not once before the
# loop over the crashed partitions. The budget belongs to the WHOLE shard, so a
# cap computed once lets the SECOND retry of a two-crash shard start with a
# bound the first retry already spent; it then runs past CI_JOB_DEADLINE_S,
# scripts/ci_job_deadline.py kills the shard command, and the shard ends with
# NO verdict -- the exact outcome this step exists to prevent.
compute_retry_budget() {
  local _now_s _left_s
  retry_timeout_s="$partition_timeout_s"
  retry_budget_note=""
  if [ -n "${CI_JOB_DEADLINE_S:-}" ]; then
    _now_s=$(date +%s)
    _left_s=$((CI_JOB_DEADLINE_S - _now_s - 120))
    if [ "$_left_s" -lt "$retry_timeout_s" ]; then
      retry_timeout_s="$_left_s"
      retry_budget_note=" (capped by the job's remaining budget: ${_left_s}s left of CI_JOB_DEADLINE_S=${CI_JOB_DEADLINE_S})"
    fi
  fi
}

# The partitions this step re-ran (and that passed on the retry). The aggregate
# in Step 4 prints the marker next to the partition's counts, so a partition
# that ran TWICE does not read like one that ran once.
declare -a crash_retried_partition

if [ "${TEST_PARALLEL_RETRY_CRASHED:-0}" = "1" ]; then
  # Classify EVERY partition of this slice before the aggregate runs, so that the
  # retry can rewrite a crashed partition's log and exit code and the aggregate then
  # sees the retried run.
  crashed_partitions=()
  watchdog_killed_partitions=()
  watchdog_retried_partitions=()
  shard_reported_failures=0
  i="$FIRST"
  while [ "$i" -le "$LAST" ]; do
    clog="$tmp_dir/partition-$i.log"
    cex="${exits[$i]}"
    # T-4518 rework: the shape-agnostic signal (every number on the "Failed: "
    # line), NOT the aggregate's narrower parse -- a partition that reported a
    # failure of ANY shape (a doctest failure included) carries a REAL failure
    # and is never retried.
    cf=$(partition_reported_failures "$clog")
    shard_reported_failures=$((shard_reported_failures + cf))
    if [ "$cf" -eq 0 ]; then
      if [ -f "$tmp_dir/killed-$i.txt" ] || [ -f "$tmp_dir/killed-retry-$i.txt" ]; then
        # T-4517's class, not this step's: a partition this script's OWN watchdog
        # killed (the wall-clock bound, the per-file stall limit, the
        # output-silence limit). The T-4517 retry (Step 3.4) re-runs that
        # partition once and the marker file says WHY it died; a partition that
        # still carries a marker when this step runs is one that retry already
        # handled (or decided not to handle). This step does NOT re-run it: one
        # retry per partition, and no duplicated work in the same job.
        watchdog_killed_partitions+=("$i")
      elif [ "${retried_partition[$i]:-0}" = "1" ]; then
        # Killed by the watchdog and already recovered by the T-4517 retry: the
        # partition reported on its rerun, so there is nothing left to retry.
        watchdog_retried_partitions+=("$i")
      elif ! grep -qE '^Result: ' "$clog" 2>/dev/null; then
        # No summary at all: the leg died before it could report one.
        crashed_partitions+=("$i")
      elif [ "$cex" -ne 0 ] && [ "$cex" -ne 2 ]; then
        # A summary, but a nonzero exit that is not the "had failures" code 2:
        # the partition died after the summary was printed.
        crashed_partitions+=("$i")
      fi
    fi
    i=$((i + 1))
  done

  if [ "$shard_reported_failures" -gt 0 ]; then
    echo "test_parallel: crash retry: not applied -- this shard reports $shard_reported_failures test failure(s); a real failure is never retried"
  elif [ "${#crashed_partitions[@]}" -eq 0 ]; then
    if [ "${#watchdog_retried_partitions[@]}" -gt 0 ]; then
      echo "test_parallel: crash retry: not needed -- the crashed partition(s) ${watchdog_retried_partitions[*]} were killed by this script's watchdog and retried by the T-4517 retry (Step 3.4)"
    elif [ "${#watchdog_killed_partitions[@]}" -gt 0 ]; then
      echo "test_parallel: crash retry: not applied to the crashed partition(s) ${watchdog_killed_partitions[*]} -- they were killed by this script's watchdog, and the T-4517 retry (Step 3.4) owns that class (it re-ran them once already, or the budget was spent)"
    else
      echo "test_parallel: crash retry: not needed -- no partition of this shard crashed"
    fi
  else
    # The retry's own bound: the partition bound, capped by the job's remaining
    # time -- recomputed for EVERY retry (see compute_retry_budget above).
    crash_list=""
    crash_passed=0
    crash_crashed_again=0
    crash_hit_bound=0
    crash_not_retried=0
    crash_failed_on_retry=0

    # The crash retry's own logs live in a directory of their OWN: the
    # partition-log directory is scanned by mix letflow.check.test (it globs
    # "partition-*.log" and reports every file it finds as a partition log), so
    # a crashed or a retry log left THERE is read as a partition of index 0 --
    # the ISS-0699 substring check would scan it, and the failure report would
    # print it as a second crashed partition. A subdirectory is out of that
    # glob's reach (Path.wildcard does not descend into it).
    crash_retry_dir="$tmp_dir/crash-retry"
    mkdir -p "$crash_retry_dir"

    compute_retry_budget
    if [ "$retry_timeout_s" -lt 60 ]; then
      echo "test_parallel: crash retry: not started -- less than a minute of the job's budget is left (CI_JOB_DEADLINE_S=${CI_JOB_DEADLINE_S:-unset}); the shard stays red"
      crash_retry_line="crash retry: shard ${TEST_PARALLEL_SHARD:-1/1} re-ran NO partition (the job's budget was exhausted); partition(s) ${crashed_partitions[*]} not retried (no job budget left)"
      echo "test_parallel: $crash_retry_line"
      if [ -n "${TEST_PARALLEL_CRASH_RETRY_LOG:-}" ]; then
        printf '%s\n' "$crash_retry_line" >> "$TEST_PARALLEL_CRASH_RETRY_LOG"
      fi
    else
      for cidx in ${crashed_partitions[@]+"${crashed_partitions[@]}"}; do
        # The budget is recomputed for EVERY retry: the retry before it may
        # have spent it. When less than a minute is left, THIS partition is not
        # retried -- the shard stays red and the reason is named. (The next
        # crashed partition would have even less time left.)
        compute_retry_budget
        if [ "$retry_timeout_s" -lt 60 ]; then
          crash_not_retried=$((crash_not_retried + 1))
          echo "test_parallel: crash retry: not started for partition $cidx -- less than a minute of the job's budget is left (CI_JOB_DEADLINE_S=${CI_JOB_DEADLINE_S:-unset}); the shard stays red"
          continue
        fi
        clog="$tmp_dir/partition-$cidx.log"
        # The retry runs the SAME partition the first run ran: the same index,
        # the same build path, the same file list and the same --partitions
        # filter. The two arrays that carry that are T-4517's (the launch loop
        # overwrites its own file list on every iteration).
        retry_args=()
        if [ "${partition_use_partitions[$cidx]:-1}" = "1" ]; then
          retry_args=(--partitions "$TOTAL")
        fi
        retry_files=()
        if [ -n "${partition_file_lines[$cidx]:-}" ]; then
          mapfile -t retry_files <<< "${partition_file_lines[$cidx]}"
        fi
        echo "test_parallel: crash retry: partition $cidx crashed (exit ${exits[$cidx]}, no test failed); re-running it once$retry_budget_note"
        # T-4518 rework: the retry runs in the BACKGROUND, like the partitions
        # themselves: under `set -m` it gets its OWN process group, so the EXIT
        # trap's sweep can signal the whole tree (mix + the erl.exe/beam.smp
        # grandchild) -- the script's own header says a plain `timeout`
        # invocation cannot reach that grandchild. Its pid is registered, so a
        # script that dies while the retry runs leaves no orphaned BEAM behind
        # it, still running that partition's tests after the runner moved on.
        retry_log="$crash_retry_dir/partition-$cidx.log"
        MIX_TEST_PARTITION="$cidx" MIX_BUILD_PATH="_build/test-partition-$cidx" LETFLOW_SKIP_ECTO_SETUP=1 \
          timeout -k "$partition_kill_grace_s" "$retry_timeout_s" \
          mix test ${retry_args[@]+"${retry_args[@]}"} --no-color $high_pool_demand_exclude "$@" ${extra_args[@]+"${extra_args[@]}"} ${retry_files[@]+"${retry_files[@]}"} \
          > "$retry_log" 2>&1 &
        crash_retry_pid=$!
        crash_retry_pids=("$crash_retry_pid")
        wait "$crash_retry_pid"
        retry_exit=$?
        # The retry is done, so it leaves the EXIT trap's sweep list: a pid
        # that is no longer in use could be reused by another process before
        # the script exits, and the sweep must not signal that one.
        crash_retry_pids=()
        # The retry's own process group is swept here as well: the group
        # outlives its leader, so a BEAM that outlived the retry (the gap the
        # script's own header names: `timeout` alone signals only its
        # immediate child) is still reachable through it. A group with no
        # members left is a no-op.
        kill -- "-$crash_retry_pid" 2>/dev/null || true
        # The shape-agnostic count again: a retry that reported a failure of ANY
        # shape (a doctest failure included) is NOT a green retry.
        retry_failures=$(partition_reported_failures "$retry_log")
        retry_result=$(grep -E '^Result: ' "$retry_log" | tail -n 1)
        if [ "$retry_exit" -eq 0 ] && [ "$retry_failures" -eq 0 ] && [ -n "$retry_result" ]; then
          # The retry is clean: it becomes the partition's log and the partition is green.
          # The crashed log is kept beside the retry's, in the crash retry's own
          # directory (NOT in the partition-log directory the mix task scans).
          cp "$clog" "$crash_retry_dir/partition-$cidx.crash.log"
          crash_passed=$((crash_passed + 1))
          echo "test_parallel: crash retry: partition $cidx passed on the retry ($retry_result) -- it counts as green"
          # T-4518 rework: the crash's own diagnosis must not be swallowed by
          # the green retry. From here on the aggregate reads the REPLACED log,
          # so the tail of the log the partition died with -- the one thing that
          # says WHY it died -- would never be printed anywhere. Print it now,
          # from the crashed log, before it is replaced.
          echo "test_parallel: ---- last 25 lines of the crashed partition-$cidx.log ----" >&2
          tail -n 25 "$clog" >&2
          echo "test_parallel: ---- end partition-$cidx.log tail ----" >&2
          cp "$retry_log" "$clog"
          exits[$cidx]=0
          # The retry is VISIBLE where the counts are read: the aggregate's
          # per-partition line says this partition ran twice.
          crash_retried_partition[$cidx]=1
        else
          if [ "$retry_exit" -eq 124 ] || [ "$retry_exit" -eq 137 ]; then
            crash_hit_bound=$((crash_hit_bound + 1))
            echo "test_parallel: crash retry: partition $cidx hit the retry's time bound (exit $retry_exit; 124/137 = the retry hit the time bound, not a test failure) -- the shard stays red"
          elif [ "$retry_failures" -gt 0 ]; then
            # The retry found a REAL failure (of any shape): that is not a second
            # crash, it is a test failure -- and it is never retried.
            crash_failed_on_retry=$((crash_failed_on_retry + 1))
            echo "test_parallel: crash retry: partition $cidx reported $retry_failures failure(s) on the retry (exit $retry_exit) -- a real failure is never retried; the shard stays red"
          else
            crash_crashed_again=$((crash_crashed_again + 1))
            echo "test_parallel: crash retry: partition $cidx crashed again (exit $retry_exit, reported failures $retry_failures) -- the shard stays red"
          fi
          echo "test_parallel: ---- last 25 lines of the retried partition-$cidx.log ----" >&2
          tail -n 25 "$retry_log" >&2
          echo "test_parallel: ---- end partition-$cidx.log tail ----" >&2
        fi
        crash_list="$crash_list${crash_list:+,}$cidx"
      done
      crash_retry_line="crash retry: shard ${TEST_PARALLEL_SHARD:-1/1}"
      if [ -z "$crash_list" ]; then
        # The budget was gone before the FIRST retry could start (the job's
        # remaining time was already at the floor). Say that, not an empty list
        # of re-run partitions.
        crash_retry_line="$crash_retry_line re-ran NO partition (the job's budget was exhausted); ${crash_not_retried} not retried (no job budget left)"
      else
        crash_retry_line="$crash_retry_line re-ran partition(s) ${crash_list} (runner crash only: no test failed); ${crash_passed} passed on the retry, ${crash_crashed_again} crashed again"
        if [ "$crash_hit_bound" -gt 0 ]; then
          crash_retry_line="$crash_retry_line; ${crash_hit_bound} hit the retry's time bound"
        fi
        if [ "$crash_failed_on_retry" -gt 0 ]; then
          crash_retry_line="$crash_retry_line; ${crash_failed_on_retry} reported failures on the retry"
        fi
        if [ "$crash_not_retried" -gt 0 ]; then
          crash_retry_line="$crash_retry_line; ${crash_not_retried} not retried (no job budget left)"
        fi
      fi
      echo "test_parallel: $crash_retry_line"
      if [ -n "${TEST_PARALLEL_CRASH_RETRY_LOG:-}" ]; then
        printf '%s\n' "$crash_retry_line" >> "$TEST_PARALLEL_CRASH_RETRY_LOG"
      fi
    fi
  fi
fi

# ISS-0287 §4.3: stop the sampler (if started above) now that every
# partition has finished, so its log file reflects the run's full duration.
if [ -n "$_test_parallel_sampler_pid" ]; then
  kill "$_test_parallel_sampler_pid" 2>/dev/null
  wait "$_test_parallel_sampler_pid" 2>/dev/null
  echo "test_parallel: connection sampler stopped ($_test_parallel_sampler_log)"
fi

# --- Step 4: aggregate each partition's real reported counts (AC1, AC2) ---
#
# Real ExUnit summary shape on this toolchain (design doc section 4.5, not
# the "<N> tests, <M> failures" shape an earlier design iteration wrongly
# assumed):
#   Result: <passed> passed[/<total>][ (<type breakdown>)]
#   Failed: <n> <type>[, <n> <type>...]     (only present when >0 failures)

total_properties=0
total_tests=0
total_failures=0
any_failed=0
# ISS-0917 §2 -- explicit, structural "did everyone report" invariant,
# independent of (in addition to) the per-partition has_result/
# partition_failed anomaly checks below. reporting_count counts partitions
# whose log had a real Result: line; missing_partition_indices names every
# partition index that did NOT (see the hard check right after this loop).
reporting_count=0
declare -a missing_partition_indices=()

i="$FIRST"
while [ "$i" -le "$LAST" ]; do
  log="$tmp_dir/partition-$i.log"
  ex="${exits[$i]}"

  result_line=$(grep -E '^Result: ' "$log" | tail -n 1)

  has_result=1
  if [ -z "$result_line" ]; then
    has_result=0
    missing_partition_indices+=("$i")
  else
    reporting_count=$((reporting_count + 1))
  fi

  passed_i=0
  total_i=0
  if printf '%s' "$result_line" | grep -Eq '^Result: [0-9]+/[0-9]+ passed'; then
    nums=$(printf '%s' "$result_line" | grep -oE '^Result: [0-9]+/[0-9]+' | grep -oE '[0-9]+')
    passed_i=$(printf '%s\n' "$nums" | sed -n '1p')
    total_i=$(printf '%s\n' "$nums" | sed -n '2p')
  elif printf '%s' "$result_line" | grep -Eq '^Result: [0-9]+ passed'; then
    passed_i=$(printf '%s' "$result_line" | grep -oE '^Result: [0-9]+' | grep -oE '[0-9]+')
    total_i="$passed_i"
  fi

  # Parenthesized per-type breakdown, e.g. "(5 properties, 1269 tests)" or
  # "(2/5 properties, 115/117 tests)". Absent entirely when only one test
  # type ran in this partition.
  paren=$(printf '%s' "$result_line" | grep -oE '\([^)]*\)')

  p=0
  t=0
  if [ -n "$paren" ]; then
    prop_entry=$(printf '%s' "$paren" | grep -oE '[0-9]+(/[0-9]+)? propert(y|ies)')
    test_entry=$(printf '%s' "$paren" | grep -oE '[0-9]+(/[0-9]+)? tests?')
    if [ -n "$prop_entry" ]; then
      p=$(printf '%s' "$prop_entry" | grep -oE '[0-9]+' | tail -n 1)
    fi
    if [ -n "$test_entry" ]; then
      t=$(printf '%s' "$test_entry" | grep -oE '[0-9]+' | tail -n 1)
    fi
  else
    # No breakdown present -> exactly one type ran. Attributed to plain
    # tests per design doc section 4.5's documented assumption (OQ-2b).
    t="$total_i"
  fi

  # T-4518: the aggregate's parse (design section 2.2/OQ-5: the "tests" and
  # "properties" shapes of the "Failed: " line). The crash-retry step
  # (Step 3.6) reads the SHAPE-AGNOSTIC signal instead
  # (partition_reported_failures/1: every number on that line, a doctest
  # failure included), and the two can only disagree in the safe direction:
  # the crash retry's count is a superset of this one, so a shard the crash
  # retry calls failure-free is one this aggregate calls failure-free too.
  f=$(partition_failed_count "$log")

  properties[$i]="$p"
  tests_count[$i]="$t"
  failures[$i]="$f"

  total_properties=$((total_properties + p))
  total_tests=$((total_tests + t))
  total_failures=$((total_failures + f))

  # Cross-check (design doc section 4.5/2.2): on this toolchain exit 2 is
  # the normal "had ExUnit failures" code, not 1 -- and the parsed
  # failure count, not the raw exit code, is authoritative for AC3.
  partition_failed=0
  if [ "$has_result" -eq 0 ]; then
    # ISS-0921 (Q-912): a partition BEAM that dies with no ExUnit summary used
    # to leave only the line above. Decode the exit status (128+N = killed by
    # signal N, e.g. 137=KILL, 143=TERM -- the "someone else killed it" vs "it
    # crashed on its own" discriminator) and print the log tail inline, since
    # $tmp_dir is deleted by the EXIT trap and nothing else would keep it.
    # T-3319: a BEAM that gets TERM shuts down noisily (an `elixir_config` /
    # `untrap_signal` "no process" EXIT) and may exit 0, which reads like a test
    # that killed a VM service. Say who killed it, next to that noise.
    # T-4517: the partition may have been killed by THIS script's watchdog (the
    # wall-clock bound, the per-file stall limit, the output-silence limit).
    # That is not a "compile/config/crash abort" and not an "external kill":
    # the runner killed it, after N seconds, for a reason it wrote down. Say
    # exactly that, first, and say how long the partition ran -- the exit code
    # (0, the BEAM's clean shutdown on TERM) hides it.
    if [ -f "$tmp_dir/killed-$i.txt" ]; then
      _kill_reason=$(cat "$tmp_dir/killed-$i.txt" 2>/dev/null || true)
      _kill_elapsed=$(( ${part_end_epoch[$i]:-0} - ${part_start_epoch[$i]:-0} ))
      echo "test_parallel: ERROR partition $i was killed by this script's watchdog after ${_kill_elapsed}s: ${_kill_reason} -- the shutdown errors in the log below follow from that kill" >&2
      echo "test_parallel: WARNING partition $i has no Result: line in its log (exit=$ex) -- the partition was killed, so its log carries no ExUnit summary" >&2
    else
      echo "test_parallel: WARNING partition $i has no Result: line in its log (compile/config/crash abort), exit=$ex" >&2
    fi
    if [ "$ex" -gt 128 ] 2>/dev/null; then
      echo "test_parallel: partition $i exit $ex = killed by signal $((ex - 128)) ($(kill -l $((ex - 128)) 2>/dev/null || echo unknown)) -- external kill or OOM, not an ExUnit failure" >&2
    fi
    echo "test_parallel: ---- last 25 lines of partition-$i.log (ISS-0921) ----" >&2
    tail -n 25 "$log" >&2
    echo "test_parallel: ---- end partition-$i.log tail ----" >&2
    partition_failed=1
  elif [ "$ex" -eq 0 ] && [ "$f" -eq 0 ]; then
    : # consistent clean pass, no warning
  elif [ "$ex" -eq 2 ] && [ "$f" -gt 0 ]; then
    : # consistent failure, no warning
  elif [ "$ex" -eq 2 ] && [ "$f" -eq 0 ]; then
    echo "test_parallel: WARNING partition $i exit 2 but 0 parsed failures (see design section 2.2/OQ-5)" >&2
  else
    echo "test_parallel: WARNING partition $i exit code / parsed count mismatch (exit=$ex, failures=$f)" >&2
    # T-4501: a partition that one of this script's watchdogs killed still
    # prints its Result line (the BEAM's shutdown prints the summary of what
    # ran), so the kill reaches the summary as a bare "exit code / parsed
    # count mismatch" with NO reason -- the reader cannot tell a killed
    # partition from a test failure. The watchdogs wrote the reason into
    # killed-<i>.txt; name it here. (Extended CI run 48992374096: shard 1/8
    # partition 1 -- "partition 1: 382 tests, 0 properties, 0 failures, exit
    # 1" -- and shard 7/8 partition 25 -- "partition 25: 919 tests, 0
    # properties, 0 failures, exit 1" -- were both kills of this shape.)
    if [ -f "$tmp_dir/killed-$i.txt" ]; then
      _kill_reason=$(cat "$tmp_dir/killed-$i.txt" 2>/dev/null || true)
      _kill_elapsed=$(( ${part_end_epoch[$i]:-0} - ${part_start_epoch[$i]:-0} ))
      echo "test_parallel: ERROR partition $i was killed by this script's watchdog after ${_kill_elapsed}s: ${_kill_reason} -- the shutdown errors in its log follow from that kill" >&2
    fi
    partition_failed=1
  fi

  if [ "$f" -gt 0 ]; then
    partition_failed=1
  fi
  if [ "$partition_failed" -eq 1 ]; then
    any_failed=1
  fi

  plural_p="properties"
  [ "$p" -eq 1 ] && plural_p="property"
  # T-4517: a partition that was killed by one of this script's watchdogs and
  # then reported on the rerun says so on its own line: the counts below are
  # the RERUN's counts, and a reader must not mistake them for the first run's.
  # T-4518: the same for a partition the crash retry re-ran -- its counts are
  # the RETRY's counts, so the line says the partition ran twice.
  if [ "${retried_partition[$i]:-0}" = "1" ]; then
    echo "partition $i: $t tests, $p $plural_p, $f failures, exit $ex (retried once after a watchdog kill: ${retry_note[$i]:-})"
  elif [ "${crash_retried_partition[$i]:-0}" = "1" ]; then
    echo "partition $i: $t tests, $p $plural_p, $f failures, exit $ex (retried once after a runner crash: no test failed)"
  else
    echo "partition $i: $t tests, $p $plural_p, $f failures, exit $ex"
  fi
  _ps="${part_start_epoch[$i]:-}"; _pe="${part_end_epoch[$i]:-}"
  if [ -n "$_ps" ] && [ -n "$_pe" ]; then
    echo "test_parallel: partition $i elapsed=$((_pe - _ps))s start=$(date -u -d "@$_ps" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo unknown) end=$(date -u -d "@$_pe" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo unknown)"
  fi
  if [ "${TEST_PARALLEL_PRINT_SLOWEST:-0}" = "1" ]; then
    awk -v p="$i" '
      # Real ExUnit shape: header, a blank line, content lines, blank line
      # (the tests block and the modules block share the same header text).
      /^Top [0-9]+ slowest/ { on=1; seen=0; print "test_parallel: partition " p " slowest: " $0; next }
      on && /^[[:space:]]*$/ { if (seen) on=0; next }
      on { seen=1; print "test_parallel: partition " p " slowest: " $0 }
    ' "$log"
  fi

  i=$((i + 1))
done

total_passed=$((total_properties + total_tests - total_failures))
total_all=$((total_properties + total_tests))

# ISS-0917 §2.2/AC3: explicit, structural invariant -- reporting_count == N
# -- checked ONCE here, independent of (in addition to) the per-partition
# has_result/partition_failed anomaly checks the loop above already does.
# ALWAYS a hard failure when it doesn't hold, regardless of what
# total_failures parsed to (the exact "1553 tests/0 failures" shape this
# issue reports, with only 5/16 partitions having actually reported).
# Printed BEFORE the combined summary line below, so this is the first
# thing visible, not something a reader has to scroll up past a
# misleadingly-clean-looking totals line to find.
if [ "$reporting_count" -ne "$expected_reports" ]; then
  echo "test_parallel: ERROR only $reporting_count/$expected_reports partitions reported a Result: line -- missing (never reported) partition(s): ${missing_partition_indices[*]}" >&2
  any_failed=1
fi

echo "---"
echo "combined: $total_tests tests, $total_properties properties, $total_failures failures ($total_passed/$total_all passed) -- $reporting_count/$expected_reports partitions reported${slice_suffix}"

# --- Step 5: exit-code contract (AC3) --------------------------------------
#
# Authoritative signal is the parsed failure count (any_failed, set above
# from failures_i and the has-Result-line check), not raw per-partition
# exit codes -- see design doc section 4.6.

exit "$any_failed"
