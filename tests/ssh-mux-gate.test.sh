#!/usr/bin/env bash
# tests/ssh-mux-gate.test.sh — bash-safety-gate's SSH-multiplexing check: an ALLOWLIST that fails
# closed.
#
# Several denylist rounds, each closing the forms the last verdict named and the next gate finding
# more — bundled short flags, an absolute path, a subshell, a leading VAR=value, a wrapper word,
# $(...)/backtick substitutions, reserved words (if/then/for/do/!), rsync -e/--rsh, a mis-typed flag
# character ssh's own getopt would still accept — showed shell grammar is open-ended; a denylist can
# never converge. This hook replaces all of it: anything mentioning ssh/scp/sftp/rsync's remote-shell
# flag/GIT_SSH*/core.sshCommand is refused UNLESS the whole command is a plain &&/;-joined sequence of
# calls each EXACTLY shaped
#   ssh [-o key=value]... <host> [<remote command>]
# with a short fixed -o-key allowlist and ControlPath=none mandatory. Parse doubt — a wrapper, a
# substitution, a pipe, a reserved word, scp/sftp, rsync -e/--rsh, GIT_SSH*/core.sshCommand of ANY
# shape — is refused by construction: this hook never tries to locate or classify what caused it.
#
# This hook is a BEST-EFFORT TRIPWIRE, never the control: it is pure text matching with no subprocess
# and no `ssh -G` evaluation, so it can only refuse a mention spelled plainly enough to recognise — a
# command word assembled by quoting or escaping (s''sh, "ss"h, s\sh), indirection through a variable,
# function, alias or eval, or another tool reaching the same host without the word "ssh" appearing at
# all (scp/sftp/rsync -e wrapped the same way, a git remote already configured over ssh, an ansible
# connection plugin) are none of them caught here. The controls that hold regardless are the CLIENT's
# own `ControlMaster no` (and `ControlPersist no`) in owner-run tooling for presence-gated hosts — the
# owner's own decision, holding once applied — and the presence gate on the key itself. `sshd
# MaxSessions 1` (an operator setting, applied as IaC, checked read-only with `sshd -T`) caps only
# CONCURRENT channels on one connection — it closes the PARALLEL ride, never a SEQUENTIAL one: a
# master a ControlPersist duration keeps alive after its first session ends can still carry the next
# session, touch-free, for any process running as that user. Closing THAT is the client's own
# `ControlMaster no` above — never an agent's own command line, which this hook already restricts to
# `ControlPath=none`. sshd's own `UnusedConnectionTimeout` adds EXTRA defence on top of the client
# setting, against a client that ignores that config — but it exists only on OpenSSH >= 9.2; on an
# older sshd the client setting is the ONLY control for the sequential case. `ControlMaster`/
# `ControlPersist` are CLIENT-only options — `sshd_config(5)` has neither keyword, so no server-side
# `Match` block can set them.
#
# A DELIBERATE trade, not a defect: a command that merely MENTIONS "ssh" with no actual invocation
# (`echo "use ssh -M"`, `git log --grep ssh`, `env | grep ssh`) is now also refused, with no exception
# carved out for an innocuous mention: "a false deny on an echo is acceptable, a bypass is not." No
# test below expects any such mention to be allowed.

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

payload() {  # payload <command> -> the hook's stdin JSON
  python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$1"
}

run() {  # run <command> [<PATH>] -> exit code; stderr captured in $TMP/err
  local cmd="$1" path="${2:-$PATH}"
  printf '%s' "$(payload "$cmd")" | PATH="$path" bash "$GATE" >/dev/null 2>"$TMP/err"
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

echo "── ssh-mux-gate: the one allowed shape"
check_allowed 'ssh -o ControlPath=none host' "bare ssh with the mandatory override, no remote command"
check_allowed 'ssh -o ControlPath=none host ls -la' "with a remote command (free text, never scrutinised)"
check_allowed 'ssh -o ControlPath=none -o ControlMaster=no host' "ControlPath=none plus the optional ControlMaster=no"
check_allowed 'ssh -o ControlMaster=no -o ControlPath=none host' "the same two overrides, order swapped"
check_allowed 'ssh -o ControlPath=none -o ConnectTimeout=5 -o BatchMode=yes -o StrictHostKeyChecking=accept-new host' \
  "every allowed -o key present at once, each a valid value"
check_allowed 'ssh -o ControlPath=none h1 true && ssh -o ControlPath=none h2 true' "a plain && sequence of two allowed calls"
check_allowed 'ssh -o ControlPath=none h1 true; ssh -o ControlPath=none h2 true' "a plain ; sequence of two allowed calls"

echo "── ssh-mux-gate: commands with no ssh-family mention at all are untouched"
check_allowed 'git push origin main' "a bare git push: no ssh/scp/sftp/rsync -e mention at all"
check_allowed 'git pull' "a bare git pull"
check_allowed 'rsync -a src/ host:dst/' "a plain rsync with no remote-shell flag at all: out of scope by the ruling"
check_allowed 'echo hello' "an unrelated command"

echo "── ssh-mux-gate: every value-check on the mandatory and optional -o keys"
check_blocked 'ssh -o ControlPath=/tmp/x host' "ControlPath set to anything but none"
check_blocked 'ssh -o ControlPath=none -o ControlMaster=yes host' "ControlMaster=yes (an allowlisted KEY, a disallowed VALUE)"
check_blocked 'ssh -o ControlPath=none -o ControlMaster=auto host' "ControlMaster=auto"
check_blocked 'ssh -o ControlPath=none -o ControlPersist=600 host' "ControlPersist set to a duration"
check_blocked 'ssh -o ControlPath=none -o ConnectTimeout=abc host' "ConnectTimeout given a non-numeric value"
check_blocked 'ssh -o ControlPath=none -o BatchMode=maybe host' "BatchMode given a value that is not yes/no"
check_blocked 'ssh -o ControlPath=none -o StrictHostKeyChecking=never host' "StrictHostKeyChecking given a value off ssh's own list"
check_blocked 'ssh -o ControlPath=none -o StrictHostKeyChecking=no host' \
  "c202111 item 3: StrictHostKeyChecking=no turns OFF host-key verification entirely -- never allowed"
check_blocked 'ssh -o ControlPath=none -o StrictHostKeyChecking=ask host' \
  "c202111 item 3: StrictHostKeyChecking=ask is interactive -- never allowed"
check_allowed 'ssh -o ControlPath=none -o StrictHostKeyChecking=yes host' \
  "c202111 item 3 control: StrictHostKeyChecking=yes keeps verification on, still allowed"
check_blocked 'ssh -o ControlPath=none -o ProxyCommand=evil host' "a -o KEY not on the allowlist at all"
check_blocked 'ssh -o ControlPath=none -o Include=/tmp/x host' "-o Include, not on the allowlist"
check_blocked 'ssh -o ControlPath=none -o ControlPath=none host' "the SAME key repeated, even with the same value (ambiguous, refused)"
check_blocked 'ssh -o ControlMaster=no host' "ControlMaster=no alone, with NO ControlPath=none at all: the mandatory key is still missing"
check_blocked 'ssh host' "a bare ssh with NO -o at all: ControlPath=none is mandatory, not a default"
check_blocked 'ssh -o ControlPath=none -M host' "a flag sitting where the host belongs (-M, before any host word at all)"

echo "── ssh-mux-gate: malformed -o syntax is parse doubt, never an allow"
check_blocked 'ssh -o ControlPath none host' "-o with a space-separated key/value (not KEY=VALUE): refused, not reinterpreted"
check_blocked 'ssh -o host' "a trailing -o with nothing after it at all"
check_blocked 'ssh -oControlPath=none host' "-o attached to its value in one token: not the exact '-o key=value' shape"
check_blocked 'ssh -O ControlPath=none host' "-O (capital) is ssh's own control-command flag, never -o: refused"

echo "── ssh-mux-gate: ssh restarts option parsing AFTER the host"
check_blocked 'ssh -o ControlPath=none host -M -S /x' "D1: -M/-S placed right after the host could still be read as ssh's own flags"
check_blocked 'ssh -o ControlPath=none host -F /tmp/cfg' "D1: -F right after the host, same reasoning"
check_allowed 'ssh -o ControlPath=none host ls -la' "D1 control: a genuine non-flag word (ls) starts the remote command; -la after it is never re-scrutinised"
check_allowed 'ssh -o ControlPath=none host echo -M' "D1 control: -M as part of an ALREADY-STARTED remote command (after echo) is inert text"

echo "── ssh-mux-gate: every wrapper/prefix form from r3/r4 (c189241, c201426, c201456, c201611) —"
echo "   this allowlist refuses them all by construction (the segment's own first token must be the"
echo "   literal word 'ssh'; nothing resolves through a wrapper, path, or prefix at all now)"
check_blocked 'command ssh -o ControlPath=none host' "command wrapper"
check_blocked 'env ssh -o ControlPath=none host' "env wrapper"
check_blocked 'env -0 ssh -o ControlPath=none host' "env with its own flag"
check_blocked 'nohup ssh -M host' "nohup wrapper"
check_blocked 'sudo ssh -M host' "sudo wrapper"
check_blocked 'sudo -u root ssh -M h' "sudo -u (coa c201611)"
check_blocked 'nice -n 5 ssh -M h' "nice wrapper (coa c201611)"
check_blocked 'timeout 5 ssh -M h' "timeout wrapper, with its own DURATION argument"
check_blocked 'time ssh -M host' "time wrapper"
check_blocked 'exec ssh -M host' "exec wrapper"
check_blocked 'exec -a x ssh -M h' "exec -a (coa c201611)"
check_blocked '/usr/bin/ssh -M host' "an absolute path"
check_blocked './ssh -M host' "a relative path"
check_blocked '(ssh -M host)' "a subshell"
check_blocked 'FOO=1 ssh -M host' "a leading VAR=value prefix"
check_blocked 'RSYNC_RSH="ssh -M" rsync a h:b' "RSYNC_RSH= (coa c201611)"

echo "── ssh-mux-gate: reserved words and control structures (coa c201611's E2) — none of these are"
echo "   parsed as potential wrappers any more; the segment is simply never the literal word 'ssh'"
check_blocked 'if true; then ssh -M h; fi' "if/then"
check_blocked 'for i in 1; do ssh -M h; done' "for/do"
check_blocked 'if ! ssh -M h; then true; fi' "a bang (!) before ssh"
check_blocked 'while true; do ssh -M h; done' "while/do"

echo "── ssh-mux-gate: command substitution and backticks (cisa c201553) — parse doubt, refused by"
echo "   the grouping-construct/backtick check, never by trying to recurse into what they wrap"
check_blocked 'echo $(ssh -M h true)' "a \$(...) command substitution"
check_blocked 'echo `ssh -M h true`' "a backtick substitution"
check_blocked 'VAR=$(ssh -M h true)' "a \$(...) substitution inside a variable assignment (coa c201611 E2)"
check_blocked 'bash -c "ssh -M h true"' "bash -c with an ssh token inside"
check_blocked 'bash -lc "ssh -M h true"' "bash -lc (coa c201611)"
check_blocked 'sh -c "ssh -M h true"' "sh -c"
check_blocked 'nohup bash -c "ssh -M h true"' "a wrapper AROUND a -c string (coa c201611)"

echo "── ssh-mux-gate: scp/sftp/rsync -e/--rsh and GIT_SSH*/core.sshCommand have NO allowed shape at"
echo "   all under r5 (coa c201616 / cisa c201620) — every call needs a human, even an otherwise-safe"
echo "   one, since this ruling defines no allowlist grammar for them whatsoever"
check_blocked 'scp -o ControlPath=none f host:' "a bare scp call, even with the mandatory override spelled"
check_blocked 'scp -o ControlMaster=yes a host:b' "scp with an unsafe override"
check_blocked 'sftp -o ControlPath=none host:' "a bare sftp call"
check_blocked 'rsync -e "ssh -M" a h:b' "rsync -e"
check_blocked 'rsync --rsh "ssh -M" a h:b' "rsync --rsh (space form)"
check_blocked 'rsync --rsh="ssh -M" a h:b' "rsync --rsh= (equals form)"
check_blocked 'rsync -e"ssh -M" a h:b' "rsync -e attached, no space"
check_blocked 'rsync -ae "ssh -M" a h:b' "rsync -ae bundled short flags"
check_blocked 'GIT_SSH_COMMAND="ssh -M" git fetch' "GIT_SSH_COMMAND="
check_blocked 'GIT_SSH_COMMAND="ssh -o ControlPath=none" git fetch' "GIT_SSH_COMMAND=, even with the safe override — still no allowed shape for it"
check_blocked "git -c core.sshCommand='ssh -M' fetch" "git -c core.sshCommand="
check_blocked 'GIT_SSH=/tmp/wrapper.sh git fetch' "GIT_SSH= (an external wrapper script)"

echo "── ssh-mux-gate: separators other than a plain &&/; sequence are parse doubt"
check_blocked 'ssh -o ControlPath=none h true | cat' "a pipe after an otherwise-allowed call"
check_blocked 'ssh -o ControlPath=none h true || true' "an || after an otherwise-allowed call"
check_blocked 'ssh -o ControlPath=none h true &' "a trailing & (background)"
check_blocked 'echo hi && ssh -o ControlPath=none h true' "a non-ssh call joined by && with an otherwise-allowed one: the WHOLE sequence must be allowed calls"

echo "── ssh-mux-gate: commands that merely MENTION ssh, with no actual invocation, are now also"
echo "   refused — a deliberate trade (coa c201611: 'a false deny on an echo is acceptable, a bypass"
echo "   is not'), not a defect; no test here expects any of these to be allowed"
check_blocked 'echo "use ssh -M"' "ssh mentioned inside an unrelated string argument"
check_blocked 'git log --grep ssh' "ssh as a grep search term"
check_blocked 'env | grep ssh' "a plain env listing piped through grep for the word ssh"

echo "── ssh-mux-gate: a random assortment of prefix words, refused the same way regardless of what"
echo "   the prefix word actually is — this allowlist recognises exactly one shape and nothing else,"
echo "   so an UNKNOWN wrapper this file has never heard of is refused identically to a known one"
for prefix in mycustomtool launcher wrapperscript notarealwrapper zzz; do
  check_blocked "$prefix ssh -o ControlPath=none host -M" "unrecognised prefix word '$prefix' before ssh"
done

echo "── ssh-mux-gate: a command that could not be tokenised at all fails closed"
check_blocked "ssh -o ControlPath=none host 'unterminated" "an unterminated quote: parse doubt, refused"

echo "── ssh-mux-gate: r6 SEND-BACK (cisa c202111) -- the LOCAL shell expands an allowed-looking shape"
echo "   before ssh (or this hook's own tokenizer) ever sees the result: backticks, \$(...), brace"
echo "   expansion, a glob, and a bare/quoted variable reference all passed r5's own text checks while"
echo "   the shell handed ssh something this grammar never saw at all. Each row below is cisa's own"
echo "   measured bypass, refused now by one blanket character scan over the raw command text."
check_blocked 'ssh -o ControlPath=none h echo `ssh -M -S /tmp/x other true`' \
  "c202111: a backtick substitution runs locally before ssh ever starts"
check_blocked 'ssh -o ControlPath=none h "echo $(ssh -M -S /tmp/x other true)"' \
  "c202111: \$(...) inside double quotes runs locally"
check_blocked 'ssh -o ControlPath=none h "$(ssh -M -S /tmp/x other true)"' \
  "c202111: \$(...) as the whole quoted remote command, same bypass"
check_blocked 'ssh -o ControlPath=none {h,-M,-S/tmp/x} true' \
  "c202111: brace expansion turns one token into h, -M, -S/tmp/x -- opens a master (coa's own ssh -G evidence)"
check_blocked 'ssh -o ControlPath=none [-]M h true' \
  "c202111: a glob (a file named -M in cwd expands [-]M to -M)"
check_blocked 'ssh -o ControlPath=none h $X true' \
  "c202111: a bare \$VAR reference (X=-M expands to -M)"
check_blocked 'ssh -o ControlPath=none h "$X" true' \
  "c202111: the same \$VAR reference, quoted"
# controls: the allowed shape, with none of these characters anywhere, is untouched
check_allowed 'ssh -o ControlPath=none host' "c202111 control: the bare allowed shape, no expansion characters at all"
check_allowed 'ssh -o ControlPath=none host ls -la' "c202111 control: the allowed shape with an ordinary remote command"

echo "── control: without python3, every command mentioning the ssh family fails CLOSED — this gate"
echo "   never evaluates what it checks, so there is no weaker fallback to run instead"
NOPY="$(shim_path nopy python3)"
if PATH="$NOPY" command -v jq >/dev/null 2>&1; then
  run 'ssh -o ControlPath=none host' "$NOPY"; rc=$?
  [[ "$rc" == "2" ]] && grep -q '^BLOCKED' "$TMP/err" \
    && pass "no python3: even an allowed-shape command is refused unverified" \
    || fail "no python3: an allowed-shape command was not blocked (rc=$rc) — $(cat "$TMP/err")"
  run 'ls -la' "$NOPY"; rc=$?
  [[ "$rc" == "0" ]] && pass "no python3: a command with no ssh-family mention is still allowed" \
    || fail "no python3: an unrelated command was wrongly blocked (rc=$rc) — $(cat "$TMP/err")"
else
  echo "  ⚠️  SKIPPED — this host has no jq, so removing python3 leaves the hook with no parser at all"
  echo "     (its own pre-existing no-parser gate fires first; this suite tests OUR check, not that one)"
fi

echo
if [[ $fails -eq 0 ]]; then echo "  ✅ all checks passed"; exit 0
else echo "  ❌ $fails failed"; exit 1; fi
