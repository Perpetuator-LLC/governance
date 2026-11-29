#!/usr/bin/env bash
# tests/check-cadence.test.sh — a document naming a cadence must name its routine (#162).
#
# Fixture, expected values derived by hand:
#   kpi-weekly.md      cadence: weekly, no routine                          -> NO-ROUTINE
#   kpi-armed.md       cadence: weekly, routine: tasks/snap/SKILL.md (exists) -> clean
#   kpi-dangling.md    cadence: daily,  routine: tasks/missing/SKILL.md      -> ROUTINE-NAMES-NOTHING
#   decision-once.md   cadence: once                                         -> not a recurrence, skipped
#   decision-named.md  cadence: monday, routine: nightly-vault (a name)      -> clean (declared)
#   broken.md          frontmatter that will not parse                       -> UNREADABLE (own count)
#   plain.md           no cadence                                            -> clean
#   empty-cadence.md   cadence: "" (present, empty)                          -> clean, not a recurrence
#   list-frontmatter.md whole frontmatter parses to a LIST, not a dict        -> UNREADABLE, never a crash
#   tasks/snap/SKILL.md  the routine's file, no frontmatter (never yielded)
# => checked 7 · 4 name a cadence · 2 unreadable · 2 findings · exit 1.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CC="$ROOT/bin/check-cadence"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/check-cadence.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT
fails=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; fails=$((fails + 1)); }

V="$TMP/vault"; mkdir -p "$V/tasks/snap"
fm() { printf -- '---\n%s\n---\nbody\n' "$2" > "$V/$1"; }
fm kpi-weekly.md      $'type: kpi\ncadence: weekly'
fm kpi-armed.md       $'type: kpi\ncadence: weekly\nroutine: tasks/snap/SKILL.md'
fm kpi-dangling.md    $'type: kpi\ncadence: daily\nroutine: tasks/missing/SKILL.md'
fm decision-once.md   $'type: decision\ncadence: once'
fm decision-named.md  $'type: decision\ncadence: monday\nroutine: nightly-vault'
fm broken.md          $'cadence: weekly: [unclosed'
fm plain.md           $'type: note'
fm empty-cadence.md   $'type: kpi\ncadence: ""'
printf -- '---\n- just\n- a\n- list\n---\nbody\n' > "$V/list-frontmatter.md"
echo "the task body" > "$V/tasks/snap/SKILL.md"

echo "── check-cadence"
out=$("$CC" --vault-root "$V" 2>&1); rc=$?
[ $rc -eq 1 ] && pass "findings exit 1" || fail "exit $rc, expected 1"
grep -q 'checked 7 frontmatter(s) · 4 name a cadence · 2 unreadable' <<<"$out" \
  && pass "counts: 7 checked, 4 with a cadence, 2 unreadable" || fail "counts wrong: $(grep checked <<<"$out")"
grep -qE 'NO-ROUTINE +kpi-weekly.md' <<<"$out" && pass "a cadence with no routine is a finding" || fail "kpi-weekly not reported"
grep -qE 'ROUTINE-NAMES-NOTHING +kpi-dangling.md' <<<"$out" && pass "a routine path that resolves to nothing is a finding" \
  || fail "kpi-dangling not reported"
grep -qE 'UNREADABLE +broken.md' <<<"$out" && pass "an unparseable frontmatter is reported as UNREADABLE" || fail "broken.md not reported"
grep -qE 'UNREADABLE +list-frontmatter.md' <<<"$out" \
  && pass "a frontmatter that parses to a LIST (not a dict) is UNREADABLE, not a crash" || fail "list-frontmatter.md not reported"
! grep -qE '(NO-ROUTINE|NOTHING) +(kpi-armed|decision-once|decision-named|plain|empty-cadence)' <<<"$out" \
  && pass "an existing routine, a one-time value, a named routine, no cadence, and an EMPTY cadence are all clean" \
  || fail "a clean document was reported: $(grep -E 'armed|once|named|plain|empty-cadence' <<<"$out")"
[ "$(grep -cE '^  (NO-ROUTINE|ROUTINE-NAMES-NOTHING)' <<<"$out")" = 2 ] && pass "exactly 2 findings" \
  || fail "finding count: $(grep -cE '^  (NO-ROUTINE|ROUTINE-NAMES-NOTHING)' <<<"$out")"

"$CC" --vault-root "$V" --baseline "$TMP/b.json" --write-baseline >/dev/null 2>&1
out=$("$CC" --vault-root "$V" --baseline "$TMP/b.json" 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q 'baseline: 2 entr(ies)' <<<"$out" && pass "a baseline suppresses the known two, and prints its size" \
  || fail "baseline: rc $rc, $(grep baseline <<<"$out")"
grep -q '2 unreadable' <<<"$out" && pass "the unreadable count still shows with a baseline" || fail "unreadable count hidden"
fm kpi-new.md $'type: kpi\ncadence: monthly'
out=$("$CC" --vault-root "$V" --baseline "$TMP/b.json" 2>&1); rc=$?
[ $rc -eq 1 ] && grep -qE 'NO-ROUTINE +kpi-new.md' <<<"$out" && ! grep -q 'kpi-weekly' <<<"$out" \
  && pass "a NEW finding fails through the baseline, alone" || fail "new finding: rc $rc"

"$CC" --vault-root "$TMP/no-such" >/dev/null 2>&1; [ $? -eq 2 ] && pass "a missing root is an instrument fault (exit 2)" \
  || fail "missing root did not exit 2"
mkdir -p "$TMP/empty"; "$CC" --vault-root "$TMP/empty" >/dev/null 2>&1; [ $? -eq 2 ] \
  && pass "a root with no markdown is an instrument fault, never a clean vault" || fail "empty root did not exit 2"

# --- governance#458: a RETIRED status with a cadence and no routine is out of scope, not NO-ROUTINE,
#     but the MIRROR case (retired, with a routine STILL set) is its own real finding --------------
R="$TMP/retired-vault"; mkdir -p "$R"
fmr() { printf -- '---\n%s\n---\nbody\n' "$2" > "$R/$1"; }
fmr superseded-clean.md  $'type: kpi\nstatus: superseded\ncadence: daily'
fmr parked-clean.md      $'type: kpi\nstatus: parked\ncadence: weekly'
fmr retired-armed.md     $'type: kpi\nstatus: retired\ncadence: daily\nroutine: nightly-vault'
fmr archived-clean.md $'type: kpi\nstatus: archived\ncadence: weekly'
fmr draft-unbound.md     $'type: kpi\nstatus: draft\ncadence: weekly'
out=$("$CC" --vault-root "$R" 2>&1); rc=$?
[ $rc -eq 1 ] && pass "retired-vault: exit 1 (the live draft finding alone keeps this red)" \
  || fail "retired-vault: exit $rc, expected 1"
! grep -qE '(NO-ROUTINE|ROUTINE-NAMES-NOTHING) +(superseded-clean|parked-clean|archived-clean)\.md' <<<"$out" \
  && pass "a retired/parked/superseded/archived status with no routine is OUT OF SCOPE, never NO-ROUTINE" \
  || fail "a retired doc with no routine was wrongly reported: $(grep -E 'superseded-clean|parked-clean|archived-clean' <<<"$out")"
grep -q '3 out of scope (retired)' <<<"$out" \
  && pass "the summary line states how many were skipped as retired" \
  || fail "out-of-scope count missing or wrong: $(grep 'out of scope' <<<"$out")"
grep -qE 'RETIRED-STILL-ARMED +retired-armed.md' <<<"$out" \
  && pass "the MIRROR case -- retired but still routined -- is reported as its own category, not hidden" \
  || fail "retired-armed.md (retired + a live routine) was not reported"
grep -qE 'NO-ROUTINE +draft-unbound.md' <<<"$out" \
  && pass "a draft (not retired) with a cadence and no routine still fails -- the check must not go green here" \
  || fail "draft-unbound.md (a genuinely unbound live KPI) was not reported"

# --- governance#456/#458: a nested checkout (worktree) is excluded, and the exclusion is reported ---
WT="$R/.claude/worktrees/agent-fakewt"; mkdir -p "$WT"
printf -- '---\ntype: kpi\ncadence: weekly\n---\nbody\n' > "$WT/ghost.md"
out=$("$CC" --vault-root "$R" 2>&1)
! grep -q 'ghost.md' <<<"$out" \
  && pass "a cadence finding inside .claude/worktrees/ never reaches the report" \
  || fail "a worktree ghost file was reported"
grep -q 'SKIPPED directories' <<<"$out" && grep -qE 'worktrees +1 instance.*1 \.md file' <<<"$out" \
  && pass "the skipped worktree directory is named, with its md-file cost" \
  || fail "skipped-dirs summary missing or wrong: $(grep -A1 SKIPPED <<<"$out")"
rm -rf "$R/.claude"

echo
if [[ $fails -eq 0 ]]; then echo "  ✅ all checks passed"; else echo "  ❌ $fails failed"; fi
exit $(( fails > 0 ))
