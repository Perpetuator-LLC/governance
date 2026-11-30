#!/bin/bash
# Hook: PreToolUse[Bash] — Audit agent-run SCRIPTS by capturing their content before execution.
#
# Why: shell history records `bash foo.sh` / `python3 deploy.py` / `node run.js` but NOT what the
# file contained. When an agent writes-then-runs a script (the sanctioned pattern for complex flows —
# `set -e` lives in a file, not a pasted block), the file may be transient and the actual steps
# become invisible. This recorder closes that blind spot: it appends each executed script's content
# to a local audit log the moment before it runs.
#
# Covers shell (bash/sh/zsh/dash + source/.), python (python/python2/python3), and node, plus direct
# execution in COMMAND position (argv[0] of a simple command: `./x`, `../x`, or a recognizable file
# *.sh *.py *.js *.mjs *.cjs *.ts). An argument such as `wc -l ./creds.ini` or `cp ./x.sh /y` is not
# executed, so it is never a candidate (governance#274: that heuristic copied credential files).
#
# A command WRAPPER (`env`, `timeout`, `nohup`, `time`, `exec`, `nice`, `command`, `builtin`, `xargs`,
# `sudo`, `stdbuf`) keeps command position through its own flags/option-arguments and any leading
# `env`-style VAR=val, so `timeout 5 ./x.sh` and `nohup ./x.sh` still arm/capture the real target
# (governance#274 cisa c200079: narrowing to the command word alone, with no wrapper allowance, had
# silently dropped audit coverage for exactly the long-running-script forms agents use most).
#
# Contract:
#   - Exit 0 ALWAYS. This is an audit recorder, never a gate — it must never block a tool call
#     and never fail the command (the safety gate is bash-safety-gate.sh's job).
#   - Emits NOTHING to stdout. Script content must not enter the agent context (secret-ban spirit);
#     it goes only to the on-disk log.
#   - Best-effort: file-based scripts only. Inline heredocs (`bash <<EOF … EOF`) are already fully
#     present in the command string, so they need no capture here.
#
# Secrets (governance#274): the content of a `source`/`.` target (dotenv files are sourced, not run)
# and of any file whose name is on the credential list (.env*, .envrc, *.pem, *.key, id_*, *secret*,
# *token*, credentials*, .netrc, ~/.ssh/, ~/.aws/ ...) is NEVER copied. Its record holds only
# path + sha256 + size.
#
# Log: ~/.claude/audit/scripts.log  (local-only, never transmitted). Dir 700, log and .1 are 600
# (umask 077; a chmod on every run fixes older 644 files). Retention, per the governance#274 rulings:
#   - rotate to .1 when the log is over 5MB, OR its FIRST entry's timestamp is over 30 days old
#     (not mtime: every append refreshes it). A log with content whose first timestamp is missing or
#     unparseable rotates (fail closed). An empty or whitespace-only log never rotates.
#   - one generation: rotation replaces .1 outright, no .2.
#   - .1 is deleted once its mtime is over 30 days old (it is never written after rotation), checked
#     on EVERY invocation, including one that logs nothing.
#
# bash 3.2 (governance#284): the agent hosts this hook actually runs on include macOS, whose
# /bin/bash is 3.2 (frozen there by Apple over the GPLv3 relicense). Nothing below uses `declare -A`
# (associative arrays) or `${var,,}`/`${var^^}` (case-conversion expansion) — both bash-4.0-only —
# since either one breaks capture for every candidate, on every interpreter form, the instant the
# line runs.

umask 077   # every file this hook creates is 0600 and every dir 0700, before the first write

AUDIT_DIR="$HOME/.claude/audit"
LOG="$AUDIT_DIR/scripts.log"
MAX_AGE_S=2592000   # 30 days

# .1 age cap: runs on every invocation, before any early exit (governance#274 c100156). One stat.
if [[ -f "$LOG.1" ]] && [[ -n "$(find "$LOG.1" -maxdepth 0 -mmin +$((MAX_AGE_S / 60)) 2>/dev/null)" ]]; then
  rm -f "$LOG.1" 2>/dev/null
fi
for f in "$LOG" "$LOG.1"; do [[ -f "$f" ]] && chmod 600 "$f" 2>/dev/null; done

# Claude Code delivers hook input as JSON on STDIN: {"tool_name": ..., "tool_input": {...}}. This hook
# originally read $CLAUDE_TOOL_INPUT, which the harness never sets, so every check below received an
# empty string and ALLOWED everything, silently, from the first commit. The env var is kept only as a
# fallback for a harness that still uses it.
input=""
[[ ! -t 0 ]] && input=$(cat)
# Parse with jq when present, python3 otherwise: a CI runner or a fresh machine may lack jq, and a
# parser dependency that is silently absent is exactly how this hook read nothing for months.
tool_field() {  # tool_field <json> <.path> [<.path> ...]  -> first non-empty string
  local json="$1"; shift
  if command -v jq >/dev/null 2>&1; then
    local k v
    for k in "$@"; do
      # `strings`: a non-string value is unreadable, as in the python branch. Without it jq printed an
      # array as JSON text, so one payload got two verdicts depending on which parser the host had.
      v=$(printf '%s' "$json" | jq -r "($k | strings) // empty" 2>/dev/null)
      [[ -n "$v" ]] && { printf '%s' "$v"; return 0; }
    done
  elif python3 -c '' >/dev/null 2>&1; then
    printf '%s' "$json" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for k in sys.argv[1:]:
    v = d
    for p in k.strip(".").split("."):
        v = v.get(p) if isinstance(v, dict) else None
    if isinstance(v, str) and v:
        sys.stdout.write(v)
        break
' "$@"
  fi
}
is_json() {
  if command -v jq >/dev/null 2>&1; then printf '%s' "$1" | jq -e . >/dev/null 2>&1
  else printf '%s' "$1" | python3 -c 'import json,sys; json.load(sys.stdin)' >/dev/null 2>&1; fi
}
cmd=$(tool_field "$input" .tool_input.command .toolInput.command)
[[ -z "$cmd" && -n "${CLAUDE_TOOL_INPUT:-}" ]] && cmd=$(tool_field "$CLAUDE_TOOL_INPUT" .command)
[[ -z "$cmd" ]] && exit 0

# --- Extract candidate script paths ------------------------------------------------------------
# Cases: interpreter invocation (`bash|sh|zsh|dash|python|python3|node` + optional flags + file),
# sourcing (`source file` / `. file`, recorded hash-only), and direct execution of the command word
# (`./x`, `../x`, any recognizable script file). Command separators (; | & ( ) newline) reset the
# command position; redirections (< >) are flattened to spaces.
#
# `cand_src[]` is a plain indexed array, parallel to `candidates[]` by position (1 = this candidate
# came from source/'.', hash-only): no associative array anywhere in this hook (governance#284).
#
# A WRAPPER word (env, timeout, nohup, time, exec, nice, command, builtin, xargs, sudo, stdbuf) does
# not itself occupy command position: `wrap` names the current wrapper (if any) while still looking
# for its real target, `wrap_pos_pending` marks a required positional argument before the target
# (only `timeout`'s DURATION today), and `wrap_arg_pending` marks that the PREVIOUS token was a flag
# of `wrap` known to take a following value (so that value is skipped too, not mistaken for the
# target). None of this is a safety boundary — it is a best-effort widening of what counts as "the
# command actually run", same spirit as the direct-exec heuristic above.
declare -a candidates=()
declare -a cand_src=()
armed=0; armed_src=0; cmdpos=1
wrap=""; wrap_pos_pending=0; wrap_arg_pending=0
for tok in $(printf '%s\n' "$cmd" | tr ';|&()\n<>' ';;;;;;  ' | sed 's/;/ ; /g'); do
  if [[ "$tok" == ";" ]]; then
    cmdpos=1; armed=0; wrap=""; wrap_pos_pending=0; wrap_arg_pending=0
    continue
  fi
  if [[ $armed -eq 1 ]]; then
    [[ "$tok" == -* ]] && continue      # skip interpreter flags (bash -x foo.sh, python3 -u x.py), stay armed
    candidates+=("$tok")
    if [[ $armed_src -eq 1 ]]; then cand_src+=(1); else cand_src+=(0); fi
    armed=0
    continue
  fi
  if [[ $cmdpos -eq 1 ]]; then
    [[ "$tok" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] && continue   # a leading VAR=val (bare, or after env) keeps command position

    # A shell RESERVED WORD puts the NEXT word in command position too (coa c200404 D1): command
    # position follows shell GRAMMAR, not a growing list of punctuation. `if true; then bash x.sh; fi`,
    # `for f in a; do bash x.sh; done`, `while cond; do x.sh; done`, `! bash x.sh` and `{ bash x.sh; }`
    # were silently dropped once the B1 fix confined arming to command position, because none of these
    # words are a separator the earlier `tr`/`sed` pass already splits on. Takes priority over any
    # in-progress wrapper: a reserved word is always a fresh command boundary.
    if [[ "$tok" =~ ^(if|then|elif|else|do|while|until)$ || "$tok" == "!" || "$tok" == "{" ]]; then
      wrap=""; wrap_pos_pending=0; wrap_arg_pending=0
      continue
    fi

    if [[ $wrap_pos_pending -eq 1 && "$tok" != -* ]]; then
      wrap_pos_pending=0; continue   # timeout's DURATION: positional, not the target
    fi
    if [[ -n "$tok" && "$tok" == -* ]]; then
      if [[ -n "$wrap" ]]; then
        case "$wrap $tok" in   # flags of a wrapper that take a separate value: skip that value too
          "nice -n"|"sudo -u"|"sudo -g"|"sudo -h"|"sudo -r"|"sudo -t"|"sudo -p"|"sudo -R"|"sudo -C"|"sudo -D"|"sudo -U"| \
          "xargs -I"|"xargs -n"|"xargs -P"|"xargs -L"|"xargs -d"|"xargs -s"|"xargs -a"|"xargs -E"| \
          "stdbuf -i"|"stdbuf -o"|"stdbuf -e"|"timeout -k"|"timeout -s"|"env -u"|"env -C")
            wrap_arg_pending=1 ;;
        esac
        continue   # a wrapper's own flag never the target itself
      fi
      cmdpos=0; continue
    fi
    if [[ $wrap_arg_pending -eq 1 ]]; then
      wrap_arg_pending=0; continue   # the value belonging to the wrapper flag just seen
    fi
    if [[ -z "$wrap" ]] && [[ "$tok" =~ ^(env|timeout|nohup|time|exec|nice|command|builtin|xargs|sudo|stdbuf)$ ]]; then
      wrap="$tok"
      [[ "$tok" == timeout ]] && wrap_pos_pending=1
      continue
    fi
    wrap=""; wrap_pos_pending=0; wrap_arg_pending=0
    # `tok` is now the real target: an interpreter word arms the NEXT token, direct execution is a
    # candidate right here. Reached ONLY in command position (bare, or through a wrapper above) — an
    # interpreter name appearing as a plain ARGUMENT (`grep -n python ./x`) must never arm (coa
    # c200197 B1: matching the interpreter word unconditionally, anywhere in the command, had copied
    # the next argument's file contents whenever it merely happened to spell an interpreter's name).
    if [[ "$tok" =~ ^(bash|sh|zsh|dash|source|\.|python|python2|python3|node)$ ]]; then
      armed=1; cmdpos=0
      if [[ "$tok" == source || "$tok" == . ]]; then armed_src=1; else armed_src=0; fi
      continue
    fi
    cmdpos=0
    # direct execution of the command word: a relative path, or a recognizable script file
    if [[ "$tok" == ./* || "$tok" == ../* \
          || "$tok" == *.sh || "$tok" == *.py \
          || "$tok" == *.js || "$tok" == *.mjs || "$tok" == *.cjs || "$tok" == *.ts ]]; then
      candidates+=("$tok")
      cand_src+=(0)
    fi
  fi
done

[[ ${#candidates[@]} -eq 0 ]] && exit 0

# A credential-looking PATH is hash-only even as an interpreter target (`bash ./id_rsa`): a SUPERSET
# of write-safety-gate.sh's own three secret patterns, matched the SAME WAY that hook matches them —
# against the full path, never just the basename (cisa c200381: a basename-only check missed a
# script stored under a `secrets/` or `credentials/` DIRECTORY, which is the likeliest place for an
# inline secret to live, and exactly what write-safety-gate already refuses to let an agent WRITE).
# Plus the dotfiles and extra shapes that hook doesn't cover. Lowercased with `tr`, not `${var,,}`
# (bash-4-only, governance#284).
is_secret_path() {
  local p
  p=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  # write-safety-gate's own three patterns (hooks/write-safety-gate.sh), unanchored over the path:
  [[ "$p" =~ (\.env$|\.env\.(prod|production|staging|live)|\.env\.local$) ]] && return 0
  [[ "$p" =~ (credentials|secrets|\.pem$|\.key$|\.p12$|\.pfx$|\.jks$|id_rsa|id_ed25519|\.ssh/|\.aws/|\.gcloud/) ]] && return 0
  [[ "$p" =~ (\.github/.*secret|vault\.ya?ml|\.vault-pass) ]] && return 0
  # extra: shapes write-safety-gate doesn't guard, still worth hash-only here
  [[ "$p" =~ (^|/)(\.envrc|\.netrc|\.npmrc|\.pypirc|\.pgpass)$ ]] && return 0
  [[ "$p" =~ (^|/)id_[^/]*$ ]] && return 0
  [[ "$p" =~ (creds|token) ]] && return 0
  [[ "$p" =~ (^|/)\.(gnupg|docker|kube)/ ]] && return 0
  return 1
}
sha256_of() { { shasum -a 256 "$1" 2>/dev/null || sha256sum "$1" 2>/dev/null; } | awk '{print $1; exit}'; }
# The secret check must see where a candidate REALLY lives, not just the token typed (cisa c200696):
# run from inside a `secrets/` directory, `./deploy.sh` never mentions "secrets" in its own text, and
# a symlink's own name (`./run.sh`) never mentions its target's. `realpath`/python3's realpath resolve
# every symlink in the path, including the candidate's OWN last component if it is itself a link.
# Prints NOTHING (fail closed, coa c201360 E3) when neither tool is present: a `cd -P`/`pwd -P`
# fallback only ever resolved the DIRECTORY portion, leaving a symlinked LEAF unresolved and its
# content copied on a host with neither tool -- untestable in CI either, since both ship everywhere
# this suite runs. Never reached today; the caller below treats an empty result as secret-shaped.
resolve_path() {  # resolve_path <path> -> absolute, symlink-resolved path, or EMPTY if neither tool exists
  local p="$1" r
  if command -v realpath >/dev/null 2>&1; then
    r=$(realpath "$p" 2>/dev/null) && [[ -n "$r" ]] && { printf '%s' "$r"; return; }
  fi
  if command -v python3 >/dev/null 2>&1; then
    r=$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$p" 2>/dev/null) && [[ -n "$r" ]] && { printf '%s' "$r"; return; }
  fi
}
# coa c201360 E2 (the mirror of cisa c200696; resolving must never REPLACE the typed check, only add
# to it): a link INSIDE `secrets/` pointing OUT (`secrets/link.sh` -> `../plain.sh`) has a typed path
# write-safety-gate itself would refuse to write, but a RESOLVED-only check follows the link away from
# "secrets" and wrongly copies it in full. Hash-only when EITHER side says secret: the typed token
# made absolute against $PWD (what write-safety-gate sees, no symlinks followed), OR the fully
# resolved path (what the file really is). coa c201360 E3: a candidate resolve_path cannot resolve at
# all is hash-only unconditionally, never reaching either side of that check.
candidate_is_secret() {  # candidate_is_secret <path> -> exit 0 (secret, hash-only) or 1 (not secret)
  local f="$1" resolved unresolved
  resolved=$(resolve_path "$f")
  [[ -z "$resolved" ]] && return 0
  unresolved="$f"
  [[ "$unresolved" == /* ]] || unresolved="${PWD}/${unresolved}"
  is_secret_path "$unresolved" || is_secret_path "$resolved"
}
to_epoch() {  # ISO-8601 UTC -> epoch seconds (GNU or BSD date); empty when unparseable
  local e
  e=$(date -u -d "$1" +%s 2>/dev/null || date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null)
  [[ "$e" =~ ^[0-9]+$ ]] && printf '%s' "$e"
}

# --- Record -----------------------------------------------------------------------------------
mkdir -p "$AUDIT_DIR" 2>/dev/null
chmod 700 "$AUDIT_DIR" 2>/dev/null

# Rotate, keeping one generation (mv -f replaces the old .1 outright, so there is never a .2).
# Triggers: over ~5MB; the first entry is over 30 days old; or a log with content has no parseable
# first timestamp (fail closed). An empty or whitespace-only log has nothing to age out: no rotation.
if [[ -f "$LOG" ]]; then
  rotate=0
  if [[ "$(wc -c <"$LOG" 2>/dev/null | tr -d ' ')" -gt 5242880 ]]; then
    rotate=1
  elif grep -q '[^[:space:]]' "$LOG" 2>/dev/null; then
    first=$(head -n 1 "$LOG" 2>/dev/null)
    e0=""
    [[ "$first" =~ ^=====\ ([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z)\ \| ]] \
      && e0=$(to_epoch "${BASH_REMATCH[1]}")
    if [[ -z "$e0" ]] || (( $(date -u +%s) - e0 > MAX_AGE_S )); then rotate=1; fi
  fi
  if [[ $rotate -eq 1 ]]; then
    mv -f "$LOG" "$LOG.1" 2>/dev/null
    chmod 600 "$LOG.1" 2>/dev/null
  fi
fi

ts=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)
# Dedup by an indexed array with exact comparison, not `declare -A` (bash 4+ only — the agent hosts
# this hook actually runs on include macOS, whose /bin/bash is 3.2, frozen there by Apple over the
# GPLv3 relicense) and not a space-joined string match either: candidates come from an UNQUOTED
# `for tok in $(...)` above, so pathname expansion can hand back a filename that itself contains a
# space (e.g. "my a.sh"), and a padded-string membership test (`*" $f "*`) then reads a later, truly
# distinct "a.sh" as already seen — the padding spaces around one logged entry line up with the
# padding spaces around a different, shorter one. An indexed array with per-element `==` has no
# string to bleed across entries like that; bash 3.2 has indexed arrays, only `declare -A` is the
# bash-4 feature (governance#284).
seen=()
for i in "${!candidates[@]}"; do
  f="${candidates[$i]}"
  dup=0
  for s in ${seen[@]+"${seen[@]}"}; do
    [[ "$s" == "$f" ]] && { dup=1; break; }
  done
  [[ $dup -eq 1 ]] && continue   # dedup within a single command
  seen+=("$f")
  [[ -f "$f" && -r "$f" ]] || continue   # unresolved ($VAR, missing, cd'd-away) → skip silently
  [[ -f "$LOG" ]] || { : > "$LOG"; chmod 600 "$LOG"; } 2>/dev/null
  sha=$(sha256_of "$f")
  if [[ "${cand_src[$i]}" == 1 ]] || candidate_is_secret "$f"; then
    why=credential-name; [[ "${cand_src[$i]}" == 1 ]] && why=sourced
    size=$(wc -c <"$f" 2>/dev/null | tr -d ' ')
    {
      echo "===== ${ts} | cwd=${PWD} | script=${f} | sha256=${sha} | size=${size} | content withheld (${why}) ====="
      echo
    } >> "$LOG" 2>/dev/null
    continue
  fi
  {
    echo "===== ${ts} | cwd=${PWD} | script=${f} | sha256=${sha} ====="
    cat "$f"
    echo "===== end ${f} ====="
    echo
  } >> "$LOG" 2>/dev/null
done

exit 0
