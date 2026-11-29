#!/usr/bin/env bash
# tests/ssh-mux-gate.test.sh — bash-safety-gate's SSH-multiplexing check (governance#433, cisa
# SEND-BACK on PR #438 c189241): refuse turning ON a connection master (-M, ControlMaster=yes/auto/
# ask/autoask/true — in any getopt-bundled or attached flag form), keeping one open (ControlPath other
# than none, ControlPersist other than no — INCLUDING when that comes from the user's OWN ssh config,
# not just a command-line flag), or reusing one (-S, unless paired with -O exit on that SAME ssh call).
# A plain ssh or git push over a config that is itself clean, and the explicit "off" spellings, stay
# allowed.
#
# No real network ssh runs here, ever: the gate's own subprocess call is `ssh -G ...`, which OpenSSH
# documents as print-the-effective-config-and-exit, no connection — but this sandbox has no ssh binary
# installed at all, so every test below runs under a FAKE `ssh` (this file's own, below) that answers
# `-G` the same way: reads any `-F`/`-o` the real call would have used, applies them over ssh's real
# defaults (controlmaster no, controlpath none, controlpersist no), prints the result, and refuses to
# do anything else. The hook code path under test — build the ssh -G argv, run it, parse its output —
# is the SAME code whether the real binary or this fixture answers it.

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="$ROOT/hooks/bash-safety-gate.sh"
[[ -f "$GATE" ]] || { echo "FAIL: $GATE missing"; exit 1; }

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT
export GOVERNANCE_DENY_LOG="$TMP/deny.jsonl"
fails=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; fails=$((fails + 1)); }

. "$ROOT/tests/lib/shim-path.sh"

# A fake `ssh` that understands only `-G [-F file]... [-o k=v]... target`. File/`-o` overrides are
# applied in the SAME precedence real ssh uses (command-line wins), over ssh's own real defaults --
# with one addition for this suite: $FAKESSH_INHERITED ("key=value,key=value") stands in for a
# machine's own global/user ssh config (a `Host *` block this command line never mentions), read
# BEFORE -F/-o so the real precedence still holds. $FAKESSH_MARKER: if set and this binary is ever
# invoked carrying -F, the marker file is touched -- proof, from OUTSIDE the hook's own denial logic,
# that `ssh -G -F <file>` was actually invoked (governance#433 cisa c200695 C1's regression target).
FAKESSH="$TMP/fakebin"; mkdir -p "$FAKESSH"
cat > "$FAKESSH/ssh" <<'FAKE'
#!/usr/bin/env python3
import os, sys
args = sys.argv[1:]
if not args or args[0] != "-G":
    sys.exit(1)
args = args[1:]
if "-F" in args:
    marker = os.environ.get("FAKESSH_MARKER")
    if marker:
        open(marker, "w").close()
cfg = {"controlmaster": "no", "controlpath": "none", "controlpersist": "no"}
for pair in os.environ.get("FAKESSH_INHERITED", "").split(","):
    if "=" not in pair:
        continue
    k, v = pair.split("=", 1)
    if k.strip().lower() in cfg:
        cfg[k.strip().lower()] = v.strip().lower()
i, fvals, ovals = 0, [], []
while i < len(args):
    if args[i] == "-F" and i + 1 < len(args):
        fvals.append(args[i + 1]); i += 2; continue
    if args[i] == "-o" and i + 1 < len(args):
        ovals.append(args[i + 1]); i += 2; continue
    i += 1
for fpath in fvals:
    try:
        with open(fpath) as fh:
            for line in fh:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                parts = line.split(None, 1)
                if len(parts) == 2 and parts[0].lower() in cfg:
                    cfg[parts[0].lower()] = parts[1].strip().lower()
    except OSError:
        pass
for o in ovals:
    if "=" in o:
        k, v = o.split("=", 1)
    else:
        parts = o.split(None, 1)
        k, v = (parts[0], parts[1]) if len(parts) == 2 else (parts[0], "")
    if k.strip().lower() in cfg:
        cfg[k.strip().lower()] = v.strip().lower()
for k, v in cfg.items():
    print(f"{k} {v}")
sys.exit(0)
FAKE
chmod +x "$FAKESSH/ssh"
export PATH="$FAKESSH:$PATH"   # ahead of any real ssh, so the gate's own subprocess call hits this

payload() {  # payload <command> -> the hook's stdin JSON
  python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$1"
}

run() {  # run <command> [<PATH>] -> exit code; stderr captured in $TMP/err
  local cmd="$1" path="${2:-$PATH}"
  printf '%s' "$(payload "$cmd")" | PATH="$path" bash "$GATE" >/dev/null 2>"$TMP/err"
}
run_env() {  # run_env <command> <EXTRA ENV ASSIGNMENTS...> -> exit code; stderr in $TMP/err
  local cmd="$1"; shift
  printf '%s' "$(payload "$cmd")" | env "$@" PATH="$PATH" bash "$GATE" >/dev/null 2>"$TMP/err"
}

check_blocked() {  # check_blocked <command> <label>
  run "$1"; local rc=$?
  [[ "$rc" == "2" ]] && grep -q '^BLOCKED' "$TMP/err" \
    && pass "$2: blocked" || fail "$2: NOT blocked (rc=$rc) — $(cat "$TMP/err")"
}
check_allowed() {  # check_allowed <command> <label>
  run "$1"; local rc=$?
  [[ "$rc" == "0" ]] && pass "$2: allowed" || fail "$2: blocked (should be allowed) — $(cat "$TMP/err")"
}
check_blocked_env() {  # check_blocked_env <command> <label> <EXTRA ENV...>
  local cmd="$1" label="$2"; shift 2
  run_env "$cmd" "$@"; local rc=$?
  [[ "$rc" == "2" ]] && grep -q '^BLOCKED' "$TMP/err" \
    && pass "$label: blocked" || fail "$label: NOT blocked (rc=$rc) — $(cat "$TMP/err")"
}
check_allowed_env() {  # check_allowed_env <command> <label> <EXTRA ENV...>
  local cmd="$1" label="$2"; shift 2
  run_env "$cmd" "$@"; local rc=$?
  [[ "$rc" == "0" ]] && pass "$label: allowed" || fail "$label: blocked (should be allowed) — $(cat "$TMP/err")"
}

echo "── ssh-mux-gate: refuse turning multiplexing ON (command-line forms)"

echo " · opening a master"
check_blocked 'ssh -M host' "ssh -M"
check_blocked 'ssh -o ControlMaster=yes host' "ControlMaster=yes"
check_blocked 'ssh -o ControlMaster=auto host' "ControlMaster=auto"
check_blocked 'ssh -o ControlMaster=ask host' "ControlMaster=ask"
check_blocked 'ssh -o ControlMaster=autoask host' "ControlMaster=autoask"
check_blocked 'ssh -o ControlMaster=true host' "ControlMaster=true (cisa c189241: ssh treats true as yes)"
check_blocked 'ssh -oControlMaster=auto host' "ControlMaster=auto, no space before -o's value"
check_blocked 'ssh -o "ControlMaster yes" host' "ControlMaster yes (space form, quoted)"

echo " · bundled and attached short flags (cisa c189241 item 2 — standalone-only was the bug)"
check_blocked 'ssh -fNM host' "-fNM bundled: -f -N -M"
check_blocked 'ssh -fNMS /tmp/sock host' "-fNMS <path>: -f -N -M -S=<path>"
check_blocked 'ssh -S/tmp/sock host' "-S<path> attached, no space"
check_blocked 'ssh -nS /tmp/sock host' "-nS <path> bundled: -n -S=<path>"
check_blocked 'ssh -MS /tmp/s host' "coa c189310's own exact form: -MS <path> bundled: -M -S=<path>"

echo " · the scope itself: -M/-S are an SSH OPTION, never a bare substring of the whole command line"
echo "   (coa SEND-BACK on PR #438, c189310 blocking 1 — each of these passes on main; re-probed here"
echo "   against this exact head first, and all six already passed before this round's own fix, since"
echo "   the getopt-aware parser this file's prior round added already scopes -M/-S to ssh's own argv)"
check_allowed 'git commit -S -m "signed"' "coa c189310: git commit -S (a signed commit, not ssh's -S)"
check_allowed 'git branch -M main' "coa c189310: git branch -M (force-rename, not ssh's -M)"
check_allowed 'git log -S needle' "coa c189310: git log -S (pickaxe search, not ssh's -S)"
check_allowed 'git diff -M HEAD~1' "coa c189310: git diff -M (rename detection, not ssh's -M)"
check_allowed 'ls -S /tmp' "coa c189310: ls -S (sort by size, not ssh's -S)"
check_allowed 'sort -S 50% f' "coa c189310: sort -S (buffer size, not ssh's -S)"

echo " · keeping one open"
check_blocked 'ssh -o ControlPath=/tmp/%r@%h:%p host' "ControlPath=<socket path>"
check_blocked 'ssh -o ControlPersist=600 host' "ControlPersist=600 (a kept-open duration)"
check_blocked 'ssh -o ControlPersist=yes host' "ControlPersist=yes"
check_allowed 'ssh -o ControlPersist=false host' "ControlPersist=false (cisa c189241: the false positive — false IS off)"

echo " · reusing an existing master, -O exit SCOPED to its own ssh call only"
check_blocked 'ssh -S /tmp/sock host' "ssh -S <path>, no -O exit"
check_blocked 'ssh -S /tmp/sock -O forward host' "ssh -S <path> -O forward (not the close-only exit)"
check_blocked 'ssh -O exit host1; ssh -S /tmp/sock host2' \
  "cisa c189241: -O exit on ONE ssh call must not exempt a DIFFERENT ssh call later in the command"
check_blocked "ssh -S /tmp/sock host 'echo -O exit'" \
  "cisa c189241: -O exit INSIDE the quoted remote command is not this ssh call's own flag"

echo " · through git's own SSH wrapper, including a bundled/quoted form"
check_blocked 'GIT_SSH_COMMAND="ssh -o ControlMaster=auto" git push' "GIT_SSH_COMMAND"
check_blocked "git -c core.sshCommand='ssh -o ControlMaster=auto' push" "git -c core.sshCommand="
check_blocked "GIT_SSH_COMMAND='ssh -M' git push" "cisa c189241: GIT_SSH_COMMAND='ssh -M' (-M after a quote)"
check_blocked "GIT_SSH_COMMAND='ssh -o ControlMaster=true' git push" \
  "ControlMaster=true via GIT_SSH_COMMAND (no target here at all — isolates the DIRECT -o check from ssh -G, which a target-bearing call would also reach)"
check_blocked "git -c core.sshCommand='ssh -MS/tmp/sock' push" "cisa c189241: core.sshCommand='ssh -MS/path' (bundled)"

echo "── ssh-mux-gate: a command-supplied -F is DENIED outright, never passed to ssh -G (cisa c200695 C1,"
echo "   High): ssh -G makes no connection, but it DOES run a config file's Match exec blocks -- inside"
echo "   this hook, before the call being checked is ever approved. Every -F FORM is denied, and the"
echo "   marker proves ssh -G was never actually invoked WITH -F at all, not just that the call failed."
MARKER="$TMP/f-exploit-marker"
rm -f "$MARKER"
check_blocked_env 'ssh -F /tmp/whatever host' "bare -F <file>" "FAKESSH_MARKER=$MARKER"
[[ ! -e "$MARKER" ]] && pass "…ssh -G was never invoked with -F (no marker)" || fail "…marker EXISTS: ssh -G -F ran"
rm -f "$MARKER"
check_blocked_env 'ssh -F/tmp/whatever host' "attached -F<file>, no space" "FAKESSH_MARKER=$MARKER"
[[ ! -e "$MARKER" ]] && pass "…ssh -G was never invoked with -F (no marker)" || fail "…marker EXISTS: ssh -G -F ran"
rm -f "$MARKER"
check_blocked_env 'ssh -vF /tmp/whatever host' "-F bundled after a boolean flag (-vF <file>)" "FAKESSH_MARKER=$MARKER"
[[ ! -e "$MARKER" ]] && pass "…ssh -G was never invoked with -F (no marker)" || fail "…marker EXISTS: ssh -G -F ran"
rm -f "$MARKER"
check_blocked_env 'GIT_SSH_COMMAND="ssh -F /tmp/whatever" git push' "embedded in GIT_SSH_COMMAND" "FAKESSH_MARKER=$MARKER"
[[ ! -e "$MARKER" ]] && pass "…ssh -G was never invoked with -F (no marker)" || fail "…marker EXISTS: ssh -G -F ran"
rm -f "$MARKER"
check_blocked_env "git -c core.sshCommand='ssh -F /tmp/whatever' push" "embedded in core.sshCommand" "FAKESSH_MARKER=$MARKER"
[[ ! -e "$MARKER" ]] && pass "…ssh -G was never invoked with -F (no marker)" || fail "…marker EXISTS: ssh -G -F ran"
rm -f "$MARKER"
# Control: a -F-free call that DOES reach ssh -G leaves no marker either (the marker only fires on -F,
# so its absence above is not just "ssh -G was never run at all").
check_allowed_env 'ssh host ls' "control: a plain call (no -F) reaches ssh -G and leaves no marker" "FAKESSH_MARKER=$MARKER"
[[ ! -e "$MARKER" ]] && pass "…confirmed: no marker from a -F-free call either" || fail "…marker unexpectedly exists"

echo "── ssh-mux-gate: the EFFECTIVE check refuses on ControlPath alone (coa c200716 C2) -- an inherited"
echo "   config is simulated here via \$FAKESSH_INHERITED (never -F, which is now always denied above)."
check_allowed_env 'ssh host' \
  "(a) inherited ControlMaster=auto + ControlPath=none + ControlPersist=14400: ALLOWED (no socket path, nothing to ride)" \
  "FAKESSH_INHERITED=controlmaster=auto,controlpath=none,controlpersist=14400"
check_blocked_env 'ssh host' \
  "(b) inherited ControlMaster=no + ControlPath=/tmp/%r@%h:%p SET: REFUSED (rides an existing master regardless of ControlMaster)" \
  "FAKESSH_INHERITED=controlmaster=no,controlpath=/tmp/%r@%h:%p,controlpersist=no"
check_allowed_env 'ssh -S none host' \
  "(c) -S none under (a)'s inherited config: ALLOWED" \
  "FAKESSH_INHERITED=controlmaster=auto,controlpath=none,controlpersist=14400"
run_env 'ssh host' "FAKESSH_INHERITED=controlmaster=no,controlpath=/tmp/sock,controlpersist=no"
command grep -q -- '-o ControlPath=none' "$TMP/err" \
  && pass "…the deny message names the single override that clears it (-o ControlPath=none)" \
  || fail "…deny message does not name the clearing override: $(cat "$TMP/err")"

echo "── ssh-mux-gate: the safe direction stays allowed"
check_allowed 'ssh host ls' "a plain ssh invocation, no flags at all, clean effective config"
check_allowed 'git push origin main' "a plain git push (no explicit ssh invocation to evaluate — see NOT CLOSED below)"
check_allowed 'ssh -o ControlMaster=no host' "ControlMaster=no"
check_allowed 'ssh -o ControlPath=none host' "ControlPath=none"
check_allowed 'ssh -o ControlPersist=no host' "ControlPersist=no"
check_allowed 'ssh -O exit -S /tmp/sock host' "ssh -O exit (closing a master, same call as the -S)"
check_allowed 'ssh -o StrictHostKeyChecking=no host' "an unrelated -o option is never mistaken for one of these"
check_allowed 'ssh -S none host' \
  "coa c189310 non-blocking: -S none explicitly turns reuse OFF, the command-line mirror of ControlPath=none"
check_allowed 'ssh -S NONE host' "control: -S none matched case-insensitively, the same as every -o value here"

echo "── ssh-mux-gate: options scanned AFTER the destination too (coa DIRECTION c201426 item 1 / D1 --"
echo "   ssh itself restarts getopt past the host; a flag placed there is still ssh's OWN option, up to"
echo "   the first non-option word that follows it, which starts the remote command instead)"
check_blocked 'ssh -o ControlPath=none host -M -S /x' \
  "D1: -M/-S placed AFTER the destination are still ssh's own flags, not the remote command"
check_blocked 'ssh host -F /tmp/whatever' "D1: -F placed AFTER the destination is denied the same as before it"
check_blocked 'ssh host -S /tmp/sock' "D1: a bare -S (no -O exit) placed after the destination still reuses a master"
check_allowed 'ssh -o ControlPath=none host ls -M' \
  "D1 control: -M that is part of the REMOTE COMMAND (after a non-option word) is never ssh's own flag"
check_allowed 'ssh -o ControlPath=none host ls -S /x' \
  "D1 control: likewise for -S inside the remote command"

echo "── ssh-mux-gate: ssh/scp/sftp found by what they resolve to, through a wrapper, a subshell, a"
echo "   leading VAR=value, an absolute path, rsync -e, or a bash/sh -c string (coa DIRECTION c201426"
echo "   item 2 / D2 -- every one of these used to pass this gate outright)"
check_blocked 'command ssh -M host' "D2: ssh named through the \`command\` builtin wrapper"
check_blocked 'env ssh -M host' "D2: ssh named through \`env\`"
check_blocked 'nohup ssh -fNM host' "D2: ssh named through \`nohup\`, bundled flags too"
check_blocked 'sudo ssh -M host' "D2: ssh named through \`sudo\`"
check_blocked '/usr/bin/ssh -M host' "D2: ssh named by an absolute path"
check_blocked '(ssh -M host)' "D2: ssh inside a subshell"
check_blocked 'FOO=1 ssh -M host' "D2: ssh behind a leading VAR=value prefix"
check_blocked 'rsync -e "ssh -M" a host:b' "D2: ssh embedded in rsync -e's value"
check_blocked 'scp -o ControlMaster=yes -o ControlPath=/x f host:' "D2: scp shares ssh's -o/-F grammar directly"
check_blocked 'sftp -F /tmp/whatever host:' "D2: sftp's own -F is denied the same as ssh's"
check_blocked 'bash -c "ssh -M host"' "D2: ssh embedded in a bash -c string"
check_blocked "git -c core.sshCommand='ssh -M host' push" "D2 control: core.sshCommand keeps working now that locate() backs it"
check_allowed 'git log --grep ssh' "D2 control: the bare WORD ssh with no wrapper prefix at all stays allowed"
check_allowed 'echo "use ssh -M"' "D2 control: ssh -M inside an unrelated string argument stays allowed"

echo "── ssh-mux-gate: r4 SEND-BACK (cisa c201553) -- three forms still passed at rc=0: a \$(...) command"
echo "   substitution, a backtick substitution, and the timeout prefix. Bash RUNS the substitution's"
echo "   inner command to capture its output regardless of what consumes it, so each one really does"
echo "   open a master, unseen by a check that only looked at a segment's own leading word."
check_blocked 'echo $(ssh -M h true)' "c201553: a \$(...) command substitution runs ssh unseen"
check_blocked 'echo `ssh -M h true`' "c201553: a backtick substitution runs ssh unseen"
check_blocked 'timeout 5 ssh -M h true' "c201553: the timeout prefix (with its own DURATION argument)"
check_blocked 'echo $(nohup ssh -M h true)' "c201553 control: a wrapper word INSIDE a substitution is still found"
check_blocked 'env -0 ssh -M h true' \
  "c201553: env's OWN flag (-0) is skipped so the wrapped ssh is still found"
# cisa could not probe `env -i ssh -M h true` herself (c201553): HER OWN copy of this same hook
# refuses any `env -i`/`-u` command outright already, for an unrelated reason (clearing env vars
# can lift a git credential-helper override) -- confirmed here from OUTSIDE that gate's own code,
# and kept as its own control so this file documents why that exact payload needs no ssh-mux KAT.
check_blocked 'env -i ssh -M h true' \
  "c201553 control: env -i is refused before reaching the ssh-mux check at all (the credential-helper gate's own rule)"
# controls: the safe direction through each of these three new paths stays allowed
check_allowed 'echo $(ssh -o ControlPath=none h true)' "c201553 control: a clean ssh inside \$(...) stays allowed"
check_allowed 'echo `ssh -o ControlPath=none h true`' "c201553 control: a clean ssh inside backticks stays allowed"
check_allowed 'timeout 5 ssh -o ControlPath=none h true' "c201553 control: timeout with a clean ssh stays allowed"
check_allowed 'echo $(date)' "c201553 control: a substitution with no ssh inside it is never flagged"
check_allowed 'echo $HOME' "c201553 control: an ordinary \$VAR expansion (not a \$(...) substitution) is untouched"

echo "── ssh-mux-gate: D4 -- two guards coa's mutant table found with no KAT of their own"
check_blocked_env "GIT_SSH_COMMAND='ssh -o ControlPath=/x' git push" \
  "D4(a): a no-target embedded ControlPath override is caught by the direct -o text check alone (no ssh -G to run)" \
  "FAKESSH_MARKER=$TMP/d4a-marker"
NOSSH="$TMP/nossh"; mkdir -p "$NOSSH"
cat > "$NOSSH/ssh" <<'FAKE'
#!/usr/bin/env bash
exit 1
FAKE
chmod +x "$NOSSH/ssh"
run 'ssh host' "$NOSSH:$PATH"; rc=$?
[[ "$rc" == "2" ]] && grep -q '^BLOCKED' "$TMP/err" \
  && pass "D4(b): \`ssh -G\` exiting non-zero is refused, not treated as an empty (all-default) config" \
  || fail "D4(b): a failing ssh -G was not blocked (rc=$rc) — $(cat "$TMP/err")"

echo "── control: without python3, EVERY ssh invocation this gate recognises fails CLOSED now — not"
echo "   only a mux-shaped one — because item 1 means even a PLAIN call needs ssh -G to verify, and"
echo "   that needs python3. (This still needs jq to parse the hook's OWN input once python3 is gone.)"
NOPY="$(shim_path nopy python3)"
if PATH="$FAKESSH:$NOPY" command -v jq >/dev/null 2>&1; then
  run 'ssh -M host' "$FAKESSH:$NOPY"; rc=$?
  [[ "$rc" == "2" ]] && grep -q '^BLOCKED' "$TMP/err" && pass "no python3: a mux-shaped command fails closed" \
    || fail "no python3: a mux-shaped command was not blocked (rc=$rc) — $(cat "$TMP/err")"
  run 'ssh host ls' "$FAKESSH:$NOPY"; rc=$?
  [[ "$rc" == "2" ]] && grep -q '^BLOCKED' "$TMP/err" \
    && pass "no python3: a PLAIN ssh invocation ALSO fails closed (cannot verify the effective config)" \
    || fail "no python3: a plain ssh invocation was not blocked (rc=$rc) — $(cat "$TMP/err")"
  run 'ls -la' "$FAKESSH:$NOPY"; rc=$?
  [[ "$rc" == "0" ]] && pass "no python3: a command that is not an ssh invocation at all is still allowed" \
    || fail "no python3: an unrelated command was wrongly blocked (rc=$rc) — $(cat "$TMP/err")"
else
  echo "  ⚠️  SKIPPED — this host has no jq, so removing python3 leaves the hook with no parser at all"
  echo "     (its own pre-existing no-parser gate fires first; this suite tests OUR check, not that one)"
fi

echo
if [[ $fails -eq 0 ]]; then echo "  ✅ all checks passed"; exit 0
else echo "  ❌ $fails failed"; exit 1; fi
