#!/usr/bin/env bash
# tests/script-audit.test.sh — hooks/script-audit.sh: a PreToolUse[Bash] AUDIT recorder.
#
# This hook never blocks (contract: exit 0 always, nothing to stdout — the script content must not
# re-enter the agent context). So the property worth pinning is not "did it refuse" but "did it
# actually capture the right file, and only the right file, into the log" — every interpreter form,
# every recognised extension, dedup, rotation, and the legacy env-var fallback this whole hook family
# shares with bash-safety-gate.sh (hook-input.test.sh covers that fallback only for the safety gates,
# not for this one).

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/hooks/script-audit.sh"
[[ -x "$HOOK" ]] || { echo "FAIL: $HOOK missing or not executable"; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()  { echo "  ✅ $1"; pass=$((pass+1)); }
bad() { echo "  ❌ $1"; fail=$((fail+1)); }

# Harness-shaped stdin: {"tool_name":"Bash","tool_input":{"command":"..."}}
bash_json() { printf '{"tool_name":"Bash","tool_input":{"command":%s}}' "$(python3 -c 'import json,sys;print(json.dumps(sys.argv[1]))' "$1")"; }

run() {  # run <home> <command-string> -> rc; stdout/stderr captured to $TMP/out,$TMP/err
  local home="$1" cmd="$2"
  bash_json "$cmd" | HOME="$home" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"
  echo $?
}
logged() { grep -qF "$2" "$1/.claude/audit/scripts.log" 2>/dev/null; }  # logged <home> <marker>

echo "script-audit"

# --- every interpreter form individually, not just bash -----------------------------------------
n=0
for interp in bash sh zsh dash python python2 python3 node; do
  n=$((n+1))
  h="$TMP/home-interp-$n"; mkdir -p "$h"
  f="$TMP/job-$n.task"; printf 'marker-interp-%s\n' "$interp" > "$f"
  rc=$(run "$h" "$interp $f")
  [ "$rc" = 0 ] && logged "$h" "marker-interp-$interp" \
    && ok "interpreter '$interp <file>': captured" \
    || bad "interpreter '$interp <file>': NOT captured (rc=$rc)"
done

# --- source / '.' dot-sourcing: RECORDED, but hash-only (governance#274) ---------------------------
# A sourced file is how dotenv secrets get loaded, so its content is never copied: the record names
# the path with its sha256 and size, and the body stays out of the log.
for interp in source .; do
  n=$((n+1))
  h="$TMP/home-src-$n"; mkdir -p "$h"
  f="$TMP/job-$n.task"; printf 'marker-source-%s\n' "$n" > "$f"
  rc=$(run "$h" "$interp $f")
  [ "$rc" = 0 ] && logged "$h" "script=$f | sha256=" && logged "$h" "content withheld (sourced)" \
    && ! logged "$h" "marker-source-$n" \
    && ok "'$interp <file>' (dot-sourcing): recorded hash-only, content not copied" \
    || bad "'$interp <file>' not recorded hash-only (rc=$rc)"
done

# --- an interpreter FLAG does not break arming: 'bash -x foo.sh' still captures foo.sh -----------
h="$TMP/home-flag"; mkdir -p "$h"
f="$TMP/flagged.sh"; echo 'marker-flag' > "$f"
rc=$(run "$h" "bash -x $f")
[ "$rc" = 0 ] && logged "$h" "marker-flag" \
  && ok "an interpreter flag (bash -x foo.sh) does not break capture" \
  || bad "a flagged invocation was not captured"

# --- bash 3.2 compatibility (governance#284) -----------------------------------------------------
# This hook runs on macOS, whose /bin/bash is 3.2 (frozen there since the GPLv3 relicense) — not just
# on the Linux CI runner. CI has no bash 3.2 binary, so this is a STATIC check of the hook's own
# source, not a literal run under bash 3.2 semantics. Real runs of this suite under /bin/bash 3.2.57
# with a BSD PATH are on record in the PR reviews (governance#312 c109259, c105323); this check keeps
# the one hard blocker out between such runs. `declare -A`
# (associative arrays) is bash-4.0-only; on bash 3.2 it is a hard "invalid option" error, and every
# candidate reached after that line in the script was never captured — the measured symptom
# (interpreter forms "NOT captured" on macOS) for every form, because the broken line runs once,
# before the per-candidate loop, regardless of which interpreter triggered it.
if grep -vE '^[[:space:]]*#' "$HOOK" | grep -qE '\bdeclare[[:space:]]+-A\b'; then
  bad "no bash-4-only construct in the hook (found \`declare -A\` — bash 3.2 cannot run this line at all)"
else
  ok "no bash-4-only construct in the hook (\`declare -A\`, bash 3.2's one hard blocker here, is absent)"
fi
# `${var,,}` / `${var^^}` (case-conversion expansion) is also bash-4.0-only; governance#274's secret-path
# check used it for case-insensitive matching (reconciled here per governance#284's bash-4 note) and must
# stay on a `tr` fallback instead.
if grep -vE '^[[:space:]]*#' "$HOOK" | grep -qE '\$\{[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?(,,|\^\^)'; then
  bad "no bash-4-only case-conversion expansion in the hook (found \${var,,} or \${var^^} — bash 3.2 cannot run this)"
else
  ok "no bash-4-only case-conversion expansion in the hook (\${var,,}/\${var^^}, also bash-3.2-incompatible, absent)"
fi

# --- direct execution and bare recognisable extensions, one per extension -----------------------
for ext in sh py js mjs cjs ts; do
  n=$((n+1))
  h="$TMP/home-ext-$n"; mkdir -p "$h"
  f="$TMP/direct-$n.$ext"; printf 'marker-ext-%s\n' "$ext" > "$f"
  rc=$(run "$h" "$f")
  [ "$rc" = 0 ] && logged "$h" "marker-ext-$ext" \
    && ok "direct execution of a bare '.$ext' file: captured" \
    || bad "direct execution of a bare '.$ext' file NOT captured"
done

# --- the literal './' and '../' prefixes specifically (relative direct execution) -----------------
h="$TMP/home-relprefix"; mkdir -p "$h" "$TMP/reldir/sub"
echo 'marker-relself' > "$TMP/reldir/self.sh"
echo 'marker-relparent' > "$TMP/reldir/parent.sh"
rc=$( (cd "$TMP/reldir" && bash_json "./self.sh" | HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"); echo $? )
[ "$rc" = 0 ] && logged "$h" "marker-relself" \
  && ok "'./self.sh' (relative, same dir): captured" || bad "'./self.sh' NOT captured"
rc=$( (cd "$TMP/reldir/sub" && bash_json "../parent.sh" | HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"); echo $? )
[ "$rc" = 0 ] && logged "$h" "marker-relparent" \
  && ok "'../parent.sh' (relative, parent dir): captured" || bad "'../parent.sh' NOT captured"

# --- an UNRECOGNISED extension is never captured (control) ---------------------------------------
h="$TMP/home-unrec"; mkdir -p "$h"
f="$TMP/plain.txt"; echo 'marker-unrec' > "$f"
rc=$(run "$h" "./$f")
[ "$rc" = 0 ] && ! logged "$h" "marker-unrec" \
  && ok "an unrecognised extension (.txt) is never captured" \
  || bad "an unrecognised extension was captured"

# --- command WRAPPERS keep command position (cisa c200079 send-back on PR 461, governance#274) ---
# Narrowing capture to the command word alone had silently dropped coverage for a script run through
# a wrapper: `timeout 5 ./x.sh`, `nohup ./x.sh &` and similar are common agent forms for long-running
# or backgrounded work, exactly where losing the audit trail matters most.
wrap_cases=(
  "env:env FOO=1 __T__"
  "timeout:timeout 5 __T__"
  "nohup:nohup __T__"
  "time:time __T__"
  "exec:exec __T__"
  "nice:nice -n 10 __T__"
  "command:command __T__"
  "builtin:builtin __T__"
  "xargs:xargs __T__"
  "sudo:sudo -u someone __T__"
  "stdbuf (attached mode):stdbuf -oL __T__"
  "stdbuf (separate mode):stdbuf -o L __T__"
)
for spec in "${wrap_cases[@]}"; do
  n=$((n+1))
  wname="${spec%%:*}"; tmpl="${spec#*:}"
  h="$TMP/home-wrap-$n"; mkdir -p "$h"
  f="$TMP/wrap-$n.sh"; printf 'marker-wrap-%s\n' "$n" > "$f"
  wcmd="${tmpl/__T__/$f}"
  rc=$(run "$h" "$wcmd")
  [ "$rc" = 0 ] && logged "$h" "marker-wrap-$n" \
    && ok "wrapper '$wname' ('$wcmd'): target still captured" \
    || bad "wrapper '$wname' ('$wcmd'): target NOT captured (rc=$rc)"
done

# --- a credential-named target reached THROUGH a wrapper stays hash-only (same contract as direct) --
h="$TMP/home-wrap-cred"; mkdir -p "$h"
f="$TMP/wrap-creds.sh"; printf 'FAKEKEY=CANARYqpWRAP\n' > "$f"
rc=$(run "$h" "sudo -u someone $f")
[ "$rc" = 0 ] && ! logged "$h" "CANARYqpWRAP" && logged "$h" "script=$f" \
  && logged "$h" "content withheld (credential-name)" \
  && ok "a credential-named target reached through a wrapper ('sudo -u someone <file>') stays hash-only" \
  || bad "a credential-named target through a wrapper leaked its content"

# --- mutant: the wrapper word list emptied must fail a NAMED test, not just "fewer things logged" --
# (every dynamic wrapper case above already goes red under this mutant too; this one names the cause.)
if grep -qE '\(env\|timeout\|nohup\|time\|exec\|nice\|command\|builtin\|xargs\|sudo\|stdbuf\)' "$HOOK"; then
  ok "the command-wrapper word list is present in the hook (env/timeout/nohup/time/exec/nice/command/builtin/xargs/sudo/stdbuf)"
else
  bad "the command-wrapper word list is missing from the hook (wrapper audit coverage silently gone)"
fi

# --- a wrapped interpreter invocation still arms correctly: 'timeout 5 bash x.sh' captures x.sh -----
h="$TMP/home-wrap-interp"; mkdir -p "$h"
f="$TMP/wrap-interp.sh"; echo 'marker-wrap-interp' > "$f"
rc=$(run "$h" "timeout 5 bash $f")
[ "$rc" = 0 ] && logged "$h" "marker-wrap-interp" \
  && ok "'timeout 5 bash <file>': the wrapped interpreter form still captures" \
  || bad "'timeout 5 bash <file>' was not captured"

# --- a non-wrapper leading word (an ordinary command) still yields no candidate (control) ----------
h="$TMP/home-wrap-control"; mkdir -p "$h"
f="$TMP/wrap-control.sh"; echo 'marker-wrap-control' > "$f"
rc=$(run "$h" "grep foo $f")
[ "$rc" = 0 ] && ! logged "$h" "marker-wrap-control" \
  && ok "an ordinary command ('grep foo <file>') is not mistaken for a wrapper: no candidate" \
  || bad "an ordinary leading word was mistaken for a wrapper"

# --- D1 (coa c200404, PR 461's LOOP CAP direction): command position follows shell GRAMMAR, not a
#     growing word list -- the word after a shell RESERVED WORD (if/then/elif/else/do/while/until/!/{)
#     is in command position too, the same as after a wrapper. A detector-superset check against
#     MAIN's hook (which has no position restriction at all, so it captures unconditionally): this
#     head must record at least what main does, for every shape here except the already-fixed B1
#     argument shapes, where narrowing IS the point.
MAIN_HOOK="$TMP/main-hook.sh"
if git -C "$ROOT" show origin/main:hooks/script-audit.sh > "$MAIN_HOOK" 2>/dev/null && [ -s "$MAIN_HOOK" ]; then
  chmod +x "$MAIN_HOOK"
  run_on() {  # run_on <hook> <home> <command-string> -> rc
    local hook="$1" home="$2" cmd="$3"
    bash_json "$cmd" | HOME="$home" env -u CLAUDE_TOOL_INPUT bash "$hook" >"$TMP/out" 2>"$TMP/err"
    echo $?
  }
  sup_against_main=(
    "if true; then bash __T__; fi"
    "for x in a; do bash __T__; done"
    "while false; do __T__; done"
    "! bash __T__"
    "{ bash __T__; }"
    "true && bash __T__"
    "x=\$(bash __T__)"
  )
  for tmpl in "${sup_against_main[@]}"; do
    n=$((n+1))
    hmain="$TMP/home-supmain-$n"; hhead="$TMP/home-suphead-$n"; mkdir -p "$hmain" "$hhead"
    f="$TMP/supmain-$n.sh"; printf 'marker-supmain-%s\n' "$n" > "$f"
    cmd="${tmpl/__T__/$f}"
    run_on "$MAIN_HOOK" "$hmain" "$cmd" >/dev/null
    run_on "$HOOK" "$hhead" "$cmd" >/dev/null
    main_hit=0; logged "$hmain" "marker-supmain-$n" && main_hit=1
    head_hit=0; logged "$hhead" "marker-supmain-$n" && head_hit=1
    if [ "$main_hit" = 1 ] && [ "$head_hit" = 0 ]; then
      bad "detector-superset: '$cmd' -- main recorded it, this head did not (head is NOT a superset of main)"
    else
      ok "detector-superset: '$cmd' -- head records at least what main does"
    fi
  done
else
  bad "detector-superset against main: NOT CHECKED (could not read origin/main:hooks/script-audit.sh)"
fi

# --- B1 (coa c200197, PR 461 r3): an interpreter word only ARMS in COMMAND POSITION, never as a
#     plain ARGUMENT. Before this fix the interpreter regex matched the token ANYWHERE in the
#     command, so an ordinary command whose argument merely CONTAINED an interpreter word copied
#     that argument's file into the log in full.
b1_cases=(
  "grep -n python __T__"
  "grep -c node __T__"
  "echo sh __T__"
)
for spec in "${b1_cases[@]}"; do
  n=$((n+1))
  h="$TMP/home-b1-$n"; mkdir -p "$h"
  f="$TMP/b1-$n.conf"; printf 'marker-b1-%s\n' "$n" > "$f"
  bcmd="${spec/__T__/$f}"
  rc=$(run "$h" "$bcmd")
  [ "$rc" = 0 ] && ! logged "$h" "marker-b1-$n" && ! logged "$h" "script=$f " \
    && ok "'$bcmd': the interpreter word is an ARGUMENT here, not command position -- no record at all" \
    || bad "'$bcmd': an interpreter word as a plain argument wrongly armed capture"
done

# --- B2 (coa c200197): the command-position guard itself, isolated from the name list. A3/A4 above
#     use creds.ini, whose content the name list hides either way, so a mutant that removes the
#     cmdpos==1 guard entirely cannot be told apart from a working guard by their output alone. A
#     PLAIN, non-secret-shaped name used only as an ARGUMENT must leave NO record at all.
h="$TMP/home-b2-wc"; mkdir -p "$h"
f="$TMP/b2-plain.sh"; printf 'marker-b2-plain\n' > "$f"
rc=$(run "$h" "wc -l $f")
[ "$rc" = 0 ] && ! logged "$h" "marker-b2-plain" && ! logged "$h" "script=$f " \
  && ok "'wc -l <plain file>' (an ARGUMENT, not creds-named): no record at all" \
  || bad "'wc -l <plain file>' produced a record (command-position guard not isolated from the name list)"
h="$TMP/home-b2-cp"; mkdir -p "$h"
f="$TMP/b2-plain2.sh"; printf 'marker-b2-plain2\n' > "$f"
rc=$(run "$h" "cp $f $TMP/b2-dst")
[ "$rc" = 0 ] && ! logged "$h" "marker-b2-plain2" && ! logged "$h" "script=$f " \
  && ok "'cp <plain file> <dst>' (an ARGUMENT, not creds-named): no record at all" \
  || bad "'cp <plain file> <dst>' produced a record (command-position guard not isolated from the name list)"

# --- B3 (coa c200197 + cos addendum): the secret-name list is a SUPERSET of write-safety-gate's own
#     list. Read BOTH patterns from their LIVE source (not copied into this test) and prove, for a
#     representative instance of every alternative write-safety-gate blocks, that (a) write-safety-
#     gate's own pattern really does match it (the representative is honest) and (b) script-audit's
#     is_secret_path keeps it hash-only too. coa's finding (prod.env, app.env, .git-credentials,
#     vault.yml/vault.yaml slipping through here) is exactly the drift this would have caught.
WSG="$ROOT/hooks/write-safety-gate.sh"
pat_before() { grep -B1 -F "$2" "$1" 2>/dev/null | head -1 | sed -E "s/^[^']*'(.*)'.*/\1/"; }
env_pat=$(pat_before "$WSG" "deny env-file-write")
cred_pat=$(pat_before "$WSG" "deny credential-file-write")
ci_pat=$(pat_before "$WSG" "deny ci-secret-write")
if [[ -z "$env_pat" || -z "$cred_pat" || -z "$ci_pat" ]]; then
  bad "could not read write-safety-gate's 3 secret patterns from its live source (fix the extraction, not the claim)"
else
  # cisa c200381: write-safety-gate matches these anywhere in the PATH, so a representative must
  # include a secret-named DIRECTORY with an innocent basename (secrets/deploy.sh), not just a
  # secret-named file -- a basename-only check passes every earlier representative here while still
  # missing exactly this case.
  # coa c200404 D2: the representative set must include a directory component (secrets/, credentials/
  # -- already above) AND a PREFIXED form (ci-vault.yml, my_id_rsa.sh) -- a name that merely CONTAINS
  # the shape, not just a bare match of it.
  sup_reps=( "prod.env" "app.env" "x.env.prod" "x.env.production" "x.env.staging" "x.env.local" \
             ".git-credentials" "app-secrets.json" "x.pem" "x.key" "x.p12" "x.pfx" "x.jks" \
             "id_rsa" "id_ed25519" "a/.ssh/b" "a/.aws/b" "a/.gcloud/b" "my_id_rsa.sh" \
             "secrets/deploy.sh" "ops/secrets/rotate.sh" "credentials/run.py" "id_rsa_backup/run.sh" \
             ".github/secrets/deploy.yml" "vault.yml" "vault.yaml" ".vault-pass" \
             "myvault.yml" "prod-vault.yaml" "x.vault-pass" "ci-vault.yml" )
  sup_ci=(    0 0 0 0 0 0   1 1 1 1 1 1 1 1 1 1 1 1 1   1 1 1 1   0 0 0 0   0 0 0 0 )
  sup_pat=(   "$env_pat" "$env_pat" "$env_pat" "$env_pat" "$env_pat" "$env_pat" \
              "$cred_pat" "$cred_pat" "$cred_pat" "$cred_pat" "$cred_pat" "$cred_pat" "$cred_pat" \
              "$cred_pat" "$cred_pat" "$cred_pat" "$cred_pat" "$cred_pat" "$cred_pat" \
              "$cred_pat" "$cred_pat" "$cred_pat" "$cred_pat" \
              "$ci_pat" "$ci_pat" "$ci_pat" "$ci_pat" \
              "$ci_pat" "$ci_pat" "$ci_pat" "$ci_pat" )
  for i in "${!sup_reps[@]}"; do
    n=$((n+1))
    rp="${sup_reps[$i]}"; pat="${sup_pat[$i]}"
    matched=1
    if [ "${sup_ci[$i]}" = 1 ]; then
      printf '%s' "$rp" | grep -qiE "$pat" || matched=0
    else
      printf '%s' "$rp" | grep -qE "$pat" || matched=0
    fi
    if [ "$matched" = 0 ]; then
      bad "superset check: '$rp' does not even match write-safety-gate's own pattern (fix the representative, not the hook)"
      continue
    fi
    h="$TMP/home-sup-$n"; mkdir -p "$h/w/$(dirname "$rp")"
    f="$h/w/$rp"
    printf 'FAKEKEY=CANARYqpSUP%s\n' "$n" > "$f"
    rc=$( (cd "$h/w" && bash_json "bash $rp" | HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"); echo $? )
    [ "$rc" = 0 ] && ! logged "$h" "CANARYqpSUP$n" && logged "$h" "content withheld (credential-name)" \
      && ok "superset: '$rp' (on write-safety-gate's own list) is ALSO hash-only in script-audit" \
      || bad "superset BROKEN: '$rp' is on write-safety-gate's list but script-audit did not treat it as secret"
  done
fi

# --- cisa c200696: the secret check sees where a candidate REALLY lives, not the token typed -------
# `is_secret_path` on the TYPED token missed both: run from inside a `secrets/` directory, a bare
# `./deploy.sh` never mentions "secrets" in its own text; a symlink's own name never mentions its
# target's. Resolving to the absolute, symlink-resolved path before the check closes both.
#
# coa c201360 E1: the fixture ROOTS below must not themselves look secret-shaped, or a change that
# only makes the path absolute (never actually following a symlink) would still pass by accident --
# exactly how a mutant disabling real resolution survived against the old fixture names
# (home-cwd-secrets, home-symlink-secrets), which put "secrets" in the HOME path itself. Asserted
# directly against the hook's own is_secret_path, sourced out of the hook file as written.
is_secret_path_standalone() {  # is_secret_path_standalone <path> -> exit 0 (secret) or 1 (not), same as the hook's own
  bash -c "$(sed -n '/^is_secret_path() {/,/^}/p' "$HOOK"); is_secret_path \"\$1\"" _ "$1"
}
h="$TMP/home-cwd-plain1"; mkdir -p "$h/w/secrets"
if is_secret_path_standalone "$h"; then
  bad "fixture root '$h' wrongly looks secret-shaped on its own -- rename it (E1)"
else
  ok "fixture root '$h' is NOT secret-shaped itself, so the pass below is not an accident"
fi
printf 'FAKEKEY=CANARYqpCWD\n' > "$h/w/secrets/deploy.sh"
rc=$( (cd "$h/w/secrets" && bash_json "./deploy.sh" | HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"); echo $? )
[ "$rc" = 0 ] && ! logged "$h" "CANARYqpCWD" && logged "$h" "content withheld (credential-name)" \
  && ok "cwd inside secrets/, './deploy.sh' (a typed token that never says 'secrets'): hash-only" \
  || bad "cwd inside secrets/, './deploy.sh': the canary leaked (typed-path check, not the resolved path)"

h="$TMP/home-link-plain2"; mkdir -p "$h/w/secrets"
if is_secret_path_standalone "$h"; then
  bad "fixture root '$h' wrongly looks secret-shaped on its own -- rename it (E1)"
else
  ok "fixture root '$h' is NOT secret-shaped itself, so the pass below is not an accident"
fi
printf 'FAKEKEY=CANARYqpLINK\n' > "$h/w/secrets/x.sh"
ln -s secrets/x.sh "$h/w/run.sh"
rc=$( (cd "$h/w" && bash_json "./run.sh" | HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"); echo $? )
[ "$rc" = 0 ] && ! logged "$h" "CANARYqpLINK" && logged "$h" "content withheld (credential-name)" \
  && ok "'./run.sh' symlinked to secrets/x.sh (the LINK's own name never says 'secrets'): hash-only" \
  || bad "'./run.sh' -> secrets/x.sh: the canary leaked (checked the link's name, not its target)"

# --- coa c201360 E2 (the mirror of c200696; a regression resolving can introduce on its own): a link
#     INSIDE secrets/ that points OUT must still be hash-only. The TYPED path says "secrets" (and is
#     exactly what write-safety-gate itself would refuse to write), but the RESOLVED path escapes to a
#     plain file outside it -- resolving must ADD a check, never REPLACE the typed one. From both the
#     cwd the link is reached from AND from inside secrets/ itself.
h="$TMP/home-outlink1"; mkdir -p "$h/w/secrets"
printf 'FAKEKEY=CANARYqpOUT1\n' > "$h/w/plain.sh"
ln -s ../plain.sh "$h/w/secrets/link.sh"
rc=$( (cd "$h/w" && bash_json "bash secrets/link.sh" | HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"); echo $? )
[ "$rc" = 0 ] && ! logged "$h" "CANARYqpOUT1" && logged "$h" "content withheld (credential-name)" \
  && ok "a link INSIDE secrets/ pointing OUT (secrets/link.sh -> ../plain.sh), from cwd w: still hash-only" \
  || bad "secrets/link.sh -> ../plain.sh (cwd w): the canary leaked (resolving REPLACED the typed check)"

h="$TMP/home-outlink2"; mkdir -p "$h/w/secrets"
printf 'FAKEKEY=CANARYqpOUT2\n' > "$h/w/plain.sh"
ln -s ../plain.sh "$h/w/secrets/link.sh"
rc=$( (cd "$h/w/secrets" && bash_json "bash link.sh" | HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"); echo $? )
[ "$rc" = 0 ] && ! logged "$h" "CANARYqpOUT2" && logged "$h" "content withheld (credential-name)" \
  && ok "a link INSIDE secrets/ pointing OUT, from cwd secrets/ itself: still hash-only" \
  || bad "secrets/link.sh -> ../plain.sh (cwd secrets/): the canary leaked (resolving REPLACED the typed check)"

# --- coa c201360 E3: when neither realpath nor python3's realpath can resolve a candidate at all,
#     FAIL CLOSED -- hash-only, unconditionally, never falling through to copy its content on the
#     unproven assumption it is safe. A custom PATH shadows realpath (always fails) and python3 (fails
#     ONLY the os.path.realpath call, so the hook's own JSON parsing -- which also needs python3 here,
#     since this sandbox has no jq -- keeps working; only path RESOLUTION is unavailable).
NORP="$TMP/no-realpath-bin"; mkdir -p "$NORP"
printf '#!/bin/sh\nexit 1\n' > "$NORP/realpath"; chmod +x "$NORP/realpath"
REALPY="$(command -v python3)"
cat > "$NORP/python3" <<SH
#!/bin/sh
for a in "\$@"; do
  case "\$a" in
    *os.path.realpath*) exit 1 ;;
  esac
done
exec "$REALPY" "\$@"
SH
chmod +x "$NORP/python3"
h="$TMP/home-e3-failclosed"; mkdir -p "$h/w"
printf 'FAKEKEY=CANARYqpE3\n' > "$h/w/target.sh"
rc=$( (cd "$h/w" && bash_json "bash target.sh" | HOME="$h" env -u CLAUDE_TOOL_INPUT PATH="$NORP:$PATH" bash "$HOOK" >"$TMP/out" 2>"$TMP/err"); echo $? )
[ "$rc" = 0 ] && ! logged "$h" "CANARYqpE3" && logged "$h" "content withheld (credential-name)" \
  && ok "neither realpath nor python3 can resolve the path: hash-only, fail closed (E3)" \
  || bad "with resolution unavailable, the canary leaked instead of failing closed (E3)"

# --- a file that does not resolve (missing, or an unexpanded var) is skipped SILENTLY ------------
h="$TMP/home-missing"; mkdir -p "$h"
rc=$(run "$h" "bash $TMP/does-not-exist.sh")
[ "$rc" = 0 ] && [ ! -s "$TMP/out" ] && ! logged "$h" "" \
  && ok "a missing file is skipped silently (exit 0, nothing logged, nothing printed)" \
  || bad "a missing file was not skipped cleanly (rc=$rc)"

# --- a file that EXISTS but is not READABLE is skipped silently (distinct from "missing") --------
# Checked by the ABSENCE OF A LOG ENTRY ENTIRELY (not just the marker text): without the -r check,
# shasum/cat both fail on the unreadable file, but the header/footer lines still get written around
# the empty content — a malformed entry, not nothing. "no marker text" alone cannot tell that apart
# from "no entry at all", so this asserts the stronger, correct claim: `script=<path>` never appears.
# Root ignores mode bits (CAP_DAC_OVERRIDE), so chmod 000 alone hides nothing from it, and CI runs
# the suites as root. Under root the hook runs with those capabilities dropped: still uid 0 and still
# the owner of $TMP, but now the owner bits (000) apply. The probe proves the file is unreadable to
# the hook before the case counts; a probe that cannot run reports NOT CHECKED as a failure.
nodac=()
[ "$(id -u)" = 0 ] && nodac=(setpriv --inh-caps=-dac_override,-dac_read_search \
                                     --bounding-set=-dac_override,-dac_read_search --)
h="$TMP/home-unreadable"; mkdir -p "$h"
f="$TMP/unreadable.sh"; echo 'marker-unreadable' > "$f"; chmod 000 "$f"
probe=$(${nodac[@]+"${nodac[@]}"} bash -c '[[ -r "$1" ]] && echo readable || echo unreadable' _ "$f" 2>/dev/null)
if [ "$probe" != unreadable ]; then
  bad "could not make a file unreadable to the hook (uid $(id -u), probe: '${probe:-did not run}'): the -r leg is NOT CHECKED"
else
  rc=$(bash_json "bash $f" | HOME="$h" env -u CLAUDE_TOOL_INPUT ${nodac[@]+"${nodac[@]}"} bash "$HOOK" >"$TMP/out" 2>"$TMP/err"; echo $?)
  [ "$rc" = 0 ] && ! grep -qF "script=$f " "$h/.claude/audit/scripts.log" 2>/dev/null \
    && ok "a file that exists but is not readable gets NO log entry at all, not a malformed one" \
    || bad "an unreadable file produced a log entry (or the hook misbehaved)"
fi
chmod 644 "$f"  # restore so the trap's rm -rf can clean it up without a permission fight

# --- separators split multiple commands in ONE call, both captured ------------------------------
h="$TMP/home-multi"; mkdir -p "$h"
f1="$TMP/multi1.sh"; echo 'marker-multi-1' > "$f1"
f2="$TMP/multi2.sh"; echo 'marker-multi-2' > "$f2"
rc=$(run "$h" "bash $f1; bash $f2")
[ "$rc" = 0 ] && logged "$h" "marker-multi-1" && logged "$h" "marker-multi-2" \
  && ok "two commands separated by ';' both captured in one call" \
  || bad "a multi-command line did not capture both scripts"

# --- dedup: the SAME file twice in one command logs it only ONCE ---------------------------------
h="$TMP/home-dedup"; mkdir -p "$h"
f="$TMP/dedup.sh"; echo 'marker-dedup' > "$f"
rc=$(run "$h" "bash $f; bash $f")
n_logged=$(grep -c "script=$f " "$h/.claude/audit/scripts.log" 2>/dev/null || echo 0)
[ "$rc" = 0 ] && [ "$n_logged" = 1 ] \
  && ok "the same file cited twice in one command is logged exactly once (dedup)" \
  || bad "dedup failed: logged $n_logged time(s), expected 1"

# --- dedup does not confuse a SPACED filename with a shorter, distinct one (CISA send-back,
#     governance#284 c105838): candidates come from an unquoted `for tok in $(...)`, so pathname
#     expansion on a bare glob can hand back a filename containing a space as ONE token. A dedup
#     keyed on a padded string match (`*" $f "*`) then reads the padding around a longer logged
#     name as also matching a shorter, different name — here, "my a.sh" getting logged makes a
#     later, truly distinct "a.sh" read as already-seen and get silently skipped. Two SEPARATE
#     `bash <file>` statements, not two words of one command: governance#274 narrowed capture to
#     the command word only, so a second bare filename would just be an argument, never a candidate.
h="$TMP/home-dedup-space"; mkdir -p "$h"
d="$TMP/space-dir"; mkdir -p "$d"
printf 'marker-space-long\n' > "$d/my a.sh"
printf 'marker-space-short\n' > "$d/a.sh"
rc=$(cd "$d" && run "$h" "bash my*.sh; bash a.sh")
[ "$rc" = 0 ] && logged "$h" "marker-space-long" && logged "$h" "marker-space-short" \
  && ok "a glob-expanded filename with a space does not mask a later, distinct shorter filename" \
  || bad "a spaced filename's dedup entry masked a distinct later candidate (CISA governance#284)"

# --- dedup compares EXACTLY, never as a pattern (coa governance#312 c109259, mutant M4): with an
#     unquoted RHS, `[[ "$s" == $f ]]` treats a candidate named "a?.sh" as a glob, so an earlier
#     "ab.sh" in `seen` matches it and the distinct file "a?.sh" is silently dropped from the audit.
#     Two separate statements, for the same command-position reason as above. --------------------
h="$TMP/home-dedup-pattern"; mkdir -p "$h"
d="$TMP/pattern-dir"; mkdir -p "$d"
printf 'marker-pattern-plain\n' > "$d/ab.sh"
printf 'marker-pattern-glob\n' > "$d/a?.sh"
rc=$(cd "$d" && run "$h" "bash ab.sh; bash a?.sh")
[ "$rc" = 0 ] && logged "$h" "marker-pattern-plain" && logged "$h" "marker-pattern-glob" \
  && ok "a filename with a glob character is compared exactly, not masked by an earlier name it matches" \
  || bad "dedup matched 'a?.sh' as a pattern against 'ab.sh' and dropped it (coa governance#312 M4)"

# --- never a gate: exit 0 regardless, and NOTHING on stdout once a real candidate is captured ----
h="$TMP/home-stdout"; mkdir -p "$h"
f="$TMP/stdout-check.sh"; echo 'marker-stdout' > "$f"
rc=$(run "$h" "bash $f")
[ "$rc" = 0 ] && [ ! -s "$TMP/out" ] \
  && ok "even when a script IS captured, stdout stays empty (content never re-enters agent context)" \
  || bad "stdout was non-empty after a real capture"

# --- the legacy CLAUDE_TOOL_INPUT fallback, shared with the safety gates but untested for THIS hook ---
h="$TMP/home-legacy"; mkdir -p "$h"
f="$TMP/legacy.sh"; echo 'marker-legacy' > "$f"
rc=$(CLAUDE_TOOL_INPUT="$(python3 -c 'import json,sys;print(json.dumps({"command": sys.argv[1]}))' "bash $f")" \
     HOME="$h" bash "$HOOK" </dev/null >"$TMP/out" 2>"$TMP/err"; echo $?)
[ "$rc" = 0 ] && logged "$h" "marker-legacy" \
  && ok "the legacy \$CLAUDE_TOOL_INPUT env var is still honoured as a fallback" \
  || bad "the legacy env-var fallback did not capture the script"

# --- no input at all: exit 0, nothing logged, nothing printed ------------------------------------
h="$TMP/home-noinput"; mkdir -p "$h"
rc=$(HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" </dev/null >"$TMP/out" 2>"$TMP/err"; echo $?)
[ "$rc" = 0 ] && [ ! -s "$TMP/out" ] && [ ! -d "$h/.claude/audit" ] \
  && ok "no input at all: exit 0, nothing logged, nothing printed" \
  || bad "no-input case misbehaved (rc=$rc)"

# --- a payload naming ANOTHER tool is not this hook's concern, but note this hook reads ANY .command ---
# (unlike the safety gates it is not tool-name-scoped — it is wired only on PreToolUse[Bash] by the
# settings layer, so this is documenting current behaviour, not asserting a refusal it doesn't make)

# --- the AUDIT_DIR is created 0700 -----------------------------------------------------------------
h="$TMP/home-perm"; mkdir -p "$h"
f="$TMP/perm.sh"; echo 'marker-perm' > "$f"
run "$h" "bash $f" >/dev/null
dmode=$(stat -c '%a' "$h/.claude/audit" 2>/dev/null || stat -f '%Lp' "$h/.claude/audit")
[ "$dmode" = "700" ] && ok "the audit directory is created 0700" || bad "audit dir is $dmode, not 700"

# --- rotation at ~5MB: a log already over the threshold is rotated to .1, and a fresh line starts ---
# Each fixture opens with a FRESH, parseable entry header, so only the SIZE rule can fire: a log with no
# parseable first timestamp rotates fail-closed, which made the boundary control below rotate on Linux.
# Built by the shell, not python3: a native Windows python cannot open a POSIX /tmp path, so there the
# fixture silently never existed and the boundary control passed without testing anything.
fill_log() {  # fill_log <path> <exact-bytes>: a fresh header line, padded with 'x' to exactly N bytes
  local hdr; hdr="===== $(date -u +%Y-%m-%dT%H:%M:%SZ) | cwd=/ | script=/fixture.sh | sha256=0 ====="
  { printf '%s\n' "$hdr"; head -c "$(( $2 - ${#hdr} - 1 ))" /dev/zero | tr '\0' x; } > "$1"
  [ "$(wc -c < "$1" | tr -d ' ')" = "$2" ] || { echo "fixture $1 is not $2 bytes" >&2; exit 1; }
}
h="$TMP/home-rotate"; mkdir -p "$h/.claude/audit"
LOG="$h/.claude/audit/scripts.log"
fill_log "$LOG" $((5242880 + 1))
f="$TMP/rotate.sh"; echo 'marker-rotate' > "$f"
rc=$(run "$h" "bash $f")
[ "$rc" = 0 ] && [ -f "$LOG.1" ] && [ "$(wc -c < "$LOG.1" | tr -d ' ')" = "$((5242880 + 1))" ] && logged "$h" "marker-rotate" \
  && ok "a log over 5MB is rotated to .1 before the new entry is appended" \
  || bad "rotation did not happen as expected"
# control: just AT the threshold (not over it) does NOT rotate
h="$TMP/home-norotate"; mkdir -p "$h/.claude/audit"
LOG2="$h/.claude/audit/scripts.log"
fill_log "$LOG2" 5242880
f="$TMP/norotate.sh"; echo 'marker-norotate' > "$f"
run "$h" "bash $f" >/dev/null
# not rotated AND appended to: the at-threshold log is still there, grown by the new entry
[ ! -f "$LOG2.1" ] && [ "$(wc -c < "$LOG2" | tr -d ' ')" -gt 5242880 ] && logged "$h" "marker-norotate" \
  && ok "a log exactly AT 5MB (not over) does not rotate (boundary control)" \
  || bad "rotated at exactly the threshold, not just over it"

# ==================================================================================================
# governance#274: secret files are never copied, the log is 0600, and retention is bounded.
# Rows A/B/C/R/F/P are the known-answer table from the issue (v2 c100146, addenda c100154/c100161,
# rulings c100149/c100156). Every case: a fresh mktemp HOME under $TMP, umask 022, cd into a fixture
# dir, then the harness-shaped payload on stdin. Fixture bytes are fake canaries, not secrets. Files
# are built with the shell and hashed over stdin, so no case hands a path to python.
# ==================================================================================================
D=86400
umask 022
mode_of()  { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }
sha_of()   { python3 -c 'import hashlib,sys;print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())' < "$1"; }
iso_ago()  { python3 -c 'import sys,time;print(time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime(time.time()-int(sys.argv[1]))))' "$1"; }
mtime_ago() {  # mtime_ago <file> <seconds>
  TZ=UTC0 touch -t "$(python3 -c 'import sys,time;print(time.strftime("%Y%m%d%H%M.%S",time.gmtime(time.time()-int(sys.argv[1]))))' "$2")" "$1"
}
old_log()  { printf '===== %s | cwd=/x | script=s.sh | sha256=%s =====\nold-body\n===== end s.sh =====\n\n' "$2" "$(printf '0%.0s' $(seq 64))" > "$1"; }  # 100+ B
newhome()  { local h="$TMP/h274-$1"; mkdir -p "$h/.claude/audit" "$h/w"; fixtures "$h/w"; echo "$h"; }
fixtures() {
  printf 'FAKEKEY=CANARYqq7\n' > "$1/.env"                 # 18 B
  printf 'FAKEKEY=CANARYqq7\n' > "$1/.envrc"
  printf '[db]\nfakepass=CANARYqq9\n' > "$1/creds.ini"
  printf 'export T=CANARYqq8\n' > "$1/s.sh"
  printf 'FAKE-KEY-CANARYqqA\n' > "$1/id_rsa"
}
run274() {  # run274 <home> <command> -> rc (in <home>/w); stdout in $TMP/out
  local home="$1" cmd="$2"
  ( cd "$home/w" && bash_json "$cmd" | HOME="$home" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"; echo $? )
}
quiet() { [ "$1" = 0 ] && [ ! -s "$TMP/out" ]; }   # exit 0 and nothing on stdout
cnt()   { cat "$1" 2>/dev/null | grep -c "$2"; }   # cnt <file> <regex> -> count (0 when absent)
only_a7() {  # the log holds the A7 record and nothing older
  [ "$(cnt "$1" '^===== [0-9]')" = 1 ] && [ "$(cnt "$1" CANARYqq8)" = 1 ] && [ "$(cnt "$1" old-body)" = 0 ] \
    && [ "$(cnt "$1" xxxx)" = 0 ]
}
A7="bash s.sh"

# --- A. the log holds only path + sha256 + size for secret/sourced files ---------------------------
h=$(newhome A); L="$h/.claude/audit/scripts.log"
esha=$(sha_of "$h/w/.env")
rc=$(run274 "$h" "source .env")
quiet "$rc" && [ "$(cnt "$L" CANARYqq7)" = 0 ] && grep -qF "script=.env | sha256=$esha | size=18 |" "$L" \
  && ok "A1 'source .env': canary not copied; record = path + sha256 + size 18" \
  || bad "A1 'source .env': canary copied or hash/size record missing"
rc=$(run274 "$h" ". ./.env")
quiet "$rc" && [ "$(cnt "$L" CANARYqq7)" = 0 ] && grep -qF "script=./.env | sha256=$esha | size=18 |" "$L" \
  && ok "A2 '. ./.env': canary not copied; record = path + sha256 + size" \
  || bad "A2 '. ./.env': canary copied or hash/size record missing"
rc=$(run274 "$h" "wc -l ./creds.ini")
quiet "$rc" && [ "$(cnt "$L" CANARYqq9)" = 0 ] \
  && ok "A3 'wc -l ./creds.ini' (a ./ ARGUMENT, not a command): canary not copied" \
  || bad "A3 'wc -l ./creds.ini': canary copied"
rc=$(run274 "$h" "cp ./creds.ini $TMP/creds-copy")
quiet "$rc" && [ "$(cnt "$L" CANARYqq9)" = 0 ] \
  && ok "A4 'cp ./creds.ini <dst>': canary not copied" || bad "A4 'cp ./creds.ini': canary copied"
rc=$(run274 "$h" "source .envrc")
quiet "$rc" && [ "$(cnt "$L" CANARYqq7)" = 0 ] && grep -qF "script=.envrc | sha256=$esha | size=18 |" "$L" \
  && ok "A5 'source .envrc': canary not copied; hash + size 18" || bad "A5 'source .envrc' leaked or unrecorded"
rc=$(run274 "$h" "bash ./id_rsa")
quiet "$rc" && [ "$(cnt "$L" CANARYqqA)" = 0 ] && grep -qF "script=./id_rsa | sha256=$(sha_of "$h/w/id_rsa") |" "$L" \
  && ok "A6 'bash ./id_rsa': a credential NAME is hash-only even as an interpreter target" \
  || bad "A6 'bash ./id_rsa': canary copied or record missing"
rc=$(run274 "$h" "$A7")
quiet "$rc" && [ "$(cnt "$L" CANARYqq8)" = 1 ] \
  && ok "A7 'bash s.sh': a real script's body is still captured (no regression)" \
  || bad "A7 'bash s.sh': body not captured exactly once"
[ "$(cat "$h/.claude/audit/"scripts.log* | grep -c 'CANARYqq[79A]')" = 0 ] \
  && ok "A8 after A1-A7: no secret canary anywhere in scripts.log*" || bad "A8 a secret canary is in scripts.log*"

# --- B. permissions (umask 022 in the caller) ------------------------------------------------------
# NOTE: on a filesystem without POSIX modes (NTFS under Git Bash) these report 644/755 whatever the
# hook does; Linux CI is the authority for the B rows.
h=$(newhome B1); rm -rf "$h/.claude"; L="$h/.claude/audit/scripts.log"
run274 "$h" "$A7" >/dev/null
[ "$(mode_of "$L")" = 600 ] && [ "$(mode_of "$h/.claude/audit")" = 700 ] \
  && ok "B1 a fresh log is 600 (dir 700) under umask 022" \
  || bad "B1 fresh log is $(mode_of "$L"), dir $(mode_of "$h/.claude/audit"); want 600/700"
h=$(newhome B2); L="$h/.claude/audit/scripts.log"
old_log "$L" "$(iso_ago $D)"; chmod 644 "$L"
run274 "$h" "$A7" >/dev/null
[ "$(mode_of "$L")" = 600 ] && ok "B2 an existing 644 log becomes 600" || bad "B2 existing log stayed $(mode_of "$L")"
h=$(newhome B3); L="$h/.claude/audit/scripts.log"
echo old > "$L.1"; chmod 644 "$L.1"
run274 "$h" "$A7" >/dev/null
[ "$(mode_of "$L.1")" = 600 ] && ok "B3 an existing 644 .1 becomes 600" || bad "B3 existing .1 stayed $(mode_of "$L.1")"
um=$(grep -n '^umask 077' "$HOOK" | head -1 | cut -d: -f1)
w1=$(grep -nE '>>|mkdir|: >' "$HOOK" | grep -v '^[0-9]*: *#' | head -1 | cut -d: -f1)
[ -n "$um" ] && [ -n "$w1" ] && [ "$um" -lt "$w1" ] \
  && ok "B4 'umask 077' precedes the hook's first write (static)" || bad "B4 no 'umask 077' before the first write"

# --- C. size rotation, one generation (B5/B7 checked on the same run) ----------------------------
h=$(newhome C1); L="$h/.claude/audit/scripts.log"
head -c $((5242880 + 1)) /dev/zero | tr '\0' x > "$L"; big=$(sha_of "$L")
rc=$(run274 "$h" "$A7")
quiet "$rc" && [ "$(sha_of "$L.1")" = "$big" ] && only_a7 "$L" \
  && ok "C1 a log over 5MB rotates to .1 (sha256 unchanged); the new log is the A7 record only" \
  || bad "C1 size rotation wrong"
[ "$(mode_of "$L.1")" = 600 ] && ok "B5 a size-rotated .1 is 600 (never inherits 644)" || bad "B5 rotated .1 is $(mode_of "$L.1")"
[ "$(mode_of "$L")" = 600 ] && ok "B7 the log after a rotation is 600" || bad "B7 post-rotation log is $(mode_of "$L")"
rm -rf "$h"
h=$(newhome C3); L="$h/.claude/audit/scripts.log"
echo 'content-X' > "$L.1"
head -c $((5242880 + 1)) /dev/zero | tr '\0' x > "$L"; big=$(sha_of "$L")
run274 "$h" "$A7" >/dev/null
[ "$(sha_of "$L.1")" = "$big" ] && [ "$(cnt "$L.1" content-X)" = 0 ] && [ ! -e "$L.2" ] \
  && ok "C3 rotation replaces an existing .1 outright: old content gone, no .2" || bad "C3 old .1 survived or a .2 exists"
[ "$(ls "$h/.claude/audit" | grep -c '^scripts\.log')" = 2 ] \
  && ok "C4 exactly two files after rotation (scripts.log, scripts.log.1)" || bad "C4 file count is not 2"
rm -rf "$h"

# --- R. the current log's age = its FIRST entry's timestamp, never its mtime ----------------------
age_case() {  # age_case <id> <first-ts-age-s> <log-mtime-age-s> <expect: rotate|keep> <label>
  local h L s0; h=$(newhome "$1"); L="$h/.claude/audit/scripts.log"
  old_log "$L" "$(iso_ago "$2")"; mtime_ago "$L" "$3"; s0=$(sha_of "$L")
  local rc; rc=$(run274 "$h" "$A7")
  if [ "$4" = rotate ]; then
    quiet "$rc" && [ "$(sha_of "$L.1" 2>/dev/null)" = "$s0" ] && only_a7 "$L" \
      && ok "$1 $5: rotated (.1 = old content; log = A7 only)" || bad "$1 $5: did not rotate as expected"
    [ "$(mode_of "$L.1" 2>/dev/null)" = 600 ] && ok "$1 the rotated .1 is 600" || bad "$1 the rotated .1 is $(mode_of "$L.1" 2>/dev/null)"
  else
    quiet "$rc" && [ ! -e "$L.1" ] && [ "$(cnt "$L" old-body)" = 1 ] && [ "$(cnt "$L" CANARYqq8)" = 1 ] \
      && ok "$1 $5: not rotated, A7 appended" || bad "$1 $5: rotated when it should not"
  fi
}
age_case R1 $((29*D + 23*3600)) 0 keep   "first ts N-29d23h"
age_case R2 $((30*D + 3600))    0 rotate "first ts N-30d1h"
age_case R3 $((400*D))          0 rotate "first ts N-400d, mtime N"
age_case R4 $D          $((400*D)) keep  "first ts N-1d, mtime N-400d"

# --- F. a log WITH content but no parseable first timestamp rotates (fail closed); empty never does --
garbage_case() {  # garbage_case <id> <first-line> <label>
  local h L; h=$(newhome "$1"); L="$h/.claude/audit/scripts.log"
  printf '%s\nbody\n' "$2" > "$L"; local s0; s0=$(sha_of "$L")
  run274 "$h" "$A7" >/dev/null
  [ "$(sha_of "$L.1" 2>/dev/null)" = "$s0" ] && only_a7 "$L" \
    && ok "$1 $3: rotated (fail closed)" || bad "$1 $3: not rotated"
}
garbage_case F1 '===== not-a-date | cwd=/x | script=s.sh | sha256=0 =====' "garbage timestamp"
garbage_case F2 '===== | cwd=/x | script=s.sh =====' "timestamp field missing"
garbage_case F3 'hello world' "no header at all"
empty_case() {  # empty_case <id> <log-bytes-printf> <.1-age-s> <trigger> <expect .1: kept|deleted> <label>
  local h L; h=$(newhome "$1"); L="$h/.claude/audit/scripts.log"
  printf "$2" > "$L"; echo 'content-X' > "$L.1"; mtime_ago "$L.1" "$3"
  local l0 m0; l0=$(sha_of "$L"); m0=$(stat -c %Y "$L.1" 2>/dev/null || stat -f %m "$L.1")
  local rc; rc=$(run274 "$h" "$4")
  local good=1
  quiet "$rc" || good=0
  if [ "$5" = kept ]; then
    [ "$(cat "$L.1" 2>/dev/null)" = content-X ] && [ "$(stat -c %Y "$L.1" 2>/dev/null || stat -f %m "$L.1")" = "$m0" ] || good=0
  else
    [ ! -e "$L.1" ] || good=0
  fi
  if [ "$4" = ls ]; then [ "$(sha_of "$L")" = "$l0" ] || good=0; else only_a7 "$L" || good=0; fi
  [ "$good" = 1 ] && ok "$1 $6" || bad "$1 $6"
}
empty_case F4  ''        $((10*D)) "$A7" kept    "0-B log + 10d .1, 'bash s.sh': no rotation, .1 untouched, log = A7 only"
empty_case F4a '\n  \n'  $((10*D)) "$A7" kept    "whitespace-only log counts as empty: no rotation, .1 untouched"
empty_case F4b ''        $((10*D)) ls    kept    "0-B log + 10d .1, 'ls': both untouched"
empty_case F4c ''        $((31*D)) ls    deleted "0-B log + 31d .1, 'ls': log untouched, .1 deleted"
h=$(newhome F5); rm -rf "$h/.claude"; L="$h/.claude/audit/scripts.log"
run274 "$h" "$A7" >/dev/null
[ ! -e "$L.1" ] && only_a7 "$L" \
  && ok "F5 no log at all: no rotation, a new log is created (control)" || bad "F5 no-log control failed"
[ "$(mode_of "$L")" = 600 ] && ok "F5 the new log is 600" || bad "F5 the new log is $(mode_of "$L")"

# --- P. the .1 cap: deleted once its mtime is over 30 days, on EVERY invocation -------------------
p1_case() {  # p1_case <id> <.1-age-s> <trigger> <expect: kept|deleted> <label>
  local h L; h=$(newhome "$1"); L="$h/.claude/audit/scripts.log"
  old_log "$L" "$(iso_ago $D)"; echo 'content-X' > "$L.1"; mtime_ago "$L.1" "$2"
  local l0; l0=$(sha_of "$L")
  local rc; rc=$(run274 "$h" "$3")
  local good=1
  quiet "$rc" || good=0
  if [ "$4" = kept ]; then [ "$(cat "$L.1" 2>/dev/null)" = content-X ] || good=0; else [ ! -e "$L.1" ] || good=0; fi
  if [ "$3" = "$A7" ]; then [ "$(cnt "$L" old-body)" = 1 ] && [ "$(cnt "$L" CANARYqq8)" = 1 ] || good=0
  else [ "$(sha_of "$L")" = "$l0" ] || good=0; fi
  [ "$good" = 1 ] && ok "$1 $5" || bad "$1 $5"
}
p1_case P1  $((29*D + 23*3600)) "$A7" kept    ".1 at N-29d23h: kept, content unchanged"
p1_case P2  $((30*D + 3600))    "$A7" deleted ".1 at N-30d1h: deleted; log only gains the A7 append"
p1_case P3  $((31*D))           "$A7" deleted ".1 at N-31d: deleted"
p1_case P4  $((31*D))           ls    deleted ".1 at N-31d, 'ls' (logs nothing): deleted, log byte-identical"
p1_case P4a $((29*D + 23*3600)) ls    kept    ".1 at N-29d23h, 'ls': kept"
p1_case P4b $((30*D + 3600))    ls    deleted ".1 at N-30d1h, 'ls': deleted"
h=$(newhome P4c); L="$h/.claude/audit/scripts.log"
echo 'content-X' > "$L.1"; mtime_ago "$L.1" $((31*D))
rc=$(run274 "$h" "ls")
quiet "$rc" && [ ! -e "$L.1" ] && [ ! -e "$L" ] \
  && ok "P4c no log, 31d .1, 'ls': .1 deleted and no scripts.log created" || bad "P4c .1 kept or a log was created"
h=$(newhome P4d); L="$h/.claude/audit/scripts.log"
echo 'content-X' > "$L.1"; mtime_ago "$L.1" $((31*D))
rc=$( (cd "$h/w" && bash_json "" | HOME="$h" env -u CLAUDE_TOOL_INPUT bash "$HOOK" >"$TMP/out" 2>"$TMP/err"; echo $?) )
quiet "$rc" && [ ! -e "$L.1" ] \
  && ok "P4d an empty command still deletes a 31d .1 (every invocation)" || bad "P4d empty command left the 31d .1"
h=$(newhome P5); L="$h/.claude/audit/scripts.log"
old_log "$L" "$(iso_ago $((30*D + 3600)))"; s0=$(sha_of "$L")
echo 'content-X' > "$L.1"; mtime_ago "$L.1" $((10*D))
rc=$(run274 "$h" "$A7")
quiet "$rc" && [ "$(sha_of "$L.1")" = "$s0" ] && [ ! -e "$L.2" ] && only_a7 "$L" \
  && ok "P5 an age rotation replaces a 10d .1 outright, no .2" || bad "P5 age rotation kept the old .1 or made a .2"
[ "$(mode_of "$L.1")" = 600 ] && ok "B6 an age-rotated .1 is 600" || bad "B6 age-rotated .1 is $(mode_of "$L.1")"

echo
echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
