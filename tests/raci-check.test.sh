#!/usr/bin/env bash
# raci-check.test.sh
#
# Known answers for raci-check: one R and one A pass (the same party in both included); two R's,
# two A's or none are refused with file, line, row and the parties named; a parenthesised note is
# never a party; a table without an R and an A column is ignored, and a scan that finds no RACI
# table at all is NOT CHECKED (exit 3), never clean.

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$ROOT/bin/raci-check"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()   { echo "  ✅ $1"; pass=$((pass+1)); }
bad()  { echo "  ❌ $1"; fail=$((fail+1)); }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }
run()  { python3 "$CHECK" "$@" >"$TMP/out" 2>"$TMP/err"; echo $?; }

echo "raci-check"
check "the script is executable" "[ -x '$CHECK' ]"

cat > "$TMP/good.md" <<'DOC'
# Ownership

| system | **A**ccountable | **R**esponsible (does the edit) | Consulted |
|---|---|---|---|
| Billing | **Finance lead** | billing-lane (its build twin · a container) | Ops, Legal |
| Search | Product lead | Product lead | |
DOC
rc="$(run "$TMP/good.md")"
check "known-GOOD: one R and one A per row, R = A allowed, a note with separators inside is one party (exit 0)" "[ '$rc' = '0' ]"
check "known-GOOD: the summary counts the table and its rows" "grep -q '1 table(s), 2 row(s), 0 finding(s)' '$TMP/out'"

cat > "$TMP/bad.md" <<'DOC'
| system | A | R | notes |
|---|---|---|---|
| Mail | ops-lead | mail-lane · records-lane | two doers |
| Wiki | — | wiki-lane | nobody answers |
| Chat | lead-a · lead-b | chat-lane | |
| Backups | ops-lead | | |
| Ledger | ops-lead | ledger-lane | fine |
DOC
rc="$(run "$TMP/bad.md")"
check "known-BAD: a bad row fails the file (exit 1)" "[ '$rc' = '1' ]"
check "two R's are refused, naming the line, the row and both parties" "grep -qF 'bad.md:3: Mail: 2 R'\''s: mail-lane, records-lane' '$TMP/out'"
check "a dash is no A" "grep -qF 'bad.md:4: Wiki: no A' '$TMP/out'"
check "two A's are refused" "grep -qF 'bad.md:5: Chat: 2 A'\''s: lead-a, lead-b' '$TMP/out'"
check "an empty R cell is no R" "grep -qF 'bad.md:6: Backups: no R' '$TMP/out'"
check "the one good row among them is not reported" "! grep -q 'Ledger' '$TMP/out'"
check "exactly four findings" "grep -q '5 row(s), 4 finding(s)' '$TMP/out'"

cat > "$TMP/seps.md" <<'DOC'
| item | Responsible | Accountable |
|---|---|---|
| one | a / b | x |
| two | a + b | x |
| three | a & b | x |
| four | `a` | **x** (on leave · y covers) |
| five | whoever creates it, at creation | ops-lead, or a deputy on its direction |
DOC
rc="$(run "$TMP/seps.md")"
check "slash, plus and ampersand separate parties; markup, a note and a prose comma do not" \
  "[ '$rc' = '1' ] && grep -c 'R'\''s:' '$TMP/out' | grep -qx 3 && ! grep -q 'four' '$TMP/out' && ! grep -q 'five' '$TMP/out'"

cat > "$TMP/other.md" <<'DOC'
| name | value |
|---|---|
| retries | 3 |
DOC
rc="$(run "$TMP/other.md")"
check "a table with no R and A column is not checked: NOT CHECKED (exit 3), never clean" "[ '$rc' = '3' ] && grep -q 'NOT CHECKED' '$TMP/err'"
rc="$(run "$TMP/other.md" "$TMP/good.md")"
check "a file without a RACI table beside one with it: the one is checked (exit 0)" "[ '$rc' = '0' ]"

rc="$(run "$TMP/nope.md")"
check "an unreadable path cannot run (exit 2), naming it" "[ '$rc' = '2' ] && grep -q 'cannot read .*nope.md' '$TMP/err'"
rc="$(run)"
check "no paths cannot run (exit 2)" "[ '$rc' = '2' ]"

rc="$(run --json "$TMP/bad.md")"
check "--json lists each finding with its parties" \
  "[ '$rc' = '1' ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d[\"rows\"]==5 and len(d[\"findings\"])==4 and d[\"findings\"][0][\"parties\"]==[\"mail-lane\",\"records-lane\"]' '$TMP/out'"

# Split on the escaped pipe, the row would read R = "a \", A = "—": a false "no A".
printf '| item | R | A |\n|---|---|---|\n| escaped | a \\| — | x |\n' > "$TMP/esc.md"
rc="$(run "$TMP/esc.md")"
check "an escaped pipe stays inside its cell" "[ '$rc' = '0' ]"

# A table with no rows owns nothing: "0 findings" would read as clean.
printf '| item | R | A |\n|---|---|---|\n\ntext\n' > "$TMP/empty.md"
rc="$(run "$TMP/empty.md")"
check "a RACI table with no rows is NOT CHECKED (exit 3), naming its line" \
  "[ '$rc' = '3' ] && grep -q 'NOT CHECKED .*empty.md:1 has no rows' '$TMP/err'"
rc="$(run "$TMP/good.md" "$TMP/empty.md")"
check "…also beside a table that has rows (exit 3)" "[ '$rc' = '3' ]"
rc="$(run "$TMP/empty.md" "$TMP/bad.md")"
check "…and a finding elsewhere still wins (exit 1)" "[ '$rc' = '1' ]"

# Every form that renders as a table is checked. Each bad table stands beside a good one, because a
# table that is skipped is only visible there: alone it would already exit 3.
forms() {  # label, the bad table
  { printf '| item | R | A |\n|---|---|---|\n| fine | a | b |\n\n'; printf '%s\n' "$2"; } > "$TMP/form.md"
  rc="$(run "$TMP/form.md")"
  check "$1" "[ '$rc' = '1' ] && grep -qF \"broken: 2 R's: a, c\" '$TMP/out' && grep -q '2 table(s), 2 row(s), 1 finding(s)' '$TMP/out'"
}
forms "a second table in the same file is checked"            $'| item | R | A |\n|---|---|---|\n| broken | a / c | b |'
forms "a separator row of single dashes is a table"           $'| item | R | A |\n|-|:-:|-|\n| broken | a / c | b |'
forms "a table without the outer pipes is a table"            $'item | R | A\n--- | --- | ---\nbroken | a / c | b'
forms "a table inside a block quote is a table"               $'> | item | R | A |\n> |---|---|---|\n> | broken | a / c | b |'
forms "a row without outer pipes under a header with them"    $'| item | R | A |\n|---|---|---|\nbroken | a / c | b'
forms "a line-break tag separates parties"                    $'| item | R | A |\n|---|---|---|\n| broken | a<br>c | b |'
forms "a heading right under a table ends it"                 $'| item | R | A |\n|---|---|---|\n| broken | a / c | b |\n## Next'

rc="$(run "$TMP/bad.md" "$TMP/good.md")"
check "a bad file followed by a good one still fails, with all its findings" \
  "[ '$rc' = '1' ] && grep -q '2 file(s), 2 table(s), 7 row(s), 4 finding(s)' '$TMP/out'"

cat > "$TMP/none.md" <<'DOC'
| item | R | A |
|---|---|---|
| one | none | x |
| two | TBD | x |
| three | n/a | x |
| four | N/A | x |
| five | ? | x |
| six | nora/adam | x |
DOC
rc="$(run "$TMP/none.md")"
check "none, tbd, n/a and ? name nobody: 'no R', never two parties" \
  "[ '$rc' = '1' ] && [ \"\$(grep -c ': no R$' '$TMP/out')\" = '5' ]"
check "…and a slash between two names that hold n/a's letters still separates them" "grep -qF \"six: 2 R's: nora, adam\" '$TMP/out'"

printf '| item | R | A |\n|---|---|---|\n| caf\351 | a | b |\n' > "$TMP/latin1.md"
rc="$(run "$TMP/latin1.md")"
check "a file that is not UTF-8 cannot run (exit 2), never the exit code of a finding" \
  "[ '$rc' = '2' ] && grep -q 'latin1.md: not UTF-8' '$TMP/err'"

echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
