#!/usr/bin/env bash
# redirect-read-check.test.sh — a script never `cat`s the file a compound command redirects into
# (#276). Exhibit: a routine leg ran a loop `done > "$S/out.txt" 2>&1 &` (BACKGROUNDED — that detail
# is what made it real), then `cat "$S/out.txt"`; with the redirect still in force the cat appended
# the file to itself, and every read of it hung. Every expected finding, with its line number, is
# derived from the fixtures below, not read back from the tool. Each known-good case is the same
# shape with one property inverted (core AGENTS.md: "the exhibit that taught you the rule is the
# thing hiding its mirror" — here, a FOREGROUND compound followed by a `cat` is that mirror: its
# redirect already closed, so it is safe, same as a simple command's).

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RRC="$ROOT/bin/redirect-read-check"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()  { echo "  ✅ $1"; pass=$((pass+1)); }
bad() { echo "  ❌ $1"; fail=$((fail+1)); }
mkdir -p "$TMP/bad" "$TMP/good" "$TMP/empty"

# --- known-bad ------------------------------------------------------------------------------------
# 1 the exhibit, faithfully: the loop is BACKGROUNDED (the real incident's own detail), then cat
#   (cat on line 5)
cat > "$TMP/bad/exhibit.sh" <<'EOF'
#!/usr/bin/env bash
for b in $branches; do
  probe "$b"
done > "$S/out.txt" 2>&1 &
echo done; cat "$S/out.txt"
EOF
# 2 backgrounded loop, then cat (cat on line 3)
cat > "$TMP/bad/background.sh" <<'EOF'
#!/usr/bin/env bash
while read -r b; do probe "$b"; done < list > "$OUT" 2>&1 &
cat "$OUT"
EOF
# 3 the literal self-feed: the cat INSIDE the redirected group (line 2)
cat > "$TMP/bad/inside.sh" <<'EOF'
#!/usr/bin/env bash
{ work; cat "$X"; } >> "$X"
EOF
# 3b the same self-feed with a SUBSHELL `( … )`, not a `{ … }` group (coa governance#276 c120969
#    mutant M9: dropping "(" from the openers it tracks must not silently stop catching this) (line 2)
cat > "$TMP/bad/subshell.sh" <<'EOF'
#!/usr/bin/env bash
( work; cat "$X"; ) > "$X"
EOF
# 4 spelt two ways: ${S} in the redirect, $S in the cat, unquoted; backgrounded (line 3)
cat > "$TMP/bad/spelling" <<'EOF'
#!/bin/sh
if true; then work; fi > "${S}/log" &
cat $S/log
EOF
# 5 the same leg written into a routine's Markdown, in a fenced zsh block; backgrounded (cat on
#   line 6)
cat > "$TMP/bad/routine.md" <<'EOF'
# Leg N2

```zsh
for b in $branches; do probe "$b"
done &> "$S/out.txt" &
cat "$S/out.txt"
```
EOF
# 6 `exec > target` holds for the REST OF THE SCRIPT, not just one command (coa governance#276
#   c120969 blocking item 1: the plainest self-feed, missed by the first cut): no compound and no
#   backgrounding at all, yet the later `cat` still self-feeds (line 4)
cat > "$TMP/bad/exec-selffeed.sh" <<'EOF'
#!/usr/bin/env bash
exec > p4.txt 2>&1
echo work
cat p4.txt
EOF

echo "redirect-read-check (#276)"
for f in exhibit.sh:5 background.sh:3 inside.sh:2 subshell.sh:2 spelling:3 routine.md:6 exec-selffeed.sh:4; do
  out=$(python3 "$RRC" "$TMP/bad/${f%%:*}" 2>&1); rc=$?
  [ "$rc" = 1 ] && grep -q "^REDIRECT_THEN_CAT  .*${f%%:*}:${f##*:}  cat" <<<"$out" \
    && ok "refused: ${f%%:*}, the cat at line ${f##*:}" || bad "${f%%:*} not refused at line ${f##*:}: rc=$rc $out"
done

# --- known-good (each the bad shape with one property inverted) -----------------------------------
# a MIRROR, order: the read happens BEFORE the compound opens — finished before the write began
cat > "$TMP/good/read-first.sh" <<'EOF'
#!/usr/bin/env bash
cat "$X"
for b in a b; do echo "$b"; done > "$X"
EOF
# b MIRROR, direction: an INPUT redirect, then cat — a read, not a write. Backgrounded, so this
#   fixture also pins the "an input redirect counted as a write" mutant on its own: were `<` ever
#   miscounted as a write target, backgrounding would make the (wrongly recorded) redirect a finding.
cat > "$TMP/good/input.sh" <<'EOF'
#!/usr/bin/env bash
while read -r l; do echo "$l"; done < "$X" &
cat "$X"
EOF
# c the rule's own remedy: work to one path, print a bounded summary from a DIFFERENT path
cat > "$TMP/good/other-path.sh" <<'EOF'
#!/usr/bin/env bash
for b in a b; do probe "$b"; done > "$OUT" 2>&1
grep -c CONFLICT "$OUT" > "$SUMMARY"
cat "$SUMMARY"
EOF
# d the NEIGHBOUR: a SIMPLE command's redirect ends with the command (the interactive shape)
cat > "$TMP/good/simple.sh" <<'EOF'
#!/usr/bin/env bash
probe all > "$X" 2>&1
cat "$X"
EOF
# e MIRROR, backgrounding: the rule's own LEAD EXAMPLE — a FOREGROUND compound, not backgrounded,
#   followed by a cat on a later line. coa governance#276 c120969 blocking item 2: this is exactly
#   what the first cut of the checker got wrong (it flagged any later cat, not only a self-feeding
#   one). Run for real: this script ends with a tiny file and rc 0, same as "simple.sh" above —
#   the compound's redirect also closes when it returns.
cat > "$TMP/good/sequential-foreground.sh" <<'EOF'
#!/usr/bin/env bash
for b in a b; do echo "$b"; done > "$X" 2>&1
echo done; cat "$X"
EOF
# f text that only LOOKS like the shape: quoted, commented, in a heredoc body, stderr-only redirect.
#   The heredoc body is itself the genuinely dangerous interior-cat shape (coa governance#276 c120969
#   "heredoc bodies read as code" mutant: were the body not blanked, THIS would be flagged — a plain
#   redirect-then-cat body would not, under the item-2 fix below, so the body has to be the
#   backgrounding-independent interior case to stay mutant-sensitive).
cat > "$TMP/good/lookalike.sh" <<'EOF'
#!/usr/bin/env bash
echo "for b in a; do x; done > $X; cat $X"
# for b in a; do x; done > "$X"; cat "$X"
cat > "$T" <<'INNER'
{ work; cat "$X"; } >> "$X"
INNER
for b in a; do x; done 2> "$E"
EOF
# g a hazardous shape — a redirected subshell with the cat INSIDE it — written entirely as a `#`
#   comment, never real code. PAREN tokens (unlike the keyword and `cat`/`exec` ones) carry no
#   command-position check, so they are the one shape a disabled comment-mask can actually leak
#   (coa governance#276 c120969 mutant M5).
cat > "$TMP/good/comment-masked.sh" <<'EOF'
#!/usr/bin/env bash
echo work
# ( leftover; cat "$X"; ) > "$X"
EOF
for f in read-first.sh input.sh other-path.sh simple.sh sequential-foreground.sh lookalike.sh comment-masked.sh; do
  out=$(python3 "$RRC" "$TMP/good/$f" 2>&1); rc=$?
  [ "$rc" = 0 ] && grep -q "1 script(s)/block(s), 0 finding" <<<"$out" \
    && ok "allowed: $f (and it WAS read)" || bad "$f refused or unread: rc=$rc $out"
done

python3 "$RRC" "$TMP/empty" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "nothing to scan exits 2, never a clean 0" || bad "empty dir: rc=$rc"

out=$(python3 "$RRC" "$ROOT/bin" "$ROOT/hooks" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "this repository's own bin/ and hooks/ are clean" || bad "own scripts: $out"

# --- mutants: each must flip a case above -----------------------------------------------------------
mutant() {  # $1 label, $2 sed expression, $3 fixture, $4 expected rc under the mutant
  local m="$TMP/rrc.mutant"
  sed "$2" "$RRC" > "$m"
  if cmp -s "$m" "$RRC"; then bad "mutant '$1' did not apply"; return; fi
  python3 "$m" "$3" >/dev/null 2>&1; local rc=$?
  [ "$rc" = "$4" ] && ok "mutant killed: $1" || bad "mutant survived: $1 (rc=$rc)"
}
mutant "no order check (a read before the write is refused)" \
  's/if target not in args or coff <= ostart:/if target not in args:/' "$TMP/good/read-first.sh" 1
mutant "a foreground compound counts as a self-feed (coa #276 blocking item 2 regresses)" \
  's/if coff < cend or bg:/if True:/' "$TMP/good/sequential-foreground.sh" 1
mutant "only reads after the closer count (the in-group self-feed passes)" \
  's/if coff < cend or bg:/if bg:/' "$TMP/bad/inside.sh" 0
mutant "an input redirect counted as a write" \
  's/if op != "<" and fd in/if fd in/' "$TMP/good/input.sh" 1
mutant "heredoc bodies read as code" \
  's/pending.append(m.group(2))/pass/' "$TMP/good/lookalike.sh" 1
mutant "braces not normalised" \
  's/return re.sub(.*$/return w/' "$TMP/bad/spelling" 0
mutant "comments not masked (coa #276 mutant M5)" \
  's/if c == "#" and.*/if False:/' "$TMP/good/comment-masked.sh" 1
mutant "'(' dropped from the compound openers (coa #276 mutant M9: a subshell self-feed passes)" \
  's/("{", "(", "\$(", "((", "\$(("):/("{", "\$(", "((", "\$(("):/' "$TMP/bad/subshell.sh" 0

echo
echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
