#!/usr/bin/env bash
# install.test.sh — bin/governance install / check --home / restore / discover
#
# An installer is trusted with a live home directory, so the claims that matter are the ones a user
# cannot see from the outside: that it can be undone EXACTLY (a symlink comes back pointing where it
# did, a file comes back byte for byte), that running it again changes nothing, that no adapter can
# remove the floor, and that drift is named for what it is. Every fixture lives under mktemp — never
# the real home.

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GOV="$ROOT/bin/governance"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export GOVERNANCE_DENY_LOG="$TMP/deny.jsonl"   # the gates now write a deny trail: never the real one
pass=0; fail=0
ok()   { echo "  ✅ $1"; pass=$((pass+1)); }
bad()  { echo "  ❌ $1"; fail=$((fail+1)); }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }
gov()  { python3 "$GOV" "$@" >"$TMP/stdout" 2>"$TMP/stderr"; echo $?; }
put()  { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
backups() { ls "$1/.governance-backup" 2>/dev/null | grep -c 'Z$'; }

# Every path under a tree with its kind and its link target or content hash — the backup store excluded.
snap() {
  python3 - "$1" <<'PY'
import hashlib, os, sys
root = sys.argv[1]
for d, dirs, files in os.walk(root):
    if d == root:
        dirs[:] = [x for x in dirs if x != ".governance-backup"]
    dirs.sort()
    for n in sorted(dirs + files):
        p = os.path.join(d, n); rel = os.path.relpath(p, root)
        if os.path.islink(p):
            print("link", rel, os.readlink(p))
        elif os.path.isdir(p):
            print("dir ", rel)
        else:
            print("file", rel, hashlib.sha256(open(p, "rb").read()).hexdigest())
PY
}

# --- fixtures: a core repository, two adapters, a local layer, and a home with prior config ----------
C="$TMP/core-repo"; A1="$TMP/adapter-one"; A2="$TMP/adapter-two"; LOCAL="$TMP/local.md"
put "$C/core/AGENTS.md"              "# core rules"
put "$C/core/domains/security.md"    "# core security"
put "$C/core/domains/ops.md"         "# core ops"
put "$C/skills/shared/SKILL.md"      "core shared skill"
put "$C/skills/core-only/SKILL.md"   "core-only skill"
put "$C/hooks/gate.sh"               "echo gate"
put "$C/agents/reviewer.md"          "reviewer"
put "$C/bin/tool"                    "tool"
put "$C/settings/claude.json" '{"permissions": {"deny": ["Bash(rm -rf *)", "Bash(git push --force*)"]},
 "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "bash ~/.claude/hooks/gate.sh"}]}]}}'
put "$A1/AGENTS.md"                  "# adapter one rules"
put "$A1/domains/security.md"        "# adapter security"
put "$A1/domains/org.md"             "# adapter org domain"
put "$A1/skills/shared/SKILL.md"     "adapter shared skill"
put "$A1/skills/a1-only/SKILL.md"    "adapter skill"
put "$A1/hooks/extra.sh"             "echo extra"
put "$A1/agents/helper.md"           "helper"
put "$A1/harness/grok/agents/worker.md"  "grok worker"
put "$A1/harness/grok/agents/helper.md"  "grok helper override"
put "$A1/bin/orgtool"                "orgtool"
put "$A1/lib/prompt.sh"              "ask_operator() { echo asked; }"
put "$C/lib/shared.sh"               "shared_helper() { :; }"
put "$C/lib/clash.sh"                "core copy"
put "$A1/lib/clash.sh"               "adapter copy"
mkdir -p "$A1/lib/__pycache__"
put "$A1/scheduled-tasks/daily/SKILL.md" "daily"
put "$A1/settings/claude.json" '{"permissions": {"deny": ["Bash(adapter-deny*)"], "allow": ["Bash(ls*)"]},
 "model": "adapter-model",
 "hooks": {"PreToolUse": [{"matcher": "Write", "hooks": [{"type": "command", "command": "bash ~/.claude/hooks/extra.sh"}]}]}}'
put "$A2/AGENTS.md"                  "# adapter two rules"
put "$A2/settings/claude.json"       '{"permissions": {"deny": []}}'     # tries to empty the floor
put "$LOCAL"                         "# local override"

H="$TMP/home"
mkdir -p "$H/.claude"
put "$TMP/elsewhere/OLD.md" "# an older instruction file"
ln -s "$TMP/elsewhere/OLD.md" "$H/.claude/CLAUDE.md"
printf '{"theme": "dark"}\n' > "$H/.claude/settings.json"
cp "$H/.claude/settings.json" "$TMP/settings.before"
# The layout a link-based installer leaves: skills/ one symlink to a directory elsewhere, hooks/ a real
# directory mixing a same-named hook symlink with a hook this installer knows nothing about.
put "$TMP/old-skills/legacy/SKILL.md" "legacy skill"
put "$TMP/old-skills/core-only/SKILL.md" "an old copy of a skill core also provides"
ln -s "$TMP/old-skills" "$H/.claude/skills"
mkdir -p "$H/.claude/hooks"
ln -s "$TMP/elsewhere/OLD.md" "$H/.claude/hooks/gate.sh"
put "$H/.claude/hooks/unrelated.sh" "echo not ours"
snap "$TMP/old-skills" > "$TMP/old-skills.before"
snap "$H" > "$TMP/home.before"
I=(install --home "$H" --repo "$C" --adapter "$A1" --adapter "$A2" --local "$LOCAL")

echo "governance install — refusals and dry run"
check "the script is executable" "[ -x '$GOV' ]"
rc="$(gov install --repo "$C" --adapter "$A1")"
check "install without --home is refused (exit 2) — the real home is never a default" "[ '$rc' = '2' ]"

rc="$(gov "${I[@]}" --dry-run)"
check "--dry-run exits 0" "[ '$rc' = '0' ]"
check "…and says what it would replace" "grep -q 'would replace  .claude/CLAUDE.md (was symlink)' '$TMP/stdout'"
snap "$H" > "$TMP/home.after"
check "…and writes nothing: no output, no backup, no state" \
  "cmp -s '$TMP/home.before' '$TMP/home.after' && [ ! -e '$H/.governance-backup' ] && [ ! -e '$H/.governance-state.json' ]"

refused_clean() {  # label, then install args after --home; asserts exit 2 and an untouched empty home
  local label="$1"; shift
  local h="$TMP/home-refused-$RANDOM"; mkdir -p "$h"
  rc="$(gov install --home "$h" --repo "$C" "$@")"
  check "$label ⇒ refused (exit 2), nothing written" "[ '$rc' = '2' ] && [ -z \"\$(ls -A '$h')\" ]"
}
put "$TMP/a-replace/settings/claude.json" '{"permissions": {"deny": "nothing"}}'
refused_clean "an adapter replacing permissions.deny with a non-list" --adapter "$TMP/a-replace"
check "…naming the key" "grep -q 'permissions.deny' '$TMP/stderr'"
put "$TMP/a-nohooks/settings/claude.json" '{"disableAllHooks": true}'
refused_clean "an adapter setting disableAllHooks" --adapter "$TMP/a-nohooks"
put "$TMP/a-shadow/hooks/gate.sh" "echo not the gate"
refused_clean "an adapter shipping a hook with a core hook's name" --adapter "$TMP/a-shadow"
put "$TMP/a-tasks/scheduled-tasks/other/SKILL.md" "other"
refused_clean "two adapters providing scheduled-tasks" --adapter "$A1" --adapter "$TMP/a-tasks"
check "…naming scheduled-tasks" "grep -q 'scheduled-tasks' '$TMP/stderr'"

echo "governance install — outputs"
rc="$(gov "${I[@]}")"; cp "$TMP/stdout" "$TMP/install.out"
check "install exits 0" "[ '$rc' = '0' ]"
check "CLAUDE.md is a real file, not a link" "[ -f '$H/.claude/CLAUDE.md' ] && [ ! -L '$H/.claude/CLAUDE.md' ]"
order="$(grep -E '^# ' "$H/.claude/CLAUDE.md" | tr '\n' '|')"
check "CLAUDE.md order: core → adapter one → adapter two → local" \
  "[ '$order' = '# core rules|# adapter one rules|# adapter two rules|# local override|' ]"
check "governance/<domain>.md are real files" \
  "[ -f '$H/.claude/governance/security.md' ] && [ ! -L '$H/.claude/governance/security.md' ]"
order="$(grep -E '^# ' "$H/.claude/governance/security.md" | tr '\n' '|')"
check "a domain in core and an adapter renders core first, then the adapter" \
  "[ '$order' = '# core security|# adapter security|' ]"
check "a core-only and an adapter-only domain are both rendered" \
  "grep -q '^# core ops' '$H/.claude/governance/ops.md' && grep -q '^# adapter org domain' '$H/.claude/governance/org.md'"
check "skills/ is a real directory holding core and adapter skills as symlinks" \
  "[ -d '$H/.claude/skills' ] && [ ! -L '$H/.claude/skills' ] && [ -L '$H/.claude/skills/core-only' ] && [ -L '$H/.claude/skills/a1-only' ]"
check "a skill-name collision goes to the later layer" \
  "[ \"\$(readlink '$H/.claude/skills/shared')\" = '$A1/skills/shared' ]"
check "…and is reported" "grep -q 'COLLISION  skills/shared: core overridden by adapter 1' '$TMP/install.out'"
check "hooks, agents and bin hold per-file symlinks from core and adapters" \
  "[ -L '$H/.claude/hooks/gate.sh' ] && [ -L '$H/.claude/hooks/extra.sh' ] && [ -L '$H/.claude/agents/reviewer.md' ] && [ -L '$H/.claude/agents/helper.md' ] && [ -L '$H/.claude/bin/tool' ] && [ -L '$H/.claude/bin/orgtool' ]"
# A shell library an operator's script SOURCES (`. ~/.claude/lib/prompt.sh`). When lib/ was not linked, every
# such script stopped at its first line on the operator's machine, while tests that set their own path passed.
check "lib holds per-file symlinks from core and adapters, and a folder inside it is not linked" \
  "[ -L '$H/.claude/lib/shared.sh' ] && [ \"\$(readlink '$H/.claude/lib/prompt.sh')\" = '$A1/lib/prompt.sh' ] && [ ! -e '$H/.claude/lib/__pycache__' ]"
check "…and a script can source it from the home and call its function" \
  "[ \"\$(bash -c '. \"$H/.claude/lib/prompt.sh\" && ask_operator')\" = 'asked' ]"
check "a lib name both layers hold goes to the later one, and is reported" \
  "[ \"\$(readlink '$H/.claude/lib/clash.sh')\" = '$A1/lib/clash.sh' ] && grep -q 'COLLISION  lib/clash.sh: core overridden by adapter 1' '$TMP/install.out'"
check "a symlinked skills/ is replaced by a real directory without writing through the old link" \
  "snap '$TMP/old-skills' | cmp -s - '$TMP/old-skills.before' && [ ! -e '$H/.claude/skills/legacy' ]"
check "a hook in hooks/ that no layer provides is left alone" \
  "[ -f '$H/.claude/hooks/unrelated.sh' ] && [ \"\$(readlink '$H/.claude/hooks/gate.sh')\" = '$C/hooks/gate.sh' ]"
check "scheduled-tasks links to the one adapter providing it" \
  "[ \"\$(readlink '$H/.claude/scheduled-tasks')\" = '$A1/scheduled-tasks' ]"
settings_ok() {
  python3 - "$H/.claude/settings.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
deny = s["permissions"]["deny"]
assert deny[:2] == ["Bash(rm -rf *)", "Bash(git push --force*)"], deny
assert "Bash(adapter-deny*)" in deny, deny
assert s["permissions"]["allow"] == ["Bash(ls*)"]
assert s["model"] == "adapter-model"
pre = s["hooks"]["PreToolUse"]
assert pre[0]["hooks"][0]["command"] == "bash ~/.claude/hooks/gate.sh" and len(pre) == 2, pre
PY
}
check "settings.json is a real file merging core then adapters" "[ -f '$H/.claude/settings.json' ] && [ ! -L '$H/.claude/settings.json' ]"
check "…keeping every core deny entry and hook although adapter two sets deny to []" "settings_ok 2>/dev/null"
state_ok() {
  python3 - "$H/.governance-state.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
assert all(len(x["sha256"]) == 64 for x in s["sources"]) and len(s["sources"]) >= 7, s["sources"]
kinds = {o["type"] for o in s["outputs"]}
assert kinds == {"dir", "file", "symlink"}, kinds
assert all(("sha256" in o) == (o["type"] == "file") and ("target" in o) == (o["type"] == "symlink") for o in s["outputs"])
PY
}
check "the state file records sources (path + sha256) and outputs (path + type + sha256/target)" "state_ok 2>/dev/null"
check "one backup, with a manifest" "[ \"\$(backups '$H')\" = '1' ] && [ -f \"\$(ls -d '$H'/.governance-backup/*Z)/manifest.json\" ]"

echo "governance install — idempotence"
rc="$(gov "${I[@]}")"
check "re-install exits 0" "[ '$rc' = '0' ]"
check "…changes nothing and writes no second backup" \
  "grep -q 'nothing to install' '$TMP/stdout' && [ \"\$(backups '$H')\" = '1' ]"

echo "governance check --home"
rc="$(gov check --home "$H")"
check "right after install: in sync (exit 0), every output reported" \
  "[ '$rc' = '0' ] && [ \"\$(grep -c '^in sync' '$TMP/stdout')\" -ge 20 ] && ! command grep -qv '^in sync' '$TMP/stdout'"

cp "$A1/AGENTS.md" "$TMP/a1-agents.bak"
echo "# adapter one rules, amended" > "$A1/AGENTS.md"
rc="$(gov check --home "$H")"
check "an edited adapter AGENTS.md ⇒ drift (exit 1)" "[ '$rc' = '1' ]"
check "…reported as LAYERS CHANGED on CLAUDE.md" "grep -q 'LAYERS CHANGED  $H/.claude/CLAUDE.md' '$TMP/stdout'"
cp "$TMP/a1-agents.bak" "$A1/AGENTS.md"
rc="$(gov check --home "$H")"
check "…and in sync again once the layer is put back" "[ '$rc' = '0' ]"

mkdir -p "$A1/skills/new-skill"
rc="$(gov check --home "$H")"
check "a skill added to an adapter ⇒ LAYERS CHANGED (exit 1)" \
  "[ '$rc' = '1' ] && grep -q 'LAYERS CHANGED  $H/.claude/skills/new-skill' '$TMP/stdout'"
rmdir "$A1/skills/new-skill"

printf '\nan edit made directly in the rendered file\n' >> "$H/.claude/CLAUDE.md"
cp "$H/.claude/CLAUDE.md" "$TMP/claude.edited"
rc="$(gov check --home "$H")"
check "a hand edit to rendered CLAUDE.md ⇒ drift (exit 1)" "[ '$rc' = '1' ]"
check "…reported as EDITED BY HAND, not LAYERS CHANGED" \
  "grep -q 'EDITED BY HAND  $H/.claude/CLAUDE.md' '$TMP/stdout' && ! grep -q 'LAYERS CHANGED' '$TMP/stdout'"
rc="$(gov "${I[@]}")"
check "re-installing over a hand edit writes a new backup holding the edit" \
  "[ '$rc' = '0' ] && [ \"\$(backups '$H')\" = '2' ] && cmp -s \"\$(ls -d '$H'/.governance-backup/*Z | sort | tail -1)/files/.claude/CLAUDE.md\" '$TMP/claude.edited'"

rm "$H/.claude/skills/core-only"
rc="$(gov check --home "$H")"
check "a deleted skill symlink ⇒ MISSING (exit 1)" \
  "[ '$rc' = '1' ] && grep -q 'MISSING  $H/.claude/skills/core-only' '$TMP/stdout'"
gov "${I[@]}" >/dev/null
rm "$H/.claude/lib/prompt.sh"
rc="$(gov check --home "$H")"
check "…and so is a deleted lib symlink: a script that sources it would stop at its first line" \
  "[ '$rc' = '1' ] && grep -q 'MISSING  $H/.claude/lib/prompt.sh' '$TMP/stdout'"
gov "${I[@]}" >/dev/null

ln -sfn "$TMP/elsewhere/OLD.md" "$H/.claude/hooks/gate.sh"
rc="$(gov check --home "$H")"
check "a repointed hook symlink ⇒ LINK MOVED (exit 1)" \
  "[ '$rc' = '1' ] && grep -q 'LINK MOVED  $H/.claude/hooks/gate.sh' '$TMP/stdout'"
gov "${I[@]}" >/dev/null
rc="$(gov check --home "$H")"
check "re-install repairs it: in sync" "[ '$rc' = '0' ]"

mv "$A2" "$TMP/adapter-two-moved"
rc="$(gov check --home "$H")"
check "a recorded adapter that no longer exists ⇒ cannot run (exit 2)" "[ '$rc' = '2' ]"
mv "$TMP/adapter-two-moved" "$A2"

echo "governance restore"
first="$(ls "$H/.governance-backup" | grep 'Z$' | sort | head -1)"
rc="$(gov restore --home "$H" --backup "$first")"
check "restore --backup <first> exits 0, undoing every install since" "[ '$rc' = '0' ]"
check "CLAUDE.md is the same symlink again" \
  "[ -L '$H/.claude/CLAUDE.md' ] && [ \"\$(readlink '$H/.claude/CLAUDE.md')\" = '$TMP/elsewhere/OLD.md' ]"
check "settings.json is a real file with the same bytes again" \
  "[ -f '$H/.claude/settings.json' ] && [ ! -L '$H/.claude/settings.json' ] && cmp -s '$H/.claude/settings.json' '$TMP/settings.before'"
snap "$H" > "$TMP/home.after"
check "the whole home matches its pre-install snapshot" "cmp -s '$TMP/home.before' '$TMP/home.after'"
check "every backup it applied is marked restored" "[ \"\$(backups '$H')\" = '0' ]"
rc="$(gov restore --home "$H")"
check "restore with nothing left to restore ⇒ exit 2" "[ '$rc' = '2' ]"

gov "${I[@]}" >/dev/null
rc="$(gov restore --home "$H")"
snap "$H" > "$TMP/home.after"
check "install then a bare restore (newest backup) returns the home exactly" \
  "[ '$rc' = '0' ] && cmp -s '$TMP/home.before' '$TMP/home.after'"

echo "governance install — codex and grok"
HG="$TMP/home-codex-grok"; mkdir -p "$HG"
rc="$(gov install --home "$HG" --repo "$C" --adapter "$A1" --harness codex --harness grok)"
check "install --harness codex --harness grok exits 0" "[ '$rc' = '0' ]"
check "codex: AGENTS.md rendered core → adapter" \
  "[ -f '$HG/.codex/AGENTS.md' ] && [ ! -L '$HG/.codex/AGENTS.md' ] && [ \"\$(grep -E '^# ' '$HG/.codex/AGENTS.md' | tr '\n' '|')\" = '# core rules|# adapter one rules|' ]"
check "grok: rules/00-governance.md rendered, skills/ a real directory of symlinks" \
  "[ -f '$HG/.grok/rules/00-governance.md' ] && [ -d '$HG/.grok/skills' ] && [ ! -L '$HG/.grok/skills' ] && [ -L '$HG/.grok/skills/a1-only' ]"
check "grok: agents/ installed — shared from core+adapter, plus harness-specific" \
  "[ -d '$HG/.grok/agents' ] && [ ! -L '$HG/.grok/agents' ] && [ -L '$HG/.grok/agents/reviewer.md' ] && [ -L '$HG/.grok/agents/worker.md' ]"
check "grok: harness/grok/agents OVERRIDES the shared agent of the same name" \
  "[ \"\$(cat '$HG/.grok/agents/helper.md')\" = 'grok helper override' ]"
check "…and no claude output" "[ ! -e '$HG/.claude' ]"
rc="$(gov check --home "$HG")"
check "…in sync" "[ '$rc' = '0' ]"

# governance#119: Grok ran with NO floor. Its gates are the merged PreToolUse wiring, re-matched to Grok's
# tool names (from a captured payload) and pointed at the scripts themselves, since ~/.claude may not exist.
grok_floor_ok() {
  python3 - "$HG/.grok/hooks/governance-floor.json" "$C" "$A1" <<'PY2'
import json, os, sys
f, core, a1 = sys.argv[1:]
text = open(f).read()
groups = json.loads(text)["hooks"]["PreToolUse"]
got = {g["matcher"]: [h["command"] for h in g["hooks"]] for g in groups}
assert got == {"run_terminal_command": [f"bash {core}/hooks/gate.sh"],
               "write|search_replace": [f"bash {a1}/hooks/extra.sh"]}, got
assert "~/.claude" not in text and "Bash" not in text
for cmds in got.values():
    for c in cmds:
        assert os.path.isfile(c.split()[-1]), c
PY2
}
check "grok: hooks/governance-floor.json wires every PreToolUse gate, Bash → run_terminal_command, Write → write|search_replace, scripts by source path" \
  "grok_floor_ok"
rc="$(gov check --home "$HG")"
check "…check --home names no DEAD HOOK when every script exists" "[ '$rc' = '0' ] && ! grep -q 'DEAD HOOK' '$TMP/stdout'"

A3="$TMP/adapter-unmapped"
put "$A3/AGENTS.md" "# adapter three"
put "$A3/settings/claude.json" '{"hooks": {"PreToolUse": [{"matcher": "Read", "hooks": [{"type": "command", "command": "bash ~/.claude/hooks/gate.sh"}]}]}}'
HU="$TMP/home-unmapped"; mkdir -p "$HU"
rc="$(gov install --home "$HU" --repo "$C" --adapter "$A3" --harness grok)"
check "grok: a PreToolUse matcher with no known Grok tool name is REFUSED, never dropped" \
  "[ '$rc' = '2' ] && grep -q 'no known Grok tool name' '$TMP/stderr' && [ -z \"\$(ls -A '$HU')\" ]"
rc="$(gov install --home "$HU" --repo "$C" --adapter "$A3" --harness claude)"
check "…the same adapter installs for claude, where the matcher is native (control)" "[ '$rc' = '0' ]"

# A layer gating a tool its OWN installation provides declares that tool's Grok names, because the core
# cannot name it. It may add a name and never change one; a re-mapped core matcher would move a gate.
A5="$TMP/adapter-panel"
put "$A5/AGENTS.md" "# adapter five"
put "$A5/hooks/panel-only.sh" 'exit 0'
put "$A5/settings/claude.json" '{"hooks": {"PreToolUse": [{"matcher": "PanelTool", "hooks": [{"type": "command", "command": "bash ~/.claude/hooks/gate.sh"}, {"type": "command", "command": "bash ~/.claude/hooks/panel-only.sh"}]}]}}'
put "$A5/harness/grok/tools.json" '{"PanelTool": ["run_terminal_command"]}'
HP="$TMP/home-panel"; mkdir -p "$HP"
rc="$(gov install --home "$HP" --repo "$C" --adapter "$A5" --harness grok)"
panel_floor_ok() {
  python3 - "$HP/.grok/hooks/governance-floor.json" "$C" "$A5" <<'PY2'
import json, sys
f, core, a5 = sys.argv[1:]
pairs = [(g["matcher"], h["command"]) for g in json.load(open(f))["hooks"]["PreToolUse"] for h in g["hooks"]]
want = [("run_terminal_command", f"bash {core}/hooks/gate.sh"), ("run_terminal_command", f"bash {a5}/hooks/panel-only.sh")]
assert sorted(pairs) == sorted(want), pairs          # the shared gate once, not twice
assert "PanelTool" not in open(f).read()
PY2
}
check "grok: a layer's harness/grok/tools.json maps its own matcher; the shared gate is wired ONCE, the layer's own gate too" \
  "[ '$rc' = '0' ] && panel_floor_ok"
rc="$(gov check --home "$HP")"
check "…check is in sync" "[ '$rc' = '0' ]"
put "$A5/harness/grok/tools.json" '{"PanelTool": ["run_terminal_command"], "OtherTool": ["run_terminal_command"]}'
rc="$(gov check --home "$HP")"
check "…a tools.json edit that changes no rendered gate stays in sync (check compares outputs)" "[ '$rc' = '0' ]"
put "$A5/harness/grok/tools.json" '{"PanelTool": ["run_terminal_command", "write"]}'
rc="$(gov check --home "$HP")"
check "…one that moves a gate is LAYERS CHANGED on the Grok floor" "[ '$rc' = '1' ] && grep -q 'LAYERS CHANGED.*governance-floor.json' '$TMP/stdout'"
A6="$TMP/adapter-remap"
put "$A6/AGENTS.md" "# adapter six"
put "$A6/harness/grok/tools.json" '{"Bash": ["something_else"]}'
HR6="$TMP/home-remap"; mkdir -p "$HR6"
rc="$(gov install --home "$HR6" --repo "$C" --adapter "$A6" --harness grok)"
check "grok: a layer RE-MAPPING a core matcher is refused, and nothing is written" \
  "[ '$rc' = '2' ] && grep -q 'never changes one' '$TMP/stderr' && [ -z \"\$(ls -A '$HR6')\" ]"
put "$A6/harness/grok/tools.json" '{"PanelTool": "run_terminal_command"}'
rc="$(gov install --home "$HR6" --repo "$C" --adapter "$A6" --harness grok)"
check "grok: a tools.json value that is not a list is refused" "[ '$rc' = '2' ] && grep -q 'non-empty list' '$TMP/stderr'"
A4="$TMP/adapter-missing-hook"
put "$A4/AGENTS.md" "# adapter four"
put "$A4/settings/claude.json" '{"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "bash ~/.claude/hooks/nowhere.sh"}]}]}}'
HM="$TMP/home-missing-hook"; mkdir -p "$HM"
rc="$(gov install --home "$HM" --repo "$C" --adapter "$A4" --harness grok)"
check "grok: a PreToolUse command naming a hook no layer provides is REFUSED (the harness would fail open)" \
  "[ '$rc' = '2' ] && grep -q 'no layer provides' '$TMP/stderr'"

# check --home: a hook config naming a missing script. Every harness fails OPEN on it, so it is no gate.
put "$HG/.codex/hooks.json" '{"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "bash ~/.codex/hooks/gone.sh"}, {"type": "command", "command": "echo inline"}]}]}}'
put "$HG/.grok/hooks/other.json" '{"hooks": {"PreToolUse": [{"matcher": "", "hooks": [{"type": "command", "command": "bash '"'$HG/nothere/x.sh'"' log grok"}]}]}}'
rc="$(gov check --home "$HG")"
check "check --home reports a DEAD HOOK in codex's hooks.json, which the install does not own" \
  "[ '$rc' = '1' ] && grep -q 'DEAD HOOK .*hooks.json: PreToolUse\[Bash\] runs ~/.codex/hooks/gone.sh' '$TMP/stdout'"
check "…and in any ~/.grok/hooks/*.json, quoted absolute path and arguments included" \
  "grep -q 'DEAD HOOK .*other.json: PreToolUse\[\*\] runs $HG/nothere/x.sh' '$TMP/stdout'"
check "…an inline command is not a script, and is not reported" "! grep -q 'inline' '$TMP/stdout'"
put "$HG/.codex/hooks/gone.sh" "exit 0"; put "$HG/nothere/x.sh" "exit 0"
rc="$(gov check --home "$HG")"
check "…once the scripts exist, in sync again (control)" "[ '$rc' = '0' ] && ! grep -q 'DEAD HOOK' '$TMP/stdout'"

echo "governance install — THIS repository as core"
HR="$TMP/home-real"; mkdir -p "$HR"
rc="$(gov install --home "$HR" --adapter "$A2")"
check "THIS repository installs" "[ '$rc' = '0' ]"
floor_ok() {
  python3 - "$HR/.claude/settings.json" "$ROOT/settings/claude.json" <<'PY'
import json, sys
s, core = json.load(open(sys.argv[1])), json.load(open(sys.argv[2]))
assert core["permissions"]["deny"] and s["permissions"]["deny"] == core["permissions"]["deny"]
wired = json.dumps(s["hooks"])
for hook in ("bash-safety-gate.sh", "write-safety-gate.sh", "script-audit.sh", "post-edit-lint.sh"):
    assert hook in wired, hook
PY
}
check "…its settings carry the floor: every core deny rule and the four hooks" "floor_ok 2>/dev/null"
check "…every hook the settings wire is installed" \
  "( for h in bash-safety-gate.sh write-safety-gate.sh script-audit.sh post-edit-lint.sh; do [ -L '$HR/.claude/hooks/'\$h ] || exit 1; done )"
rc="$(gov check --home "$HR")"
check "…in sync" "[ '$rc' = '0' ]"
HRG="$TMP/home-real-grok"; mkdir -p "$HRG"
rc="$(gov install --home "$HRG" --adapter "$A2" --harness grok)"
real_grok_ok() {
  python3 - "$HRG/.grok/hooks/governance-floor.json" "$ROOT" <<'PY2'
import json, sys
groups = json.load(open(sys.argv[1]))["hooks"]["PreToolUse"]
wired = {(g["matcher"], h["command"]) for g in groups for h in g["hooks"]}
root = sys.argv[2]
for m, hook in (("run_terminal_command", "bash-safety-gate.sh"), ("run_terminal_command", "script-audit.sh"),
                ("write|search_replace", "write-safety-gate.sh")):
    assert (m, f"bash {root}/hooks/{hook}") in wired, (m, hook, wired)
PY2
}
check "THIS repository's floor installs for grok: the bash, script-audit and write gates, on Grok's tool names" \
  "[ '$rc' = '0' ] && real_grok_ok"
rc="$(python3 "$HR/.claude/bin/governance" render --out "$TMP/via-link.md" >/dev/null 2>&1; echo $?)"
check "the installed bin/governance finds its own core through the symlink" "[ '$rc' = '0' ]"

echo "governance discover"
R="$TMP/root"
mkdir -p "$R/repo-one/.git" "$R/repo-one/org-adapter/skills" "$R/vault/.obsidian" "$R/not-adapter" \
         "$R/repo-one/node_modules/dep/.git" "$R/worktree"
touch "$R/repo-one/org-adapter/AGENTS.md" "$R/not-adapter/AGENTS.md"
echo "gitdir: elsewhere" > "$R/worktree/.git"
HD="$TMP/home-discover"; mkdir -p "$HD"
gov install --home "$HD" --repo "$C" --adapter "$R/repo-one/org-adapter" >/dev/null
snap "$R" > "$TMP/root.before"
rc="$(gov discover --root "$R" --home "$HD")"
cp "$TMP/stdout" "$TMP/discover.json"
discover_ok() {
  python3 - "$TMP/discover.json" "$R" <<'PY'
import json, os, sys
d, r = json.load(open(sys.argv[1])), sys.argv[2]
assert d["repos"] == [os.path.join(r, "repo-one"), os.path.join(r, "worktree")], d["repos"]
assert d["vaults"] == [os.path.join(r, "vault")], d["vaults"]
assert d["adapters"] == [{"path": os.path.join(r, "repo-one", "org-adapter"), "parts": ["skills"], "installed": True}], d["adapters"]
PY
}
check "discover exits 0" "[ '$rc' = '0' ]"
check "…lists repos (a .git file too, not inside node_modules), vaults, and adapters with the installed one marked" \
  "discover_ok 2>/dev/null"
snap "$R" > "$TMP/root.after"
check "…and writes nothing under the root" "cmp -s '$TMP/root.before' '$TMP/root.after'"

# --- the LOCAL layer when --local is OMITTED ---------------------------------------------------------
# Every install above passes --local, so the omission path never ran. It rendered WITHOUT the layer that
# wins every conflict and wrote `local: null` into the manifest — and `check --home` then agreed with it,
# because it checks the render against the layers the manifest names. A layer never declared is not
# missing from that set. The post-condition a caller is told to trust could not see the loss.
LH="$TMP/home-local-default"; mkdir -p "$LH/.claude"; put "$LH/.claude/CLAUDE.local.md" "# home local override"
rc="$(gov install --home "$LH" --repo "$C" --adapter "$A1" --write-manifest)"
check "omitting --local picks up <home>/.claude/CLAUDE.local.md, as discover does" \
  "[ '$rc' = '0' ] && grep -q '# home local override' '$LH/.claude/CLAUDE.md'"
check "…says which local layer it used" "grep -q 'local layer: $LH/.claude/CLAUDE.local.md' '$TMP/stdout'"
check "…and the manifest records it, so a later reconcile keeps it" \
  "python3 -c \"import json,sys; sys.exit(0 if json.load(open('$LH/.governance/manifest.json'))['local']=='$LH/.claude/CLAUDE.local.md' else 1)\""
rc="$(gov check --home "$LH")"
check "…and check --home is in sync with a render that INCLUDES it" "[ '$rc' = '0' ]"

NH="$TMP/home-no-local"; mkdir -p "$NH/.claude"; put "$NH/.claude/CLAUDE.local.md" "# should not appear"
rc="$(gov install --home "$NH" --repo "$C" --adapter "$A1" --no-local --write-manifest)"
check "--no-local is the explicit opt-out: the layer is left out even though it exists" \
  "[ '$rc' = '0' ] && ! grep -q '# should not appear' '$NH/.claude/CLAUDE.md' && grep -q 'local layer: none (--no-local)' '$TMP/stdout'"

EH="$TMP/home-empty-local"; mkdir -p "$EH"
rc="$(gov install --home "$EH" --repo "$C" --adapter "$A1")"
check "no local file in the home ⇒ none, said out loud rather than silently" \
  "[ '$rc' = '0' ] && grep -q 'local layer: none (no ' '$TMP/stdout'"

rc="$(gov install --home "$EH" --repo "$C" --adapter "$A1" --local "$LOCAL" --no-local)"
check "--local and --no-local together are refused, not silently resolved" "[ '$rc' != '0' ]"

# The MIRROR, because the rule names a presence: an explicit --local still wins over the home's file.
MH="$TMP/home-explicit-wins"; mkdir -p "$MH/.claude"; put "$MH/.claude/CLAUDE.local.md" "# home file"
rc="$(gov install --home "$MH" --repo "$C" --adapter "$A1" --local "$LOCAL")"
check "an explicit --local outranks the home's own file" \
  "[ '$rc' = '0' ] && grep -q '# local override' '$MH/.claude/CLAUDE.md' && ! grep -q '# home file' '$MH/.claude/CLAUDE.md'"

# RESIDENT BUDGET: a layer's AGENTS.budget caps its AGENTS.md at render time, the one step every change
# goes through. A test that ran only when someone ran the suite was passed one line at a time.
AB="$TMP/adapter-budget"; HB="$TMP/home-budget"; mkdir -p "$HB"
put "$AB/AGENTS.md" "$(printf '# budgeted adapter\n%.0s' 1 2 3 4 5)"     # a known size, measured below
size=$(wc -c < "$AB/AGENTS.md" | tr -d ' ')
put "$AB/AGENTS.budget" "$((size - 1))"
rc="$(gov install --home "$HB" --repo "$C" --adapter "$AB" --harness claude --no-local)"
check "an AGENTS.md one byte over its layer's budget REFUSES the install, and nothing is written" \
  "[ '$rc' = '2' ] && grep -q 'over its budget of $((size - 1))' '$TMP/stderr' && [ -z \"\$(ls -A '$HB')\" ]"
put "$AB/AGENTS.budget" "$size"
rc="$(gov install --home "$HB" --repo "$C" --adapter "$AB" --harness claude --no-local)"
check "…at exactly its budget, it installs" "[ '$rc' = '0' ]"
put "$AB/AGENTS.budget" "about 25k"
rc="$(gov check --home "$HB")"
check "…a budget that is not a number is refused, never read as no budget" \
  "[ '$rc' = '2' ] && grep -q 'must hold one byte count' '$TMP/stderr'"
put "$AB/AGENTS.budget" "$size"; printf 'one more line\n' >> "$AB/AGENTS.md"
rc="$(gov check --home "$HB")"
check "…and growth past it after install makes check refuse to re-derive, loudly" \
  "[ '$rc' = '2' ] && grep -q 'over its budget' '$TMP/stderr'"

# RESIDENT FACTS: a layer's CRITICAL-FACTS.md renders right after that layer's AGENTS.md, into EVERY
# harness's instruction file (a SessionStart hook would reach one harness only), under its own budget.
AF="$TMP/adapter-facts"; HF="$TMP/home-facts"; mkdir -p "$HF"
put "$AF/AGENTS.md" "# facts adapter rules"
put "$AF/CRITICAL-FACTS.md" "# facts adapter: FACT-SENTINEL-1"
rc="$(gov install --home "$HF" --repo "$C" --adapter "$AF" --harness claude --harness codex --harness grok --no-local)"
check "CRITICAL-FACTS.md installs" "[ '$rc' = '0' ]"
for out in .claude/CLAUDE.md .codex/AGENTS.md .grok/rules/00-governance.md; do
  check "…and is rendered into $out, after its layer's AGENTS.md and after the core" \
    "python3 -c 'import sys; t=open(sys.argv[1]).read(); a=t.index(\"# core rules\"); b=t.index(\"# facts adapter rules\"); c=t.index(\"FACT-SENTINEL-1\"); sys.exit(0 if a < b < c else 1)' '$HF/$out'"
done
printf 'a second fact\n' >> "$AF/CRITICAL-FACTS.md"
rc="$(gov check --home "$HF")"
check "…an edit to it after install reads as LAYERS CHANGED (it is a recorded source)" \
  "[ '$rc' = '1' ] && grep -q 'LAYERS CHANGED  $HF/.claude/CLAUDE.md' '$TMP/stdout'"
fsize=$(wc -c < "$AF/CRITICAL-FACTS.md" | tr -d ' ')
put "$AF/CRITICAL-FACTS.budget" "$((fsize - 1))"
put "$AF/AGENTS.budget" "100000"
HF2="$TMP/home-facts-2"; mkdir -p "$HF2"
rc="$(gov install --home "$HF2" --repo "$C" --adapter "$AF" --harness claude --no-local)"
check "…one byte over its OWN budget refuses the install, even with AGENTS.budget to spare" \
  "[ '$rc' = '2' ] && grep -q 'CRITICAL-FACTS.md is $fsize bytes, over its budget of $((fsize - 1))' '$TMP/stderr' && [ -z \"\$(ls -A '$HF2')\" ]"
put "$AF/CRITICAL-FACTS.budget" "$fsize"
rc="$(gov install --home "$HF2" --repo "$C" --adapter "$AF" --harness claude --no-local)"
check "…at exactly its budget, it installs" "[ '$rc' = '0' ]"
put "$AF/CRITICAL-FACTS.budget" "small"
rc="$(gov check --home "$HF2")"
check "…a facts budget that is not a number is refused by name" \
  "[ '$rc' = '2' ] && grep -q 'CRITICAL-FACTS.budget must hold one byte count' '$TMP/stderr'"
HN="$TMP/home-no-facts"; mkdir -p "$HN"; put "$TMP/adapter-no-facts/AGENTS.md" "# rules only"
rc="$(gov install --home "$HN" --repo "$C" --adapter "$TMP/adapter-no-facts" --harness claude --no-local)"
check "a layer WITHOUT CRITICAL-FACTS.md renders exactly as before (no empty section)" \
  "[ '$rc' = '0' ] && ! grep -q 'CRITICAL-FACTS' '$HN/.claude/CLAUDE.md'"

# NO SYMLINKS (Windows without Developer Mode): os.symlink raises. The install must refuse before its
# first write. It used to fail part-way, with prior files already moved into the backup, and leave the
# home half-installed. Simulated by replacing os.symlink, since this suite also runs where links work.
nolink() {
  python3 - "$GOV" "$@" >"$TMP/stdout" 2>"$TMP/stderr" <<'PY'
import os, runpy, sys
def refuse(*a, **k):
    raise OSError(1314, "A required privilege is not held by the client")
os.symlink = refuse
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")
PY
  echo $?
}
HN="$TMP/home-no-symlinks"; mkdir -p "$HN/.claude"; put "$HN/.claude/CLAUDE.md" "# prior"
before="$(snap "$HN")"
rc="$(nolink install --home "$HN" --repo "$C" --adapter "$A1" --no-local)"
after="$(snap "$HN")"; nb="$(backups "$HN")"   # compared as variables: snapshots span lines
check "where symlinks cannot be made, install REFUSES and the home is untouched, no backup taken" \
  "[ '$rc' = '2' ] && grep -q 'cannot create symlinks' '$TMP/stderr' && [ \"\$after\" = \"\$before\" ] && [ '$nb' = '0' ]"
rc="$(PYTHONIOENCODING=cp1252 nolink install --home "$HN" --repo "$C" --adapter "$A1" --no-local)"
check "…and on a cp1252 console the refusal, on standard error, keeps its arrows readable" \
  "[ '$rc' = '2' ] && grep -q 'Settings → System → For developers' '$TMP/stderr'"
rc="$(nolink install --home "$HN" --repo "$C" --adapter "$A1" --no-local --dry-run)"
check "…a dry run still plans (it writes nothing, so it needs no links)" "[ '$rc' = '0' ] && grep -q 'dry run:' '$TMP/stdout'"

echo
echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
