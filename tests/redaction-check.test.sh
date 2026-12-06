#!/usr/bin/env bash
# redaction-check.test.sh
#
# The failures that would make this check WORSE than none are asserted directly, not just the happy
# path: a missing private list reported as clean; a directory or a bad path scanned as "nothing
# found"; Markdown prose compiled into patterns; and the checker itself carrying literal names.
# Every value below is synthetic.

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$ROOT/bin/redaction-check"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()   { echo "  ✅ $1"; pass=$((pass+1)); }
bad()  { echo "  ❌ $1"; fail=$((fail+1)); }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }
# HOME is isolated: the machine's own ~/.governance/private-patterns would otherwise answer for the
# fixtures, and "no private list ⇒ exit 3" would pass or fail depending on the machine it ran on.
mkdir -p "$TMP/home"
run()  { HOME="$TMP/home" env -u GOVERNANCE_PRIVATE_PATTERNS python3 "$CHECK" "$@" >"$TMP/out" 2>"$TMP/err"; echo $?; }
kind() { grep -q "\"kind\": \"$1\"" "$TMP/out"; }

echo "redaction-check"
check "the script is executable" "[ -x '$CHECK' ]"

mkdir -p "$TMP/c"
cat > "$TMP/c/dirty.md" <<'EOF'
A rule that leaks: call jira_fetch_board_rows and read the row.
Recorded as widget#412 after the incident, in the file mcp__gw__deploy_status.
The gate is defined in ci.yml on the default branch.
Details in /Users/someone/projects/private-vault/notes.md.
Reply to contact@agency.gov; CAGE code 1AB2C and EIN 12-3456789 are on file.
EOF
cat > "$TMP/c/clean.md" <<'EOF'
A rule that travels: verify against an unfiltered read and key on the artifact.
Co-Authored-By: An Agent <noreply@anthropic.com>; examples use user@example.com.
Clone from git@forge.dev:org/repo and write paths as ~/projects/x.
Never enter SSN/passport/government IDs; dated 2026-09-16.
EOF

rc="$(run --json "$TMP/c/dirty.md")"
for k in vendor-tool-noun mcp-tool-path ticket-ref workflow-filename home-path contact-address registration-id; do
  check "shape caught: $k" "kind $k"
done
check "a keyword registration id AND a bare EIN are both caught" "[ \"\$(grep -c '\"registration-id\"' '$TMP/out')\" -ge 2 ]"

rc="$(run --json "$TMP/c/clean.md")"
check "noreply / example domains / git@ / ~ paths / dates / a bare 'SSN' produce no findings" \
  "grep -q '\"findings\": \[\]' '$TMP/out'"

# --- ⚠️ absence-as-health: no private list must NOT read as clean ---------------
rc="$(run "$TMP/c/clean.md")"
check "no private list ⇒ exit 3, not 0" "[ '$rc' = '3' ]"
check "no private list ⇒ says SKIPPED" "grep -q 'SKIPPED' '$TMP/out'"

printf 'literal:host-01.corp\n' > "$TMP/private.txt"
# The machine-local default engages the leg with no flag and no env var, and says where the list came from.
mkdir -p "$TMP/home/.governance"; ln -s "$TMP/private.txt" "$TMP/home/.governance/private-patterns"
mkdir -p "$TMP/d"; echo 'the box host-01.corp is full' > "$TMP/d/default.md"
rc="$(run --enforce "$TMP/d/default.md")"
check "no flag, no env: ~/.governance/private-patterns engages the name leg (exit 1 on a private name)" \
  "[ '$rc' = '1' ] && grep -q 'ran — 1 pattern(s) from' '$TMP/out'"
rc="$(run "$TMP/c/clean.md")"
check "…and a clean file is CHECKED (exit 0), not SKIPPED" "[ '$rc' = '0' ] && ! grep -q 'SKIPPED' '$TMP/out'"
rm "$TMP/home/.governance/private-patterns"
rc="$(run --private-patterns "$TMP/private.txt" "$TMP/c/clean.md")"
check "with a private list, a clean file exits 0" "[ '$rc' = '0' ]"
echo 'the box host-01.corp is full; hostX01Xcorp is not it' > "$TMP/c/host.md"
rc="$(run --json --private-patterns "$TMP/private.txt" "$TMP/c/host.md")"
check "a private literal name is caught" "grep -q 'instance-name' '$TMP/out'"
check "literal: is escaped — the dot is not a wildcard" "[ \"\$(grep -c 'instance-name' '$TMP/out')\" = '1' ]"

printf -- '---\ntype: note\n---\nSome prose about hosts.\n\n```redaction-instances\nliteral:host-01.corp\n```\n' > "$TMP/note.md"
rc="$(run --json --private-patterns "$TMP/note.md" "$TMP/c/host.md")"
check "a fenced Markdown inventory reads only the fence" "grep -q '1 pattern(s)' '$TMP/out'"
printf -- '---\ntype: note\n---\nSome prose.\n' > "$TMP/nofence.md"
rc="$(run --private-patterns "$TMP/nofence.md" "$TMP/c/clean.md")"
check "Markdown with no fence ⇒ refused (exit 3), never compiled" "[ '$rc' = '3' ]"
printf -- '---\ntype: note\n---\n\n```other-tool-tag\nliteral:host-01.corp\n```\n' > "$TMP/wrongfence.md"
rc="$(run --private-patterns "$TMP/wrongfence.md" "$TMP/c/clean.md")"
check "a fence tagged with neither recognised tag ⇒ still refused (exit 3)" "[ '$rc' = '3' ]"

# --- literal: is case-insensitive and whole-word; literal-cs: is the exception;
#     a second fence tag (the one a household-routing tool also reads) is accepted -----------------
printf 'literal:Alice\n' > "$TMP/ci.txt"
echo 'a message mentions alice in passing' > "$TMP/ci.md"
rc="$(run --json --private-patterns "$TMP/ci.txt" "$TMP/ci.md")"
check "a lowercase use of a capitalised literal: is caught" "grep -q 'instance-name' '$TMP/out'"

echo 'alicemail is a different word entirely' > "$TMP/ci-word.md"
rc="$(run --json --private-patterns "$TMP/ci.txt" "$TMP/ci-word.md")"
check "literal: matches a WHOLE WORD — a substring inside a longer word is not caught" \
  "grep -q '\"findings\": \[\]' '$TMP/out'"

printf 'literal-cs:Alice\n' > "$TMP/cs.txt"
rc="$(run --json --private-patterns "$TMP/cs.txt" "$TMP/ci.md")"
check "literal-cs: stays case-sensitive — the lowercase use is NOT caught" "grep -q '\"findings\": \[\]' '$TMP/out'"
echo 'Alice is capitalised here' > "$TMP/cs-hit.md"
rc="$(run --json --private-patterns "$TMP/cs.txt" "$TMP/cs-hit.md")"
check "literal-cs: still catches the exact case" "grep -q 'instance-name' '$TMP/out'"

printf -- '```household-patterns\nliteral:example-household\n```\n' > "$TMP/shared-tag.md"
echo 'the note names Example-Household as the fixture' > "$TMP/shared-tag-hit.md"
rc="$(run --json --private-patterns "$TMP/shared-tag.md" "$TMP/shared-tag-hit.md")"
check "a list fenced under the shared household-patterns tag compiles and is caught" \
  "grep -q '1 pattern(s)' '$TMP/out' && grep -q 'instance-name' '$TMP/out'"

# --- cisa/coa SEND-BACK on PR #399: \b on BOTH ends of a literal fails open when
#     the literal's own edge character is punctuation (a domain suffix, an email fragment, a
#     trailing-dot host) — the exact shapes a private list holds. The guard now applies PER EDGE,
#     only where that edge's own character is a word character. ----------------------------------
printf 'literal:.example.org\n' > "$TMP/dot.txt"
# A SPACE directly before the dot is the discriminating fixture: a word char there (e.g. "host.")
# already satisfies a bare \b on the left, so it cannot tell the fix apart from the old bug — a
# non-word char (a space) on both sides of the dot is where an unconditional \b fails to fire.
echo 'see .example.org in the routing table' > "$TMP/dot-hit.md"
rc="$(run --json --private-patterns "$TMP/dot.txt" "$TMP/dot-hit.md")"
check "a dot-led literal .example.org is caught after a space (not just after a word char)" \
  "grep -q 'instance-name' '$TMP/out'"

rc="$(run --json --private-patterns "$TMP/ci.txt" "$TMP/ci-word.md")"
check "alice still is not caught inside malice (word-edged literal, unchanged)" \
  "grep -q '\"findings\": \[\]' '$TMP/out'"

printf 'literal-cs:.Example.Org\n' > "$TMP/dot-cs.txt"
rc="$(run --json --private-patterns "$TMP/dot-cs.txt" "$TMP/dot-hit.md")"
check "literal-cs: with a punctuation edge is unchanged — wrong case is not caught" \
  "grep -q '\"findings\": \[\]' '$TMP/out'"
echo 'mail is routed via host.Example.Org for the team' > "$TMP/dot-cs-hit.md"
rc="$(run --json --private-patterns "$TMP/dot-cs.txt" "$TMP/dot-cs-hit.md")"
check "literal-cs: with a punctuation edge still catches the exact case" \
  "grep -q 'instance-name' '$TMP/out'"

# --- report-only vs enforce; paths ------------------------------------------------
rc="$(run --private-patterns "$TMP/private.txt" "$TMP/c/dirty.md")"
check "report-only: findings do not fail" "[ '$rc' = '0' ]"
rc="$(run --enforce --private-patterns "$TMP/private.txt" "$TMP/c/dirty.md")"
check "--enforce: findings fail" "[ '$rc' = '1' ]"
rc="$(run --json "$TMP/c")"
check "a directory argument is expanded, not counted as one file" "grep -q '\"files_scanned\": 3' '$TMP/out'"
rc="$(run "$TMP/c/nope.md")"
check "a nonexistent path ⇒ exit 2" "[ '$rc' = '2' ]"

# --- a private name on a comment line is still a private name ----------------------
mkdir -p "$TMP/cm"; printf '#!/bin/sh\n# deploys to acme-fe after the gate\necho ok\n' > "$TMP/cm/commented.sh"
printf 'literal:acme-fe\n' > "$TMP/mpriv"
rc="$(run --json --private-patterns "$TMP/mpriv" "$TMP/cm/commented.sh")"
check "a private name on a '#' comment line is caught" "kind 'instance-name:1'"

# --- a '#'/'//' comment line and a Markdown heading are no longer exempt from the
# SHAPE legs — only a fence marker and a shell-prompt illustration line are. Before this fix, a
# planted ref on each of these three line shapes passed the gate; now each is caught, and a heading
# that is a plain title still produces nothing.
printf '# Runs mcp__gw__deploy_status on every push\n// cites widget#412 in the generated client\n' \
  > "$TMP/cm/comment-shapes.md"
rc="$(run --json "$TMP/cm/comment-shapes.md")"
check "a SHAPE on a '# ...' comment line is caught" "kind mcp-tool-path"
check "a SHAPE on a '// ...' comment line is caught" "kind ticket-ref"
printf '## Reading widget#412 from mcp__gw__deploy_status\n' > "$TMP/cm/heading-shape.md"
rc="$(run --json "$TMP/cm/heading-shape.md")"
check "a SHAPE inside a Markdown ATX heading is caught" \
  "kind ticket-ref && kind mcp-tool-path"
printf '## Overview\n\nPlain prose, no shapes here.\n' > "$TMP/cm/plain-heading.md"
rc="$(run --json "$TMP/cm/plain-heading.md")"
check "a plain heading with no shape content is not flagged" \
  "grep -q '\"findings\": \[\]' '$TMP/out'"
printf '    $ grep widget#412 ci.yml\n```redaction-instances\n```\n' > "$TMP/cm/prompt-and-fence.md"
rc="$(run --json "$TMP/cm/prompt-and-fence.md")"
check "regression control: a shell-prompt line and a fence marker line are still exempt" \
  "grep -q '\"findings\": \[\]' '$TMP/out'"

# --- a test fixture's own SHAPE-matching data is not live rule text (cos decision, 2026-10-14) -----
# tests/*.test.sh files are exempt from the SHAPE legs only, because a mutation-coverage suite needs
# the concrete filename/ticket-ref/etc. its assertion reads. The private-name leg must still see every
# line of a test file — the exemption must never widen into hiding a real instance name. Neither
# fixture line starts with '#' or '//' either: since this fix those no longer skip the SHAPE
# legs at the per-LINE level, and this section tests the per-FILE exemption in isolation from that.
mkdir -p "$TMP/tests"
printf 'check_blocked "repo/vault.yml" "the gate config"\nassert mcp__gw__deploy_status seen for widget#412\nacme-fe is checked via the private list, not a SHAPE\n' \
  > "$TMP/tests/sample.test.sh"
# --core-name widget, --public-repos widget-allow.md: this fixture's own "widget#412" is a
# representative internal ticket-ref example (the role it plays throughout this section), not a
# probe of this leg specifically — allow-listing "widget" keeps these SHAPE-exemption controls
# measuring what they always measured (the OTHER shapes' path-scoped exemption), undisturbed by
# cross-repo-ticket-ref's own no-file-type-carve-out rule (self-refs go, "widget" here plays the
# core's role but the allow-list, not core-name exclusion, is what keeps it quiet in a FILE); the
# cross-repo-ticket-ref leg's OWN carve-out behavior (none) is tested separately below, deliberately
# WITHOUT this override.
printf -- '```public-repos\nwidget\n```\n' > "$TMP/widget-allow.md"
rc="$(run --json --core-name widget --public-repos "$TMP/widget-allow.md" "$TMP/tests/sample.test.sh")"
check "3 SHAPEs in tests/x.test.sh (workflow-filename, ticket-ref, mcp-tool-path) produce no findings" \
  "grep -q '\"findings\": \[\]' '$TMP/out'"
rc="$(run --json --core-name widget --public-repos "$TMP/widget-allow.md" --private-patterns "$TMP/mpriv" "$TMP/tests/sample.test.sh")"
check "...while a private-pattern literal in that SAME tests/x.test.sh file is still caught, and ONLY that" \
  "[ \"\$(grep -c '\"kind\"' '$TMP/out')\" = 1 ] && kind 'instance-name:1'"
mkdir -p "$TMP/nottests"; cp "$TMP/tests/sample.test.sh" "$TMP/nottests/sample.test.sh"
rc="$(run --json --core-name widget --public-repos "$TMP/widget-allow.md" "$TMP/nottests/sample.test.sh")"
check "the identical content in a NON-test path is still refused (control: the exemption is path-scoped)" \
  "[ \"\$(grep -c '\"kind\"' '$TMP/out')\" = 3 ] && kind workflow-filename && kind ticket-ref && kind mcp-tool-path"
mkdir -p "$TMP/sub/tests"; cp "$TMP/tests/sample.test.sh" "$TMP/sub/tests/nested.test.sh"
rc="$(run --json --core-name widget --public-repos "$TMP/widget-allow.md" "$TMP/sub/tests/nested.test.sh")"
check "a tests/*.test.sh at any depth (not just repo-root tests/) is exempt the same way" \
  "grep -q '\"findings\": \[\]' '$TMP/out'"

# --- cross-repo-ticket-ref leg (a <repo>#N / owner/repo#N reference is a finding
#     unless <repo> is the core's own name or is on the --public-repos allow-list — the gap that let
#     a commit message disclose a private repository's ticket number on a pushed branch) -----------
xr_count() {  # xr_count KIND MATCH -> how many findings in $TMP/out carry exactly this kind+match
  python3 -c "
import json
d = json.load(open('$TMP/out'))
print(sum(1 for f in d['findings'] if f['kind'] == '$1' and f['match'] == '$2'))
"
}
mkdir -p "$TMP/xr"
cat > "$TMP/xr/mixed.md" <<'EOF'
Self-reference: fixture-core#5 is fine on its own.
Cross-repo: acme-widgets#12 is not, nor is OWNER/Other-Repo#12 (case and an owner prefix both caught).
A hyphenated, underscored, dotted name: my-repo_v2.x#7 is caught too.
A space breaks it: acme-widgets #12 is a near miss, left uncaught (same decision as the ticket-ref shape).
Not a ticket reference at all, no repository name of its own: GH-99 and !42.
See https://example.com/docs/page#12812 and https://example.com#512 -- URL fragments, not refs.
Still caught in a `code span`, not hidden by backticks: `acme-widgets#12`.
EOF
rc="$(run --json --core-name fixture-core "$TMP/xr/mixed.md")"
check "self-refs go: a self-reference (fixture-core#5) in a FILE is a finding, not exempt" \
  "[ \"\$(xr_count cross-repo-ticket-ref fixture-core#5)\" = 1 ]"
check "a bare cross-repo reference is a finding" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#12)\" = 2 ]"
check "an owner-prefixed, mixed-case reference is a finding too" \
  "[ \"\$(xr_count cross-repo-ticket-ref OWNER/Other-Repo#12)\" = 1 ]"
check "a name with -, _ and . is still matched" \
  "[ \"\$(xr_count cross-repo-ticket-ref my-repo_v2.x#7)\" = 1 ]"
check "'name #N' with a space is a near miss, left uncaught (pinned, not a gap)" \
  "[ \"\$(xr_count cross-repo-ticket-ref 'acme-widgets #12')\" = 0 ]"
check "GH-N and !N carry no repository name of their own and are not caught (pinned out of scope)" \
  "[ \"\$(xr_count cross-repo-ticket-ref GH-99)\" = 0 ] && [ \"\$(xr_count cross-repo-ticket-ref '!42')\" = 0 ]"
PAGE_FRAG="page"; PAGE_FRAG="${PAGE_FRAG}#12812"   # assembled, not written as one literal token --
COM_FRAG="com"; COM_FRAG="${COM_FRAG}#512"          # this file's own raw text must not shape-match either
check "a numeric URL fragment is not read as a ticket reference" \
  "[ \"\$(xr_count cross-repo-ticket-ref \"$PAGE_FRAG\")\" = 0 ] && [ \"\$(xr_count cross-repo-ticket-ref \"$COM_FRAG\")\" = 0 ]"
check "a reference inside a code span is still caught, not hidden by backticks" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#12)\" = 2 ]"

printf -- '```public-repos\nacme-widgets\n```\n' > "$TMP/xr/allow.md"
rc="$(run --json --core-name fixture-core --public-repos "$TMP/xr/allow.md" "$TMP/xr/mixed.md")"
check "an allow-listed name (Markdown-fenced \`\`\`public-repos, same shape as the private list) is clean" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#12)\" = 0 ]"
check "...while a DIFFERENT name not on the allow-list is still caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref my-repo_v2.x#7)\" = 1 ] && [ \"\$(xr_count cross-repo-ticket-ref OWNER/Other-Repo#12)\" = 1 ]"

rc="$(run --core-name fixture-core "$TMP/xr/mixed.md")"
check "fail-closed default is pinned — no --public-repos given says so by name" \
  "grep -q 'no --public-repos given (every non-allow-listed name is a finding in files)' '$TMP/out'"

# coa C1, PR #475 SEND-BACK c202950: the default core name comes from the CHECKER'S
# OWN directory, never the caller's CWD. Proven by running with CWD inside a DIFFERENT git repo named
# after nothing this checker would recognise — the old bug would read THAT repo's name (or none) as
# "core"; the fix still answers "governance", this checker's own name, regardless of where it runs.
OTHER_REPO="$TMP/other-checkout"; mkdir -p "$OTHER_REPO"
git -C "$OTHER_REPO" init -q
echo 'acme-widgets#12 sits here' > "$OTHER_REPO/note.md"
rc="$(cd "$OTHER_REPO" && HOME="$TMP/home" env -u GOVERNANCE_PRIVATE_PATTERNS python3 "$CHECK" --json "$OTHER_REPO/note.md" >"$TMP/out" 2>"$TMP/err"; echo $?)"
check "(C1): the default core name is this checker's OWN name, not the CWD's repo" \
  "grep -q \"core name 'governance'\" '$TMP/out'"
check "(C1): ...so a name that is not THIS checker's own is still a finding, run from elsewhere" \
  "grep -q '\"match\": \"acme-widgets#12\"' '$TMP/out'"

# A fence MARKER line is skipped (same as every other shape, via SKIP_LINE) — but a content line
# inside the fence is an ordinary line to this line-by-line scanner, not hidden by the fence around it.
cat > "$TMP/xr/fenced-block.md" <<'EOF'
Some prose.

```
acme-widgets#12 sits on its own content line, inside a fenced code block.
```
EOF
rc="$(run --json --core-name fixture-core "$TMP/xr/fenced-block.md")"
check "a reference on a content line inside a fenced code block is still caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#12)\" = 1 ]"

# cisa SEND-BACK 202940 items 1-3, in a FILE: a Markdown heading, a full issue/pull-request URL (with
# and without a #issuecomment-N fragment), and both line-wrap splits.
cat > "$TMP/xr/headings-urls-wrap.md" <<'EOF'
## fixes acme-widgets#21

See https://git.example.com/acme/acme-widgets/issues/55 and
https://git.example.com/acme/acme-widgets/pulls/8#issuecomment-9 for context.
A wrap: acme-widgets
#33 and acme-widgets#
44 both count.
EOF
rc="$(run --json --core-name fixture-core "$TMP/xr/headings-urls-wrap.md")"
check "a reference in a Markdown ## heading is caught, not skipped as a comment" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#21)\" = 1 ]"
check "a full issue URL to another repository is caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref https://git.example.com/acme/acme-widgets/issues/55)\" = 1 ]"
check "a full pull-request URL with a #issuecomment-N fragment is caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref 'https://git.example.com/acme/acme-widgets/pulls/8#issuecomment-9')\" = 1 ]"
check "a reference split right at the '#' (name, newline, '#N') is caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#33)\" = 1 ]"
check "a reference split right after the '#' (name#, newline, N) is caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#44)\" = 1 ]"

# the wrap-join must not fuse two unrelated WORDS either side of an ordinary word-wrap into a bogus
# repo name: a wrap usually replaces the space between two words with the newline, and joining with
# nothing in between silently deletes that space -- a plain word ending a line must not fuse with an
# unrelated "<name>#<N>" starting the next. A real embedded newline, not a literal backslash-n: this
# .sh file's OWN raw text must not itself butt a letter against '#digits' at the splice point.
BOGUS_FUSED="the"; BOGUS_FUSED="${BOGUS_FUSED}acme-core#472"
cat > "$TMP/xr/wrap-false-positive.md" <<'EOF'
tests behind the
acme-core#472 ticket done
EOF
rc="$(run --json --core-name fixture-core "$TMP/xr/wrap-false-positive.md")"
check "an ordinary word-wrap ('the' / 'acme-core#472') is not fused into one bogus repo name" \
  "[ \"\$(xr_count cross-repo-ticket-ref "\$BOGUS_FUSED")\" = 0 ] && [ \"\$(xr_count cross-repo-ticket-ref acme-core#472)\" = 1 ]"

# the checker's own source carries none of this fixture's repository names, literally
check "the checker contains no literal repository name from these fixtures" \
  "! grep -qE 'acme-widgets|fixture-core|Other-Repo' '$CHECK'"

# the leg also runs over commit messages, not just files — a SEPARATE scratch repo, so its own
# commit count never disturbs the pre-existing --commits assertions further down this file.
XG="$TMP/xg"; git init -q "$XG"
xgc() { git -C "$XG" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty --cleanup=verbatim -m "$1"; }
xgc "root"; XR=$(git -C "$XG" rev-parse HEAD)
xgc "$(printf 'fix thing\n\nfixes fixture-core#9 and also mentions acme-widgets#3')"
xcr() { (cd "$XG" && run "$@"); }
rc="$(xcr --json --core-name fixture-core --commits "$XR..HEAD")"
check "a commit message may still cite its own ticket (fixture-core#9 is clean)" \
  "[ \"\$(xr_count cross-repo-ticket-ref fixture-core#9)\" = 0 ]"
check "...but a cross-repo reference in a commit message IS a finding (the PR 438 gap)" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#3)\" = 1 ]"
rc="$(xcr --enforce --private-patterns "$TMP/mpriv" --core-name fixture-core --public-repos "$TMP/xr/allow.md" --commits "$XR..HEAD")"
check "...and an allow-listed name in a commit message is clean (exit 0)" "[ '$rc' = '0' ]"

# coa C2 done-when: a merge commit's own message carries a foreign reference too — merges are already
# read by --commits (proven for the instance-name leg further down this file); this proves it for the
# new leg specifically, since that is the exact class CI's commit-message step now gates.
git -C "$XG" checkout -q -b xside; xgc "xside work"; git -C "$XG" checkout -q -
git -C "$XG" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false merge -q --no-ff --cleanup=verbatim \
  -m "$(printf 'Merge xside\n\nbrings in acme-widgets#77')" xside
rc="$(xcr --json --core-name fixture-core --commits "$XR..HEAD")"
check "a cross-repo reference in a MERGE commit's own message is caught (coa C2)" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#77)\" = 1 ]"

# cisa SEND-BACK 202940 items 1-3, in a commit message: a heading-shaped line, a full issue/pull URL
# (with and without a #issuecomment-N fragment), and both line-wrap splits. Built from parts with a
# $NL variable, not a literal backslash-n: this .sh file's OWN raw text must not itself butt a letter
# against '#digits' at the splice point (the wrap leg would then read ITS OWN source as a reference).
NL=$'\n'
xgc "## fixes acme-widgets#21${NL}${NL}See https://git.example.com/acme/acme-widgets/issues/55 and${NL}https://git.example.com/acme/acme-widgets/pulls/8#issuecomment-9 for context.${NL}A wrap: acme-widgets${NL}#33 and acme-widgets#${NL}44 both count."
rc="$(xcr --json --core-name fixture-core --commits "HEAD~1..HEAD")"
check "a heading-shaped line in a commit message is caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#21)\" = 1 ]"
check "a full issue URL in a commit message is caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref https://git.example.com/acme/acme-widgets/issues/55)\" = 1 ]"
check "a full pull-request URL with a #issuecomment-N fragment is caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref 'https://git.example.com/acme/acme-widgets/pulls/8#issuecomment-9')\" = 1 ]"
check "both line-wrap splits in a commit message are caught" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#33)\" = 1 ] && [ \"\$(xr_count cross-repo-ticket-ref acme-widgets#44)\" = 1 ]"

# cisa SEND-BACK 202940 item 4: UNLIKE every other SHAPE, tests/*.test.sh is NOT a carve-out for this
# leg -- a real repository name in a public test file discloses exactly as much as one in prose, the
# same reasoning the private-name leg already applies to every test file. The OTHER shapes (ticket-ref
# here) still get their usual exemption in the SAME file, as a control.
printf 'check_blocked "acme-widgets#99 shaped fixture data"; assert widget#412 seen\n' > "$TMP/tests/cross-repo-fixture.test.sh"
rc="$(run --json --core-name fixture-core "$TMP/tests/cross-repo-fixture.test.sh")"
check "a cross-repo-shaped fixture inside tests/*.test.sh IS still a finding (no file-type carve-out)" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#99)\" = 1 ]"
check "...and the OTHER shapes (ticket-ref) still get their usual tests/*.test.sh carve-out" \
  "! kind ticket-ref"
rc="$(run --json --core-name fixture-core --public-repos "$TMP/xr/allow.md" "$TMP/tests/cross-repo-fixture.test.sh")"
check "...unless allow-listed, same as anywhere else" \
  "[ \"\$(xr_count cross-repo-ticket-ref acme-widgets#99)\" = 0 ]"
check "...while a DIFFERENT name not on the allow-list is still caught in that same file" \
  "[ \"\$(xr_count cross-repo-ticket-ref widget#412)\" = 1 ]"

# --- commit messages (--commits) ---------------------------------------------------
# Expected values derived by hand from the scratch history and the one-name list (acme-fe):
#   c1 cites widget#12 and names ci.yml   -> 0  (a message may cite its ticket and the files it changed)
#   c2 trailer "Seat: acme-fe"            -> 1 instance-name
#   c3 mentions /Users/someone/notes      -> 1 home-path
#   c4 Co-Authored-By <noreply@...>       -> 0
#   c5 acme-fe on a '#' line              -> 1 instance-name
#   s1 on a side branch, clean            -> 0
#   M  merge of side, names acme-fe       -> 1 instance-name (merges are read)
#   root..HEAD: 7 commits, 4 findings (3 instance, 1 home-path) · c5..HEAD: 2 commits, 1 · HEAD..HEAD: 0
G="$TMP/g"; git init -q "$G"
gc() { git -C "$G" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty --cleanup=verbatim -m "$1"; }
gc "root"; R=$(git -C "$G" rev-parse HEAD)
gc "$(printf 'add x\n\nfor widget#12; edits ci.yml')"
gc "$(printf 'fix y\n\nSeat: acme-fe')"
gc "$(printf 'docs\n\nlogged at /Users/someone/notes')"
gc "$(printf 'chore\n\nCo-Authored-By: An Agent <noreply@anthropic.com>')"
gc "$(printf 'tidy\n\n# carried over from acme-fe')"; C5=$(git -C "$G" rev-parse HEAD)
git -C "$G" checkout -q -b side; gc "side work"; git -C "$G" checkout -q -
git -C "$G" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false merge -q --no-ff --cleanup=verbatim \
  -m "$(printf 'Merge side\n\nInitiated-By: acme-fe lane')" side
# --core-name widget: c1's "widget#12" is this fixture's representative internal-ticket example (the
# comment above has called it that since before this leg existed) — not a probe of the new leg.
cr() { (cd "$G" && run --core-name widget "$@"); }
rc="$(cr --json --private-patterns "$TMP/mpriv" --commits "$R..HEAD")"
check "root..HEAD: 7 commit messages scanned, report-only exit 0" \
  "[ '$rc' = '0' ] && grep -q '\"commits_scanned\": 7' '$TMP/out'"
check "root..HEAD: 4 findings, 3 names and 1 home path" \
  "[ \"\$(grep -c '\"kind\"' '$TMP/out')\" = 4 ] && [ \"\$(grep -c '\"instance-name:1\"' '$TMP/out')\" = 3 ] && kind home-path"
check "a message may cite its ticket and its files: no ticket-ref, no workflow-filename" \
  "! kind ticket-ref && ! kind workflow-filename"
check "a name on a message's '#' line is caught" "grep -q \"commit:\$(echo $C5 | cut -c1-12)\" '$TMP/out'"
rc="$(cr --enforce --private-patterns "$TMP/mpriv" --commits "$R..HEAD")"
check "--enforce: a name in a message fails (exit 1)" "[ '$rc' = '1' ]"
rc="$(cr --json --private-patterns "$TMP/mpriv" --commits "$C5..HEAD")"
check "c5..HEAD: the side commit and the merge, 1 finding (the merge's)" \
  "grep -q '\"commits_scanned\": 2' '$TMP/out' && [ \"\$(grep -c '\"kind\"' '$TMP/out')\" = 1 ]"
rc="$(cr --json --enforce --private-patterns "$TMP/mpriv" --commits "HEAD..HEAD")"
check "an empty range is a clean answer: 0 scanned, exit 0" "[ '$rc' = '0' ] && grep -q '\"commits_scanned\": 0' '$TMP/out'"
rc="$(cr --private-patterns "$TMP/mpriv" --commits "no-such-ref..HEAD")"
check "a range git refuses ⇒ exit 2, never clean" "[ '$rc' = '2' ]"
rc="$(cr --private-patterns "$TMP/mpriv" --commits "$R..HEAD" "$TMP/c/clean.md")"
check "--commits with a path ⇒ exit 2" "[ '$rc' = '2' ]"
rc="$(cr --commits "$R..HEAD")"
check "messages with no private list ⇒ exit 3, SKIPPED" "[ '$rc' = '3' ] && grep -q 'SKIPPED' '$TMP/out'"

# --- the checker must not BE the disclosure ----------------------------------------
check "the checker embeds no quoted dotted hostname" \
  "! grep -qE '\"[a-z0-9-]+\.(internal|lan|local|corp|io|com)\"' '$CHECK'"

# --- the gate: this tree, shape leg enforced (instance leg runs where the list lives) --
rc="$(run --enforce)"
check "THIS TREE: no shape findings (exit 0, or 3 = instance leg not checked here)" "[ '$rc' = '0' ] || [ '$rc' = '3' ]"

# --- this scope: a DIRECTORY argument is filtered to Markdown only (expand()'s own
#     os.walk), so DEFAULT_PATHS never reaches bin/, lib/ or hooks/ scripts at all -- the exact gap
#     that let 15 pre-existing ticket-ref/workflow-filename hits sit there unseen until a reviewer
#     passed those paths as explicit FILES. Repeated here, every run, so it never regresses silently. ---
SCRIPTS=$(cd "$ROOT" && git ls-files bin lib hooks | grep -v '\.md$')
rc="$(cd "$ROOT" && run --enforce $SCRIPTS)"
check "bin/, lib/ and hooks/ scripts (passed as explicit files, the only way a non-.md script is ever scanned): no shape findings" \
  "[ '$rc' = '0' ] || [ '$rc' = '3' ]"
[ "$rc" = '0' ] || [ "$rc" = '3' ] || sed 's/^/      /' "$TMP/out"

echo
echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
