#!/usr/bin/env bash
# secret-read-gate.test.sh — bash-safety-gate's secret-file check, matched per SUB-COMMAND.
#
# The check ran one regex over the whole command, so `.*` spanned `&&`, `;` and `|`: a reader verb in
# one command and a name merely CONTAINING ".env" in another (`grep -q x a.json && cp
# sample.environment.ts b`) was blocked, several times a session in one lane. An over-broad floor gate
# is one the next person deletes. The fix narrows the MATCH UNIT; a later one gave the name a RIGHT
# BOUNDARY (`.environment` is not `.env`) and removes heredoc BODIES given to cat/tee (prose naming the
# file reads nothing). This suite proves both halves on the channel the harness uses (PreToolUse JSON on
# stdin): every real read stays BLOCKED, including every way a removed body could hide one, and the
# false positives are ALLOWED.
#
# ⚠️ Most rows below are ways a naive split would WIDEN the gate. Each was either found by probing or
# is the obvious next attempt: a separator inside quotes, inside `$(…)`/backticks/subshells/groups,
# escaped, or a quoted NEWLINE (which posix-mode tokenising returns as a bare separator — the first
# version of this fix allowed `grep ";" .env` for exactly that reason, and this suite caught it).
#
# ⚠️ And it closes a hole the OLD gate had: `grep -E` matched line by line, so a newline between the
# reader and the file name — `cat "<newline>" .env`, or a backslash-continued line — hid the read.
#
# Run under three PATHs: the host's, one without jq (python3 parser), one without python3 (jq only).
# Without python3 the per-sub-command check cannot run, so the gate must FAIL CLOSED: the false
# positives stay blocked there, and that is asserted, not assumed.

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="$ROOT/hooks/bash-safety-gate.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export GOVERNANCE_DENY_LOG="$TMP/deny.jsonl"   # the gates now write a deny trail: never the real one
pass=0; fail=0
ok()   { echo "  ✅ $1"; pass=$((pass+1)); }
bad()  { echo "  ❌ $1"; fail=$((fail+1)); }

# shim_path <label> <tool>...: a PATH of exec wrappers without the named tools (tests/lib/shim-path.sh).
. "$ROOT/tests/lib/shim-path.sh"

# The cases live in python so a command can hold a literal newline, quote or backslash exactly as the
# harness would deliver it. Columns: expectation · command. E is the secret-file shape.
python3 - "$TMP/cases.jsonl" <<'PY'
import json, sys
E = "." + "env"
BLOCK, ALLOW, FP = "BLOCK", "ALLOW", "FP"   # FP: ALLOW with python3, BLOCK (fail closed) without
cases = [
    # real reads — must stay blocked
    (BLOCK, f"grep KEY {E}"), (BLOCK, f"cat {E} | head"), (BLOCK, f"head {E} && echo ok"),
    (BLOCK, f"tail -n 5 {E}.local"), (BLOCK, f"cd app && grep -r KEY {E}.production"),
    (BLOCK, f"rg TOKEN {E}"), (BLOCK, f"less {E}"), (BLOCK, f"echo start; head -3 {E}"),
    (BLOCK, f"true || cat {E}"), (BLOCK, f"grep KEY < {E}"), (BLOCK, f"grep KEY $(echo {E})"),
    (BLOCK, f"grep KEY {E} &"), (BLOCK, f"ls |& grep KEY {E}"),
    # a separator INSIDE quotes is part of a word
    (BLOCK, f'grep "a && b" {E}'), (BLOCK, f"grep 'x; y' {E}"), (BLOCK, f'grep ";" {E}'),
    (BLOCK, f'grep "&&" {E}'), (BLOCK, f"grep '|' {E}"), (BLOCK, f"grep $';' {E}"),
    # nesting and escaping — the tokeniser cannot see into these, so they must fail closed
    (BLOCK, f"head $(echo x; echo {E})"), (BLOCK, f"head `echo x; echo {E}`"),
    (BLOCK, f"(echo x; head -3 {E})"), (BLOCK, "{ head -1; } < " + E),
    (BLOCK, "find . -exec head -1 {} \\; -name '*" + E + "'"), (BLOCK, f"head -1 <(cat {E})"),
    (BLOCK, f'grep "unbalanced {E}'),
    # newlines: a QUOTED one is inside a word; a backslash-newline continues ONE command
    (BLOCK, f'grep "KEY\n" {E}'), (BLOCK, f'cat "\n" {E}'), (BLOCK, f"echo hi\ncat {E}"),
    (BLOCK, f"head -2 \\\n  {E}"),
    # cross-sub-command false positives: a reader in one command, a secret-shaped NAME in another that
    # does not read it. These still match the whole-string pattern, so they need the per-sub-command check.
    (FP, f"git worktree add ../wt && grep -q foo package.json && cp {E}.example {E}.local"),
    (FP, f"head -5 README.md && ls -la {E}.example"),
    (FP, f"tail -1 log.txt; test -f {E}"),
    (FP, f"head -5 README.md\ncp {E}.example {E}"),
    # RIGHT BOUNDARY: the name still matches with a non-letter after it, `rc`, or the end ...
    (BLOCK, f"cat {E}"), (BLOCK, f"head -1 app/{E}rc"), (BLOCK, f'cat "$D/{E}"'),
    (BLOCK, f"tail {E}_x"), (BLOCK, f"more {E}2"), (BLOCK, f"grep KEY {E}-staging"),
    # ... and a longer word that merely STARTS with the letters is not the file. The whole-string pattern
    # no longer matches, so these are allowed on every leg, python3 or not.
    (ALLOW, "git worktree add ../wt && grep -q foo package.json && cp src/sample.environment.ts src/environment.ts"),
    (ALLOW, "head -5 README.md && ls src/sample.environment.ts"),
    (ALLOW, "tail -1 log.txt; cp sample.environment.ts environment.ts"),
    (ALLOW, "grep -c x a.txt | wc -l && test -f src/sample.environment.ts"),
    (ALLOW, f"grep -n properties{E}ironment config.py"), (ALLOW, f"cat src/sample{E}ironment.ts"),
    (ALLOW, f"head -3 proxy/{E}oy"),
    # A heredoc BODY given to cat/tee is data. Removing it needs python3, so these fail closed without it.
    # The first is the shape that lost a hand-off: prose with an apostrophe and a parenthesis.
    (FP, "cat <<EOF > notes.md\nremember the " + E + " file\nEOF"),
    (FP, "cat >> notes.md <<'EOF'\nthe checkout's " + E + " file is absent (see the log)\nEOF"),
    (FP, "cd notes && tee -a handoff.md <<'EOF'\nthen cat the " + E + " to check `x`\nEOF"),
    (FP, 'cat > f <<"EOF"\nquoted with "double" delimiter, ' + E + " (named)\nEOF"),
    (FP, "cat > f <<EOF\nunquoted, no substitution: grep KEY " + E + " (prose)\nEOF"),
    (FP, "cat <<-'EOF' > f\n\tindented " + E + " (prose)\n\tEOF"),
    # ... and every way removing a body could OPEN a read stays blocked
    (BLOCK, "cat > f <<EOF\n$(cat " + E + ")\nEOF"),        # unquoted: $( ) runs while the body is built
    (BLOCK, "cat > f <<EOF\n`head " + E + "`\nEOF"),        # unquoted: so does a backtick
    (BLOCK, "bash <<'EOF'\ncat " + E + "\nEOF"),             # an interpreter EXECUTES its body
    (BLOCK, "sh -s <<'EOF'\nhead -3 " + E + "\nEOF"),
    (BLOCK, "cat " + E + " - > out <<'EOF'\nx\nEOF"),        # the reader is on the command line
    (BLOCK, "cat > f <<'EOF'\nx\nEOF\ncat " + E),             # a read AFTER the heredoc
    (BLOCK, "cat > f <<'EOF'\ncat " + E),                     # unterminated: nothing is removed
    (BLOCK, "cat > f <<'EOF'\nx\nEOF2\ncat " + E),            # the terminator must match exactly
    (BLOCK, "cat <<'A' <<'B'\n" + E + "\nA\ncat " + E + "\nB"),  # two heredocs on a line: nothing removed
    # controls
    (ALLOW, "ls -la"), (ALLOW, "git status"),
]
# Rows the mutants at the end of this file name by key, so a mutant and its row cannot drift apart.
P, M = "process" + E, "import.meta" + E
keyed = {
    # #349 A: a parenthesis or backtick inside SINGLE quotes is text, not nesting
    "sq-paren": (FP, "python3 view.py a.jsonl '(^|x)|grep -r '\npython3 view.py b.jsonl '\\" + E + "|environment'"),
    "sq-paren-id": (FP, "python3 -I view.py x-a66c1/y-ae7.jsonl 24 '(^|x)|grep -r ' 40\npython3 view.py b.jsonl '\\" + E + "'"),
    "sq-paren-and": (FP, f"grep -E '(a|b)' f.txt && ls -la {E}.example"),
    "sq-backtick": (FP, f"grep '`x`' notes.md; test -f {E}"),
    "sq-midword": (FP, f"grep --include='(a;b)' x f.txt; test -f {E}"),
    "sq-stripped-heredoc": (FP, "cat > v.py <<'EOF'\nprint(1)\nEOF\npython3 v.py '(x)|grep -r '\npython3 v.py '" + E + "'"),
    # ... and what must stay refused
    "sub-paren": (BLOCK, f"(cat {E})"), "sub-process": (BLOCK, f"cat <(cat {E})"),
    "dq-subst": (BLOCK, f'head "$(echo x; echo {E})"'), "dq-backtick": (BLOCK, f'head "`echo x; echo {E}`"'),
    "dq-later-name": (BLOCK, f'head "$(cat fifo)" & echo {E} > fifo'),   # the name arrives from a later command
    "sh-c": (BLOCK, f"bash -c '(cat {E})'"),
    "sq-same-command": (BLOCK, f"grep -E '(KEY|TOKEN)' {E}"),
    "sq-midword-read": (BLOCK, f"grep --exclude='(a)x;b' KEY {E}"),
    "dq-midword-read": (BLOCK, f"""grep --exclude="a;b" '(KEY)' {E}"""),
    "built-eval": (BLOCK, f"X='head $(echo'; Y=' {E})'; eval \"$X$Y\""),
    "built-bash": (BLOCK, f"X='head $(echo'; Y=' {E})'; bash -c \"$X$Y\""),
    "built-bash-split": (BLOCK, f"X='head $(echo'; Y=' {E})'; b'a's\"h\" -c \"$X$Y\""),
    "built-zsh": (BLOCK, f"X='head $(echo'; Y=' {E})'; /bin/zsh -lc \"$X$Y\""),
    "built-ssh": (BLOCK, f"X='head $(echo'; Y=' {E})'; ssh h \"$X$Y\""),
    "built-xargs": (BLOCK, f"X='head $(echo '; xargs $X <<< '{E})'"),
    "built-python": (BLOCK, f"X='head $(echo'; Y=' {E})'; python3 -W ignore -c \"$Z\" \"$X$Y\""),
    "loop-redirect": (BLOCK, f"while read -r l; do echo \"$l\" | grep -E '(KEY|TOK)'; done < {E}"),
    "quote-in-dq": (BLOCK, f"""echo "it's"; head $(echo x; echo {E}); echo "it's" """),
    "quote-escaped": (BLOCK, f"echo \\'; head $(echo x; echo {E}); echo \\'"),
    "quote-dollar": (BLOCK, f"echo $'a\\''; head $(echo x; echo {E}); echo ' '"),
    "quote-comment": (BLOCK, f"echo a # don't\nhead $(echo x; echo {E}) # don't"),
    "quote-heredoc": (BLOCK, f"python3 - <<'EOF'\nit's\nEOF\nhead $(echo x; echo {E})\necho ' '"),
    "quote-open": (BLOCK, f"grep '(a' f; head '(x {E}"),
    # #349 B: the language idioms, as whole tokens. The bare-word forms are a search PATTERN only.
    "idiom-rg": (FP, f"rg {P} src/"), "idiom-grep-r": (FP, f"grep -r {P} ."),
    "idiom-grep-quoted": (FP, f"grep -rnE 'process\\{E}|import\\.meta\\{E}' src"),
    "idiom-grep-name": (FP, f"grep -rn '{P}.FOO' src"),
    "idiom-node": (FP, f"head -5 a.md && node -e 'console.log({P}.FOO)'"),
    "idiom-only": (FP, f"grep -q x a.js && echo 'base: {P}.CHROME_BIN,' > k.js"),
    "idiom-meta": (FP, f"head -3 a.ts; node -e 'f({M}.BASE_URL)'"),
    "idiom-node-alone": (ALLOW, f"node -e 'console.log({P}.FOO)'"),
    "idiom-ENV": (ALLOW, "grep -rn \"ENV['FOO']\" config/"), "idiom-environ": (ALLOW, "grep -rn os.environ src/"),
    "idiom-no-dot": (ALLOW, "cat processenv.txt"),
    # the quoted WORDS of a search may name a secret file, when plain files are what it searches
    "words-title": (FP, f"grep -n -A4 'Write app{E}' site.yml"), "words-dq": (FP, f'rg -n "Write app{E}" roles/a.yml site.yml | head -3'),
    # ... and the same name stays refused as the file being read, or when the search might read it
    "words-file": (BLOCK, f"grep -n KEY app{E}"), "words-file-after": (BLOCK, f"grep -n 'KEY' app{E}"),
    "words-and-file": (BLOCK, f"grep -n 'Write app{E}' site.yml app{E}"), "words-then-read": (BLOCK, f"grep -n 'app{E}' site.yml; cat app{E}"),
    "words-late-flag": (BLOCK, f"grep -n 'app{E}' -e KEY"), "words-late-flag-2": (BLOCK, f"grep -n 'app{E}' site.yml -\"e\" KEY"),
    "words-patterns-file": (BLOCK, f"grep -f 'app{E}' site.yml"), "words-variable": (BLOCK, f"grep -n 'app{E}' site.yml $MORE"),
    "words-names-list": (BLOCK, f"ls | grep 'app{E}'"), "words-other-reader": (BLOCK, f"head -n 4 'app{E}' site.yml"),
    "words-xargs": (BLOCK, f"grep -h 'app{E}' list | xargs cat"), "words-xargs-path": (BLOCK, f"grep -h 'app{E}' list | /usr/bin/xargs cat"),
    "words-loop": (BLOCK, f"grep -h 'app{E}' list | while read -r f; do cat \"$f\"; done"),
    "words-subst": (BLOCK, f"cat $(true; grep -h 'app{E}' list; true)"),
    # ... a real secret file whose name has a letter before the dot
    "stem-prod": (BLOCK, f"cat prod{E}"), "stem-app": (BLOCK, f"head app{E}"), "stem-stage": (BLOCK, f"tail stage{E}"),
    "stem-path": (BLOCK, f"cat config/production{E}"), "stem-local": (BLOCK, f"cat x{E}.local"),
    "stem-like": (BLOCK, f"cat myprocess{E}"), "stem-dash": (BLOCK, f"rg KEY my-{P}.FOO"),
    "stem-upper": (BLOCK, f"cat prod{E}.LOCAL"), "stem-pattern": (BLOCK, f"rg prod{E} src/"), "rc": (BLOCK, f"rg x {E}rc"),
    # ... the same words used as a FILE name
    "file-cat": (BLOCK, f"cat {P}"), "file-cat-local": (BLOCK, f"cat {P}.local"), "file-cat-upper": (BLOCK, f"cat {P}.LOCAL"),
    "file-path": (BLOCK, f"cat app/{P}"), "file-operand": (BLOCK, f"rg KEY {P}"), "file-twice": (BLOCK, f"rg {P} {P}"),
    "file-e": (BLOCK, f"grep -e KEY {P}"), "file-e-glued": (BLOCK, f"grep -eKEY {P}"), "file-e-after": (BLOCK, f"grep {P} -e KEY"),
    "file-f": (BLOCK, f"grep -f {P} src"), "file-regexp": (BLOCK, f"grep --regexp=KEY {P}"),
    "file-argument": (BLOCK, f"cat rg {P}"), "file-escaped-sep": (BLOCK, f"cat \\; rg {P}"),
    "file-quoted-sep": (BLOCK, f"cat 'a;b' {P}.LOCAL"), "file-continued": (BLOCK, f"cat \\\n {P}.LOCAL"),
    "file-in-subst": (BLOCK, f"head $(echo x; echo {P}.LOCAL)"),
    "file-escaped-semi": (BLOCK, f"cat \\; {P}.LOCAL"), "file-redirect": (BLOCK, f"grep KEY < {P}.LOCAL"),
    # ... and an idiom on the line does not cover a real read beside it
    "both-rg": (BLOCK, f"rg {P} src/ {E}"), "both-cat": (BLOCK, f"rg {P} src/ && cat {E}"),
    "both-node": (BLOCK, f"node -e 'console.log({P}.FOO)'; head -3 {E}"),
    "both-suffix": (BLOCK, f"cat {P}.FOO{E}"),
}
cases += keyed.values()
with open(sys.argv[1], "w") as fh:
    for expect, cmd in cases:
        key = next((k for k, v in keyed.items() if v[1] == cmd), "")
        fh.write(json.dumps({"expect": expect, "cmd": cmd, "key": key,
                             "payload": {"session_id": "s", "transcript_path": "t", "cwd": "/tmp",
                                         "hook_event_name": "PreToolUse", "tool_name": "Bash",
                                         "tool_input": {"command": cmd, "description": "d"}}}) + "\n")
PY

# One driver process per leg: it pipes each payload into the gate under the leg's PATH. (The first
# version parsed every case with three python spawns in bash and took ~2 minutes.) The DRIVER runs on
# the host's python3; only the GATE sees the restricted PATH, which is the thing under test.
run_matrix() {  # run_matrix <label> <PATH> <mode: full|failclosed>
  local out
  out="$(python3 - "$GATE" "$1" "$2" "$3" "$TMP/cases.jsonl" <<'PY'
import json, os, subprocess, sys
gate, label, path, mode, cases = sys.argv[1:6]
env = {k: v for k, v in os.environ.items() if k != "CLAUDE_TOOL_INPUT"}
env["PATH"] = path
for line in open(cases):
    c = json.loads(line)
    want = c["expect"]
    # Without python3 the sub-command check cannot run: every whole-string match must stay BLOCKED.
    if want == "FP":
        want = "BLOCK" if mode == "failclosed" else "ALLOW"
    r = subprocess.run(["bash", gate], input=json.dumps(c["payload"]), env=env,
                       capture_output=True, text=True)
    got = {2: "BLOCK", 0: "ALLOW"}.get(r.returncode, f"EXIT{r.returncode}")
    cmd = repr(c["cmd"])
    if got != want:
        print(f"BAD\t[{label}] expected {want}, got {got}: {cmd}")
    elif got == "BLOCK" and "BLOCKED" not in r.stderr:
        print(f"BAD\t[{label}] {cmd} blocked WITHOUT a reason on stderr (the channel returned to the model)")
    else:
        print(f"OK\t[{label}] {want}  {cmd}")
PY
)"
  local verdict msg
  while IFS=$'\t' read -r verdict msg; do
    if [ "$verdict" = OK ]; then ok "$msg"; else bad "$msg"; fi
  done <<<"$out"
}

NOJQ="$(shim_path nojq jq)"
NOPY="$(shim_path nopy python3)"

echo "secret-read gate — per sub-command, on the harness's stdin channel"
echo " ── parser: host";  run_matrix host "$PATH" full
echo " ── parser: no jq (python3 fallback)";  run_matrix nojq "$NOJQ" full
if PATH="$NOPY" command -v jq >/dev/null 2>&1; then
  echo " ── parser: jq only (no python3) — the sub-command check cannot run, so it must fail CLOSED"
  run_matrix nopy "$NOPY" failclosed
else
  echo " ── parser: jq only — SKIPPED, this host has no jq (the leg is not checked, not passed)"
fi

# Each mutant breaks one part of the check in a COPY of the gate. Every row it names was right above, and
# must now be wrong. A mutant whose text is gone from the gate fails loudly: re-aim it, never drop it.
mutant() {  # mutant <label> <old> <new> <row key>...
  local out verdict msg
  out="$(python3 - "$GATE" "$TMP/mutant-gate.sh" "$TMP/cases.jsonl" "$@" <<'PY'
import json, os, subprocess, sys
gate, copy, cases, label, old, new, *keys = sys.argv[1:]
src = open(gate).read()
if src.count(old) != 1:
    print(f"BAD\tmutant not built: {label} (its text is in the gate {src.count(old)} times)"); sys.exit()
open(copy, "w").write(src.replace(old, new))
rows = {c["key"]: c for c in map(json.loads, open(cases)) if c["key"]}
env = {k: v for k, v in os.environ.items() if k != "CLAUDE_TOOL_INPUT"}
still = []
for k in keys:
    want = 2 if rows[k]["expect"] == "BLOCK" else 0
    r = subprocess.run(["bash", copy], input=json.dumps(rows[k]["payload"]), env=env, capture_output=True, text=True, timeout=30)
    if r.returncode != 2 - want:                          # the OPPOSITE verdict, not a crash
        still.append(f"{k}(rc={r.returncode})")
print(f"BAD\tmutant survived: {label}: {' '.join(still)}" if still else f"OK\tmutant killed: {label} (red: {' '.join(keys)})")
PY
)"
  while IFS=$'\t' read -r verdict msg; do
    if [ "$verdict" = OK ]; then ok "$msg"; else bad "$msg"; fi
  done <<<"$out"
}
echo " ── mutants"
mutant "the quoted-parenthesis exception is removed" '    if not masked or NEST.search(masked)' '    if True or NEST.search(masked)' \
  sq-paren sq-paren-id sq-paren-and sq-backtick sq-midword sq-stripped-heredoc
mutant "double quotes hide nesting like single quotes" "(SINGLE if quote == \"'\" else DOUBLE)" 'SINGLE' dq-later-name
mutant "a command that runs its text is not looked for" ' or RUNS_TEXT.search(re.sub(r"[\"'"'"'\\]", "", masked))' '' \
  built-eval built-bash built-bash-split built-zsh built-ssh built-python
mutant "the split does not see quotes inside a word" '    cmd = masked
' '' sq-midword-read dq-midword-read
mutant "a redirect into a loop is not looked for" 'if nested and any(s and' 'if False and any(s and' loop-redirect
mutant "a comment is read as quoted text" 'if c == "#" or (c == "$"' 'if (c == "$"' quote-comment
mutant "the idioms are not taken out" 'env_scan=$(drop_env_idioms "$scan")' 'env_scan=$scan' \
  idiom-rg idiom-grep-r idiom-grep-quoted idiom-grep-name idiom-node idiom-meta
mutant "any word before the dot counts as the idiom" '(?:process|import\\?\.meta)\\?\.env"' '\w+\\?\.env"' stem-pattern
mutant "a left boundary on the name instead of the idioms" "SECRET_NAME='\\.env" "SECRET_NAME='(^|[^A-Za-z])\\.env" \
  stem-prod stem-app stem-stage stem-path stem-local file-cat
mutant "an idiom is let through wherever it stands" 'return m.group() if READER.search(cmd[start:m.start()]) else gone(m)' 'return gone(m)' \
  file-cat-upper file-quoted-sep file-redirect
mutant "a separator inside a substitution ends the outer command" 'whole = not masked or re.search(r"[`()]", masked)' 'whole = not masked' file-in-subst
mutant "an escaped separator ends a command" '"\\", ";", "&", "|", "\n"):' '"\\"):' file-continued file-escaped-semi
mutant "the first operand is the pattern whatever follows" 'if OTHER_PATTERN.search(' 'if False and OTHER_PATTERN.search(' file-e-after
mutant "the words of a search count as a file again" 'if not HANDS_ON.search(masked):' 'if False:' words-title words-dq
mutant "the files of a search are taken out with its words" 'in range(*m.span("words")):' 'in range(m.start(), len(text)):' words-and-file words-then-read
mutant "any word of a search counts, quoted or not" 'for m in WORDS_SEARCH.finditer(masked):' 'for m in re.finditer(r"grep(?P<words>.*)", masked):' \
  words-file words-file-after words-patterns-file words-names-list
mutant "anything may follow the words" '(?:[ \t]+[\w./][\w./-]*)+[ \t]*(?=[;&|\n]|$)")' '")' words-late-flag words-late-flag-2 words-variable
mutant "what the search prints may be opened" 'if not HANDS_ON.search(masked):' 'if True:' words-xargs words-xargs-path words-loop words-subst

echo
echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
