#!/usr/bin/env bash
# tests/handoff-layout-gate.test.sh — known-answer tests for hooks/handoff-layout-gate.py.
# The exhibit (a bare one-line `for` loop handed to the human) must be refused; a correct block must pass;
# each rule R1–R7 must fire alone (R5 in its untimed and timed forms); the Stop-hook channel must emit {"decision":"block"} and allow a retry.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/hooks/handoff-layout-gate.py"
TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT
fails=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; fails=$((fails + 1)); }
check() {  # check <name> <want-rc> <want-substring|-> <message-text>
  printf '%s' "$4" > "$TMP/m.md"
  out=$(python3 "$HOOK" --check "$TMP/m.md"); rc=$?
  if [ "$rc" != "$2" ]; then fail "$1 (rc $rc, want $2): $out"; return; fi
  if [ "$3" != "-" ] && ! printf '%s' "$out" | grep -qF -- "$3"; then fail "$1 (missing '$3'): $out"; return; fi
  pass "$1"
}
F='```'

GOOD="## ✅ Done
- rotated nothing yet

## 👤 You
**Rotate the key**
► alice@workstation · 🔑 PROMPTS: alice · password · workstation (sudo)
📝 LOGGED → ~/.local/state/x.log
${F}bash
echo '▶ deploy · #12 B · 2/3 · 11-06 19:20'
sudo ./rotate.sh
echo \"■ deploy · #12 B · 2/3 · done rc=\$?\"
${F}"

EXHIBIT="Run this:
${F}bash
for k in a b c; do printf %s \$k; done
${F}"

check "exhibit (bare for-loop, 2026-10-20) is refused"       1 "R1" "$EXHIBIT"
check "a console fence is a shell block too (refused without layout)" 1 "R1" "Run this:
${F}console
for k in a b; do echo \$k; done
${F}"
check "correct layout passes"                                0 "ok" "$GOOD"

# R7: the clipboard is not a secret channel. clip <name> <want-rc> <want> <one command line>
clip() {
  check "$1" "$2" "$3" "## 👤 You
► alice@workstation · 🔑 PROMPTS: alice · hidden key prompt
📝 LOGGED → no
${F}bash
echo '▶ store · #7 · 1/1 · 12-03 16:24'
$4
echo \"■ store · #7 · 1/1 · done rc=\$?\"
${F}"
}
clip "R7 exhibit (2026-12-03): pbpaste into a secret store stored the copied command" 1 "R7" 'pbpaste | bao kv patch secret/app api_key=- >/dev/null; pbcopy </dev/null'
clip "R7: pbpaste is refused even with no secret word"        1 "R7" 'pbpaste > notes.txt'
clip "R7: xclip -o and wl-paste are clipboard reads too"     1 "R7" 'xclip -selection clipboard -o | wc -c; wl-paste | wc -c'
clip "R7: pbcopy of a token is refused"                        1 "R7" 'vault kv get -field=token secret/app | pbcopy'
clip "R7: silent prompt into the store passes"                0 "ok" 'read -rs "K?key: "; printf %s "$K" | bao kv patch secret/app api_key=-; unset K'
clip "R7: non-secret pbcopy (a URL) passes"                    0 "ok" 'printf %s https://example.org/docs | pbcopy'
# coa send-back c219020 (2026-12-05): each row failed at 517b1bc9
clip "R7: xsel short cluster -bo reads"                        1 "R7" 'xsel -bo > x'
clip "R7: xsel short cluster -ob reads"                        1 "R7" 'xsel -ob > x'
clip "R7: xclip -out reads"                                    1 "R7" 'xclip -selection clipboard -out > x'
clip "R7: osascript the clipboard reads"                       1 "R7" "osascript -e 'the clipboard' > x"
clip "R7: gcb (Get-Clipboard alias) reads"                     1 "R7" 'powershell -c gcb > x'
clip "R7: pb''paste quoting still reads"                       1 "R7" "pb''paste > x"
clip "R7: pb\\paste quoting still reads"                       1 "R7" 'pb\paste > x'
clip "R7: quoted pb''copy of a token is refused"               1 "R7" "vault kv get -field=token secret/app | pb''copy"
clip "R7: ssh private key file to the clipboard is refused"    1 "R7" 'cat ~/.ssh/id_ed25519 | pbcopy'
clip "R7: credentials file to the clipboard is refused"        1 "R7" 'cat ~/.docker/credentials.json | pbcopy'
clip "R7: the word 'pass' in a comment is not a secret store"  0 "ok" 'printf %s https://example.org/x | pbcopy  # pass this on'
# cisa send-back c219260 (2026-12-05): a write passes only from a literal; each refuse row passed at 6f055323
SILENT='read -rs "K?key: "; printf %s "$K" | pbcopy'
clip "R7: silent prompt copied to the clipboard is refused"    1 "R7" "$SILENT"
clip "R7: a dotenv file to the clipboard is refused"           1 "R7" 'cat app/.env.local | pbcopy'
clip "R7: .netrc to the clipboard is refused"                  1 "R7" 'cat ~/.netrc | pbcopy'
clip "R7: .pgpass to the clipboard is refused"                 1 "R7" 'cat ~/.pgpass | pbcopy'
clip "R7: echo is not the one allowed write form"             1 "R7" "echo -n 'https://example.org/a' | pbcopy"
clip "R7: a literal with a \$(…) inside double quotes is refused" 1 "R7" 'printf %s "https://x.org/$(whoami)" | pbcopy'
# mutant: bring back word-based write detection; the silent-prompt row must catch it by name
sed 's/return bool(LITERAL_COPY.match(line))/return not re.search(r"token|passw|secret|api[_-]?key|credential", line, re.I)/' "$HOOK" > "$TMP/mutant.py"
if grep -q 'LITERAL_COPY.match(line)' "$TMP/mutant.py"; then fail "R7 mutant: sed anchor not found, mutant not built"
else
  printf '%s' "## 👤 You
► alice@workstation · 🔑 PROMPTS: alice · hidden key prompt
📝 LOGGED → no
${F}bash
echo '▶ store · #7 · 1/1 · 12-03 16:24'
$SILENT
echo \"■ store · #7 · 1/1 · done rc=\$?\"
${F}" > "$TMP/mut.md"
  if python3 "$TMP/mutant.py" --check "$TMP/mut.md" >/dev/null; then pass "R7 mutant (word list) is caught by the silent-prompt row"
  else fail "R7 mutant (word list) still refuses the silent-prompt row: the KAT does not distinguish it"; fi
fi
# cisa send-back c219305 (2026-12-05): only option words after the copy command; `clip <` is a write. Each refuse row passed at fe7e4b20
XFILE='printf %s x | xclip -selection clipboard ~/.netrc'
clip "R7: xclip copying a file argument is refused"            1 "R7" "$XFILE"
clip "R7: echo into xclip with a file argument is refused"     1 "R7" 'echo x | xclip -selection clipboard ~/.netrc'
clip "R7: xclip -sel c -i with a file argument is refused"     1 "R7" 'echo x | xclip -sel c -i ~/.pgpass'
clip "R7: clip < file is refused"                              1 "R7" 'clip < ~/.netrc'
clip "R7: clip.exe < file is refused"                          1 "R7" 'clip.exe < secrets.txt'
clip "R7: Set-Clipboard -Path file is refused"                 1 "R7" 'echo x | Set-Clipboard -Path ~/.netrc'
clip "R7: literal into xclip -selection clipboard passes"      0 "ok" "printf %s 'https://x.org/a' | xclip -selection clipboard"
# coa comment 219380 (2026-12-05): judge logical lines, one copy-command list (scb). Each refuse row passed at fe7e4b20
clip "R7: a continuation that swaps the pipe for a redirect is refused" 1 "R7" "printf %s 'x' | pbcopy \\
< ~/.netrc"
clip "R7: scb (Set-Clipboard alias) is a write"                1 "R7" "powershell -c 'gc \$HOME/.netrc | scb'"
clip "R7: a continuation before the copy command still passes" 0 "ok" "printf %s 'https://x.org/a' \\
  | pbcopy"
# cisa (2026-12-05, on f2551ace): the shell DELETES backslash-newline, so a command name split across it is still the command
SPLITW="cat ~/.netrc | pb\\
copy"
clip "R7: pb\\<newline>copy is still a clipboard write"           1 "R7" "$SPLITW"
clip "R7: pb\\<newline>paste is still a clipboard read"           1 "R7" "pb\\
paste > x"
# mutant: join continuations with a space; the split-name row must catch it
sed 's/CONTINUATION.sub("", body)/CONTINUATION.sub(" ", body)/' "$HOOK" > "$TMP/mutant3.py"
if ! grep -q 'CONTINUATION.sub(" ", body)' "$TMP/mutant3.py"; then fail "R7 mutant (space join): anchor not found, mutant not built"
else
  printf '%s' "## 👤 You
► alice@workstation · 🔑 PROMPTS: alice · hidden key prompt
📝 LOGGED → no
${F}bash
echo '▶ store · #7 · 1/1 · 12-03 16:24'
$SPLITW
echo \"■ store · #7 · 1/1 · done rc=\$?\"
${F}" > "$TMP/mut3.md"
  if python3 "$TMP/mutant3.py" --check "$TMP/mut3.md" >/dev/null; then pass "R7 mutant (space join) is caught by the split-name row"
  else fail "R7 mutant (space join) still refuses the split-name row: the KAT does not distinguish it"; fi
fi
# mutant: allow any arguments after the copy command again; the xclip file-argument row must catch it
python3 - "$HOOK" "$TMP/mutant2.py" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
m = re.sub(r'^CLIP_ARGS = .*$', lambda _: 'CLIP_ARGS = r"[^|;&<>$`\\n]*"', s, count=1, flags=re.M)
open(sys.argv[2], "w").write(m if m != s else "")
PY
if [ ! -s "$TMP/mutant2.py" ]; then fail "R7 mutant (any args): CLIP_ARGS anchor not found, mutant not built"
else
  printf '%s' "## 👤 You
► alice@workstation · 🔑 PROMPTS: alice · hidden key prompt
📝 LOGGED → no
${F}bash
echo '▶ store · #7 · 1/1 · 12-03 16:24'
$XFILE
echo \"■ store · #7 · 1/1 · done rc=\$?\"
${F}" > "$TMP/mut2.md"
  if python3 "$TMP/mutant2.py" --check "$TMP/mut2.md" >/dev/null; then pass "R7 mutant (any args) is caught by the xclip file-argument row"
  else fail "R7 mutant (any args) still refuses the xclip file-argument row: the KAT does not distinguish it"; fi
fi
check "no shell block at all: nothing to check"              0 "ok" "## Notes
plain text, and a ${F}python
print(1)
${F} block that is not shell"
check "R1 fires alone (no ► host line)"                      1 "R1" "$(printf '%s' "$GOOD" | sed '/►/d')"
check "R2 fires alone (sudo, no 🔑 PROMPTS)"                 1 "R2" "$(printf '%s' "$GOOD" | sed 's/ · 🔑 PROMPTS: alice · password · workstation (sudo)//')"
check "R3 fires: no 👤 You section"                          1 "R3" "$(printf '%s' "$GOOD" | sed 's/## 👤 You/## Steps/')"
check "R3 fires: 👤 You not last"                            1 "must be the LAST" "$GOOD
## ⏭️ Later
- something"
check "R4 fires alone (no LOGGED marker)"                    1 "R4" "$(printf '%s' "$GOOD" | sed '/LOGGED/d')"
check "🚫 NOT LOGGED satisfies R4"                           0 "ok" "$(printf '%s' "$GOOD" | sed 's/📝 LOGGED → ~\/.local\/state\/x.log/🚫 NOT LOGGED (no output)/')"

# R5 (the human, 2026-11-06): the shell itself shows which agent, card, step and request time a block is,
# and that it finished. Each mutation of GOOD's banner must fire R5 alone.
check "R5 fires: no banner line"                             1 "must open with" "$(printf '%s' "$GOOD" | sed "/^echo '▶/d")"
check "R5 fires: no end line"                                1 "must close with" "$(printf '%s' "$GOOD" | sed '/^echo "■/d')"
check "R5 fires: end label differs from the banner"          1 "does not repeat" "$(printf '%s' "$GOOD" | sed 's/■ deploy · #12 B · 2\/3/■ deploy · #12 A · 2\/3/')"
check "R5 fires: step beyond total"                          1 "out of range" "$(printf '%s' "$GOOD" | sed 's/2\/3/4\/3/g')"
check "R5 fires: banner without a time"                      1 "must open with" "$(printf '%s' "$GOOD" | sed 's/ · 11-06 19:20//')"
check "R5: a banner in double quotes is accepted too"        0 "ok" "$(printf '%s' "$GOOD" | sed "s/^echo '▶ \(.*\)'\$/echo \"▶ \1\"/")"

# R5 label injection (cisa SEND-BACK, #395): the label is echoed in the human's shell and the END line is
# double-quoted, so a card taken from a ticket title must not be able to carry an expansion or a quote.
# The payloads are read by python from a QUOTED heredoc: bash never expands them here.
inject() {  # inject <banner|end> <payload>: GOOD with the payload appended to the card label on one line
  python3 - "$GOOD" "$1" "$2" <<'PY'
import sys
good, where, p = sys.argv[1:]
mark = "echo '▶ deploy · #12 B" if where == "banner" else 'echo "■ deploy · #12 B'
print(good.replace(mark, mark + p, 1), end="")
PY
}
while IFS= read -r payload; do
  [ -n "$payload" ] || continue
  check "R5 refuses banner label carrying: $payload" 1 "must open with" "$(inject banner "$payload")"
  check "R5 refuses end label carrying: $payload"    1 "must close with" "$(inject end "$payload")"
done <<'PAYLOADS'
$(id)
`id`
${HOME}
;id
'
"
\
PAYLOADS

# R5 TIMED form (the human, 2026-11-09, governance#403): the shell records when the block actually ran, how long
# it took, and the agent's estimate. Lines are built from QUOTED heredocs so bash never expands them here.
TB=$(cat <<'L'
T0=$(date +%s); echo "▶ deploy · #12 B · 2/3 · asked 11-09 07:10 · est ~2m · start $(date '+%H:%M:%S')"
L
)
TE=$(cat <<'L'
rc=$?; echo "■ deploy · #12 B · 2/3 · done rc=$rc · end $(date '+%H:%M:%S') · took $(( $(date +%s) - T0 ))s"
L
)
# The mutant coa named: a `date` runs before `$?` is read, so the end line reports date's rc, not the block's.
TE_MUT=$(cat <<'L'
echo "■ deploy · #12 B · 2/3 · end $(date '+%H:%M:%S') · done rc=$? · took $(( $(date +%s) - T0 ))s"
L
)
timed() {  # timed <banner> <end>: GOOD with its banner and end lines replaced
  python3 - "$GOOD" "$1" "$2" <<'PY2'
import sys
good, b, e = sys.argv[1:]
out = []
for l in good.split("\n"):
    out.append(b if l.startswith("echo '▶") else e if l.startswith('echo "■') else l)
print("\n".join(out), end="")
PY2
}
GOOD_TIMED=$(timed "$TB" "$TE")
check "R5 timed: banner + end pass"                             0 "ok" "$GOOD_TIMED"
check "R5 timed: rc read after a date (the mutant) is refused"  1 "must close with" "$(timed "$TB" "$TE_MUT")"
check "R5 timed: timed banner with an untimed end is refused"   1 "rc=\$? FIRST" "$(timed "$TB" 'echo "■ deploy · #12 B · 2/3 · done rc=$?"')"
check "R5 timed: untimed banner with a timed end is refused"    1 "must close with" "$(timed "echo '▶ deploy · #12 B · 2/3 · 11-06 19:20'" "$TE")"
check "R5 timed: banner without an estimate is refused"         1 "must open with" "$(timed "${TB/ · est ~2m/}" "$TE")"
check "R5 timed: banner without the start clock is refused"     1 "must open with" "$(timed "${TB/ · start \$(date \'+%H:%M:%S\')/}" "$TE")"
check "R5 timed: end without took is refused"                   1 "must close with" "$(timed "$TB" "${TE/ · took*s\"/\"}")"
check "R5 timed: end label differs from the banner"             1 "does not repeat" "$(timed "$TB" "${TE/\#12 B/#12 A}")"
check "R5 timed: step beyond total"                             1 "out of range" "$(timed "${TB/2\/3/4\/3}" "${TE/2\/3/4\/3}")"
check "R5 timed: any other expansion in the banner is refused"  1 "must open with" "$(timed "${TB/est ~2m/est ~2m \$(id)}" "$TE")"
check "R5 timed: any other expansion in the end is refused"     1 "must close with" "$(timed "$TB" "${TE/done rc=\$rc/done rc=\$rc \$(id)}")"

# Execution: the canonical pair, run around a failing command, must report THAT command's status; the mutant
# must not (this is why the gate insists on `rc=$?` first). Run in every shell a human may paste into.
for sh in bash zsh; do
  command -v "$sh" >/dev/null || { pass "R5 timed exec: $sh not installed, skipped"; continue; }
  out=$(printf '%s\n%s\n%s\n' "$TB" "(exit 3)" "$TE" | "$sh" 2>&1)
  if printf '%s' "$out" | grep -qE '■ deploy · #12 B · 2/3 · done rc=3 · end [0-9]{2}:[0-9]{2}:[0-9]{2} · took [0-9]+s$' \
     && printf '%s' "$out" | grep -qE '^▶ deploy · #12 B · 2/3 · asked 11-09 07:10 · est ~2m · start [0-9]{2}:[0-9]{2}:[0-9]{2}$'; then
    pass "R5 timed exec ($sh): end line reports the failing command's rc=3, start/end/took filled"
  else fail "R5 timed exec ($sh): $out"; fi
  out=$(printf '%s\n%s\n%s\n' "$TB" "(exit 3)" "$TE_MUT" | "$sh" 2>&1)
  if printf '%s' "$out" | grep -q 'done rc=0'; then pass "R5 timed exec ($sh): the mutant loses rc=3 (reports 0)"
  else fail "R5 timed exec ($sh): mutant kept the rc, so the test cannot tell them apart: $out"; fi
done

# The header-table form (requested by the human, 2026-10-25): a two-row table directly above the fence,
# in place of the `► user@host · 🔑 PROMPTS · 📝 LOGGED` line.
GOOD_TABLE="## 👤 You
**Rotate the key**
| 🖥️ workstation | 👤 alice | 📝 ~/.local/state/x.log |
| --- | --- | --- |
| 🔑 alice · password · workstation (sudo) | | |
${F}bash
echo '▶ deploy · #12 B · 2/3 · 11-06 19:20'
sudo ./rotate.sh
echo \"■ deploy · #12 B · 2/3 · done rc=\$?\"
${F}"

check "header table alone (no ► line) satisfies R1/R2/R4"    0 "ok" "$GOOD_TABLE"
check "fence with NEITHER the ► line nor a table fails"      1 "R1" "## 👤 You
Run this:
${F}bash
echo '▶ deploy · #12 B · 2/3 · 11-06 19:20'
sudo ./rotate.sh
echo \"■ deploy · #12 B · 2/3 · done rc=\$?\"
${F}"
check "table missing its 🔑 row fails R2 when the block prompts" 1 "R2" "## 👤 You
| 🖥️ workstation | 👤 alice | 📝 no |
| --- | --- | --- |
${F}bash
echo '▶ deploy · #12 B · 2/3 · 11-06 19:20'
sudo ./rotate.sh
echo \"■ deploy · #12 B · 2/3 · done rc=\$?\"
${F}"
check "table's 🔑 row says 'none' but the block prompts: R2 fires" 1 "R2" "$(printf '%s' "$GOOD_TABLE" | sed 's/🔑 alice · password · workstation (sudo)/🔑 none/')"
check "table with 📝 cell 'no' still satisfies R4 (states the answer, need not BE logged)" 0 "ok" "$(printf '%s' "$GOOD_TABLE" | sed 's/📝 ~\/.local\/state\/x.log/📝 no/')"

# The 2-cell header table (requested by the human, same day): user and machine merged into one cell.
GOOD_TABLE2="## 👤 You
**Rotate the key**
| 👤 alice@workstation | 📝 ~/.local/state/x.log |
| --- | --- |
| 🔑 alice · password · workstation (sudo) | |
${F}bash
echo '▶ deploy · #12 B · 2/3 · 11-06 19:20'
sudo ./rotate.sh
echo \"■ deploy · #12 B · 2/3 · done rc=\$?\"
${F}"

check "2-cell table (user@machine merged) satisfies R1/R2/R4"  0 "ok" "$GOOD_TABLE2"
check "2-cell table missing its 🔑 row fails R2 when the block prompts" 1 "R2" "## 👤 You
| 👤 alice@workstation | 📝 no |
| --- | --- |
${F}bash
echo '▶ deploy · #12 B · 2/3 · 11-06 19:20'
sudo ./rotate.sh
echo \"■ deploy · #12 B · 2/3 · done rc=\$?\"
${F}"
check "2-cell table's 🔑 row says 'none' but the block prompts: R2 fires" 1 "R2" "$(printf '%s' "$GOOD_TABLE2" | sed 's/🔑 alice · password · workstation (sudo)/🔑 none/')"
check "2-cell table's identity cell with no '@' (not user@machine) fails R1" 1 "R1" "$(printf '%s' "$GOOD_TABLE2" | sed 's/👤 alice@workstation/👤 alice/')"

# The one-row header (the current form, 2026-10-27): three cells, emoji labels, no keywords.
GOOD_ONEROW="## 👤 You
**Rotate the key**
| 👤 alice@workstation | 🔑 alice · password · workstation (sudo) | 📝 ~/.local/state/x.log |
|---|---|---|
${F}bash
echo '▶ deploy · #12 B · 2/3 · 11-06 19:20'
sudo ./rotate.sh
echo \"■ deploy · #12 B · 2/3 · done rc=\$?\"
${F}"

check "one-row header satisfies R1/R2/R4"                      0 "ok" "$GOOD_ONEROW"
check "one-row header with 📝 'not logged' satisfies R4"      0 "ok" "$(printf '%s' "$GOOD_ONEROW" | sed 's/📝 ~\/.local\/state\/x.log/📝 not logged/')"
check "one-row header with an empty 🔑 cell fails R2 when the block prompts" 1 "R2" "$(printf '%s' "$GOOD_ONEROW" | sed 's/🔑 alice · password · workstation (sudo)/🔑 /')"
check "one-row header with 🔑 'none' fails R2 when the block prompts" 1 "R2" "$(printf '%s' "$GOOD_ONEROW" | sed 's/🔑 alice · password · workstation (sudo)/🔑 none/')"
check "one-row header with 🔑 'none' passes when the block does not prompt" 0 "ok" "$(printf '%s' "$GOOD_ONEROW" | sed 's/🔑 alice · password · workstation (sudo)/🔑 none/; s/sudo .\/rotate.sh/.\/rotate.sh/')"
check "one-row header missing its 👤 cell fails R1"            1 "R1" "$(printf '%s' "$GOOD_ONEROW" | sed 's/| 👤 alice@workstation | 🔑/| 🔑/; s/^|---|---|---|$/|---|---|/')"
check "one-row header whose 👤 cell has no '@' fails R1"       1 "R1" "$(printf '%s' "$GOOD_ONEROW" | sed 's/👤 alice@workstation/👤 alice/')"
check "one-row header with an empty 📝 cell fails R4"          1 "R4" "$(printf '%s' "$GOOD_ONEROW" | sed 's/📝 ~\/.local\/state\/x.log/📝 /')"
check "one-row header plus a ► line restating it fails R6"     1 "R6" "$(printf '%s' "$GOOD_ONEROW" | sed 's/^\*\*Rotate the key\*\*$/► alice@workstation/')"
check "older 2-cell table plus a ► line also fails R6"         1 "R6" "$(printf '%s' "$GOOD_TABLE2" | sed 's/^\*\*Rotate the key\*\*$/► alice@workstation/')"
# governance#457: R6 catches every arrow a writer uses to restate the header; R2 treats placeholders as empty.
check "one-row header plus a ▶ line restating it fails R6"     1 "R6" "$(printf '%s' "$GOOD_ONEROW" | sed 's/^\*\*Rotate the key\*\*$/▶ alice@workstation/')"
check "one-row header plus a ➤ line restating it fails R6"     1 "R6" "$(printf '%s' "$GOOD_ONEROW" | sed 's/^\*\*Rotate the key\*\*$/➤ alice@workstation/')"
for arrow in '▶️' '►️' '→' '👉'; do
  check "one-row header plus a '$arrow' line restating it fails R6" 1 "R6" "$(printf '%s' "$GOOD_ONEROW" | sed "s|^\*\*Rotate the key\*\*\$|$arrow alice@workstation|")"
done
check "one-row header under a bold line naming user@host still passes" 0 "ok" "$(printf '%s' "$GOOD_ONEROW" | sed 's/^\*\*Rotate the key\*\*$/**Rotate the key on alice@workstation**/')"
check "a lone ▶ user@host line (no table) still fails R1"      1 "R1" "$(printf '%s' "$GOOD" | sed 's/^► alice@workstation/▶ alice@workstation/')"
for ph in '—' '-' 'n/a' 'N/A' 'none.' 'None' '(none)' 'no prompt' 'no prompts needed' 'None needed' '-none-' 'N / A' 'none — no sudo' 'no password' 'nope' '(n/a)'; do
  check "one-row header with 🔑 '$ph' fails R2 when the block prompts" 1 "R2" "$(printf '%s' "$GOOD_ONEROW" | sed "s|🔑 alice · password · workstation (sudo)|🔑 $ph|")"
done
check "one-row header with 🔑 'n/a' passes when the block does not prompt" 0 "ok" "$(printf '%s' "$GOOD_ONEROW" | sed 's/🔑 alice · password · workstation (sudo)/🔑 n\/a/; s/sudo .\/rotate.sh/.\/rotate.sh/')"
check "a 🔑 cell that names a prompt containing 'none' still passes" 0 "ok" "$(printf '%s' "$GOOD_ONEROW" | sed 's/🔑 alice · password · workstation (sudo)/🔑 alice · password (none cached) · workstation (sudo)/')"
check "a 🔑 cell whose owner is 'nora' still passes"         0 "ok" "$(printf '%s' "$GOOD_ONEROW" | sed 's/🔑 alice · password · workstation (sudo)/🔑 nora · sudo · workstation/')"
check "a 🔑 cell whose owner is 'notary' still passes"       0 "ok" "$(printf '%s' "$GOOD_ONEROW" | sed 's/🔑 alice · password · workstation (sudo)/🔑 notary · sudo · workstation/')"

# Stop-hook channel: a transcript whose last assistant text is the exhibit
mk() { python3 - "$1" "$2" <<'PY'
import json,sys
open(sys.argv[1],"w").write(json.dumps({"type":"user","message":{"content":"hi"}})+"\n"+
  json.dumps({"type":"assistant","message":{"content":[{"type":"text","text":sys.argv[2]}]}})+"\n")
PY
}
mk "$TMP/t.jsonl" "$EXHIBIT"
out=$(printf '{"transcript_path":"%s","stop_hook_active":false}' "$TMP/t.jsonl" | GOVERNANCE_DENY_LOG="$TMP/deny.jsonl" python3 "$HOOK"); rc=$?
if [ $rc = 0 ] && printf '%s' "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if d["decision"]=="block" and "R1" in d["reason"] else 1)'; then pass "Stop channel: exhibit -> decision block with reason"; else fail "Stop channel block: rc=$rc out=$out"; fi
out=$(printf '{"transcript_path":"%s","stop_hook_active":true}' "$TMP/t.jsonl" | GOVERNANCE_DENY_LOG="$TMP/deny.jsonl" python3 "$HOOK"); rc=$?
if [ $rc = 0 ] && [ -z "$out" ]; then pass "Stop channel: retry (stop_hook_active) is allowed, never loops"; else fail "retry: rc=$rc out=$out"; fi
if [ -s "$TMP/deny.jsonl" ] && ! grep -q 'printf %s' "$TMP/deny.jsonl"; then pass "refusal recorded in the deny trail, without the message text"; else fail "deny trail missing or leaks text"; fi
mk "$TMP/g.jsonl" "$GOOD"
out=$(printf '{"transcript_path":"%s","stop_hook_active":false}' "$TMP/g.jsonl" | python3 "$HOOK"); rc=$?
if [ $rc = 0 ] && [ -z "$out" ]; then pass "Stop channel: correct layout -> no block"; else fail "good on Stop channel: rc=$rc out=$out"; fi
out=$(printf 'not json' | python3 "$HOOK"); rc=$?
if [ $rc = 0 ] && [ -z "$out" ]; then pass "malformed event never blocks"; else fail "malformed: rc=$rc out=$out"; fi

echo "handoff-layout-gate: $fails failure(s)"
exit $((fails > 0))
