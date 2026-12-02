#!/usr/bin/env bash
# tests/id-provenance-gate.test.sh — refuse a body citing an id no earlier transcript entry
# contains; allow one that's genuinely there, or one the user just typed.

set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/hooks/id-provenance-gate.py"
[[ -f "$HOOK" ]] || { echo "FAIL: $HOOK missing"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "FAIL: no python3 to run this hook with"; exit 1; }

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT
fails=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; fails=$((fails + 1)); }

mktranscript() {  # mktranscript <file> <line...> — one JSONL line per arg, already-JSON-encoded strings
  local f="$1"; shift
  : > "$f"
  for l in "$@"; do printf '%s\n' "$l" >> "$f"; done
}

# Real transcript-line shapes (coa SEND-BACK c201689): every fixture above this point is a
# hand-written stub, not the shape the harness actually writes. Built from coa's own measurement of
# a captured session transcript: a tool result wraps its JSON payload as a STRING inside a nested
# text block; a LIVE assistant turn and a REPLAYED one (the harness re-sends every earlier assistant
# turn on a later request as "api-request-blob") both carry message.role=="assistant"; a compaction
# summary is either its own "summary" type or a "user" line marked isCompactSummary.
real_tool_result_line() {  # real_tool_result_line <json-payload-as-text> -> one real transcript line
  python3 -c 'import json,sys; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":[{"type":"text","text":sys.argv[1]}]}]}}))' "$1"
}
real_error_tool_result_line() {  # the same shape, but the tool call FAILED (is_error)
  python3 -c 'import json,sys; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":[{"type":"text","text":sys.argv[1]}],"is_error":True}]}}))' "$1"
}
real_user_prompt_line() {  # a genuine human-typed prompt
  python3 -c 'import json,sys; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"text","text":sys.argv[1]}]}}))' "$1"
}
real_assistant_text_line() {  # a LIVE assistant turn's own prose
  python3 -c 'import json,sys; print(json.dumps({"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":sys.argv[1]}]}}))' "$1"
}
real_assistant_tool_use_line() {  # a LIVE assistant turn's own PENDING tool_use
  python3 -c 'import json,sys; print(json.dumps({"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_1","name":"SendMessage","input":{"message":sys.argv[1]}}]}}))' "$1"
}
real_replayed_assistant_line() {  # an EARLIER assistant turn, replayed verbatim on a later request
  python3 -c 'import json,sys; print(json.dumps({"type":"api-request-blob","message":{"role":"assistant","content":[{"type":"text","text":sys.argv[1]}]}}))' "$1"
}
real_summary_line() {  # a compaction summary, its own top-level type
  python3 -c 'import json,sys; print(json.dumps({"type":"summary","summary":sys.argv[1]}))' "$1"
}
real_compact_user_line() {  # a compaction summary wrapped the same way a real user turn is
  python3 -c 'import json,sys; print(json.dumps({"type":"user","isCompactSummary":True,"message":{"role":"user","content":[{"type":"text","text":sys.argv[1]}]}}))' "$1"
}
real_denial_echo_line() {  # this hook's OWN prior refusal, echoed back as a FAILED tool result
  python3 -c 'import json,sys; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":[{"type":"text","text":sys.argv[1]}],"is_error":True}]}}))' "$1"
}
# coa SEND-BACK c202763 on a prior PR: a subagent's finished result (a task notification) and
# a peer's own message both reach this session as a `type: "attachment"` line whose own nested
# `attachment.type` is "queued_command" — real provenance, same as a tool result or a human prompt.
real_queued_command_attachment_line() {  # real_queued_command_attachment_line <text> <source-label>
  python3 -c 'import json,sys; print(json.dumps({"type":"attachment","attachment":{"type":"queued_command","source":sys.argv[2],"content":sys.argv[1]}}))' "$1" "$2"
}
real_other_attachment_line() {  # a NON-queued_command attachment (e.g. a pasted image) -- stays excluded
  python3 -c 'import json,sys; print(json.dumps({"type":"attachment","attachment":{"type":"image"},"content":sys.argv[1]}))' "$1"
}

# A standard declared gated-tool list for this suite's own use — the hook ships with none (see its
# own docstring: a list this repo ships would be a rule for every fleet, so WHICH tools and fields
# apply here can never live in a file this repo carries). tests/*.test.sh is exempt from the shape
# legs redaction-check otherwise applies to every file in this repo, so the concrete tool names a
# mutation-coverage suite needs to prove the gate fires belong here, not in the hook itself.
GATED="$TMP/gated-tools.json"
cat > "$GATED" <<'JSON'
{
  "gitea_comment_on_issue": ["comment"],
  "state_item_upsert": ["notes", "current_step"],
  "SendMessage": ["message"],
  "send_message": ["message"]
}
JSON

run_gate() {  # run_gate <tool_name> <field> <body> <transcript_file> [<user_prompt>] [<gated_list>]
  GOVERNANCE_GATED_TOOLS="${6:-$GATED}" python3 "$HOOK" <<EOF
{"tool_name": "$1", "tool_input": {"$2": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$3")}, "transcript_path": "$4", "prompt": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1] if len(sys.argv) > 1 else ""))' "${5:-}")}
EOF
}

echo "── id-provenance-gate"

# --- 1. an id minted in an EARLIER tool result is allowed ---
T1="$TMP/t1.jsonl"
mktranscript "$T1" '{"type":"tool_result","content":"comment posted: https://forge/x/issues/9#issuecomment-76292"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c76292 for context" "$T1"); rc=$?
[[ $rc -eq 0 ]] && pass "id seen in an earlier tool result: allowed" \
  || fail "id seen in an earlier tool result was blocked: $out"

# --- 1b. the mirror: an #issuecomment- form is cited, only the short c-form exists earlier ---
T1b="$TMP/t1b.jsonl"
mktranscript "$T1b" '{"type":"tool_result","content":"posted as c76292"}'
out=$(run_gate SendMessage message "see https://forge/x#issuecomment-76292" "$T1b"); rc=$?
[[ $rc -eq 0 ]] && pass "issuecomment- form matched against an earlier short c-form: allowed" \
  || fail "issuecomment- form was blocked despite the same id's short form earlier: $out"

# --- 1c. a 6-digit short-comment id is also a valid 7-char hex run ('c' is a-f): it must be read as
#     ONE citation (short-comment), never also flagged as an absent commit-sha (coa SEND-BACK)
T1c="$TMP/t1c.jsonl"
mktranscript "$T1c" '{"type":"tool_result","content":"comment posted: https://forge/x/issues/9#issuecomment-120571"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c120571 for context" "$T1c"); rc=$?
[[ $rc -eq 0 ]] && pass "6-digit short-comment id (c + hex-letter digits) matched against its earlier anchor: allowed" \
  || fail "6-digit short-comment id was wrongly refused, likely double-matched as a commit-sha: $out"

# --- 1d. a TRUNCATED guess must not match inside a longer real id: c13801 is a substring of
#     c138010, but was never itself minted (cisa non-blocking note 2, c138010) ---
T1d="$TMP/t1d.jsonl"
mktranscript "$T1d" '{"type":"tool_result","content":"comment posted: https://forge/x/issues/9#issuecomment-138010"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c13801 for context" "$T1d"); rc=$?
[[ $rc -eq 2 ]] && pass "a 5-digit guess (c13801) is refused even though it is a prefix of the real 6-digit id (c138010)" \
  || fail "a truncated guess matched inside a longer real id (rc=$rc): $out"
# control: the full, correctly-minted id still matches
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c138010 for context" "$T1d"); rc=$?
[[ $rc -eq 0 ]] && pass "control: the full 6-digit id (c138010) still matches its own anchor" \
  || fail "control: the full id was wrongly refused (rc=$rc): $out"

# --- 1e. the MIRROR of 1d: a commit SHA is bounded on the LEFT only, because citing a short PREFIX
#     of a full SHA a tool already returned is the normal, correct form (coa SEND-BACK,
#     c138080) — the right-hand bound added for comment ids must not also apply here.
SHA_FULL="0bf5a697d91234567890abcdef1234567890abcd"     # 40 hex, 'a' and 'f' present
SHA_MIDWORD="9a0bf5a690123456789abcdef0123456789abcde"  # "0bf5a69" sits at offset 2, not at the start
T1e="$TMP/t1e.jsonl"
mktranscript "$T1e" "{\"type\":\"tool_result\",\"content\":\"commit $SHA_FULL\"}"
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see $SHA_FULL for context" "$T1e"); rc=$?
[[ $rc -eq 0 ]] && pass "the full 40-hex SHA matches itself (control)" \
  || fail "control: the full SHA was wrongly refused (rc=$rc): $out"
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see 0bf5a697 for context" "$T1e"); rc=$?
[[ $rc -eq 0 ]] && pass "an 8-char PREFIX of a full SHA a tool already returned is allowed (coa's exact example)" \
  || fail "a short-SHA prefix of a seen full SHA was wrongly refused (rc=$rc): $out"
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see deadbeef for context" "$T1e"); rc=$?
[[ $rc -eq 2 ]] && pass "an 8-hex string that starts no SHA in the transcript is refused" \
  || fail "an unrelated 8-hex string was wrongly allowed (rc=$rc): $out"
T1e2="$TMP/t1e2.jsonl"
mktranscript "$T1e2" "{\"type\":\"tool_result\",\"content\":\"commit $SHA_MIDWORD\"}"
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see 0bf5a69 for context" "$T1e2"); rc=$?
[[ $rc -eq 2 ]] && pass "a 7-hex string found only MID-WORD inside a longer SHA (not at its start) is refused" \
  || fail "a mid-word hex substring was wrongly allowed as a SHA prefix (rc=$rc): $out"

# --- 1w. a WORDED comment id ("comment 210033"): allowed when a forge tool result returned that
#     number, refused when it is a neighbouring guess (2026-12-02: a DM sent in the same batch
#     as the post cited "comment 210036"; the post returned 210033, and no pattern saw the worded form) ---
T1w="$TMP/t1w.jsonl"
mktranscript "$T1w" '{"type":"tool_result","content":"{\"success\": true, \"comment_id\": 210033, \"issue_number\": 1183}"}'
out=$(run_gate SendMessage message "the verdict is comment 210033 on the ticket" "$T1w"); rc=$?
[[ $rc -eq 0 ]] && pass "worded comment id returned by an earlier tool result: allowed" \
  || fail "worded comment id that WAS returned earlier got refused: $out"
out=$(run_gate SendMessage message "the verdict is Comment 210036 on the ticket" "$T1w"); rc=$?
[[ $rc -eq 2 ]] && pass "worded comment id never returned (a guessed neighbour): refused" \
  || fail "a guessed worded comment id was allowed (rc=$rc): $out"
T1w2="$TMP/t1w2.jsonl"
mktranscript "$T1w2" '{"type":"tool_result","content":"{\"html_url\": \"https://forge/x/issues/9#issuecomment-210033\"}"}'
out=$(run_gate SendMessage message "the verdict is comment 210033 on the ticket" "$T1w2"); rc=$?
[[ $rc -eq 0 ]] && pass "worded comment id returned only as an #issuecomment- anchor: allowed" \
  || fail "worded comment id returned as an anchor got refused: $out"
out=$(run_gate SendMessage message "see comment 12 above" "$T1w"); rc=$?
[[ $rc -eq 0 ]] && pass "a short number after 'comment' (under 4 digits) is not an id: allowed" \
  || fail "a 2-digit 'comment 12' was treated as an id (rc=$rc): $out"

# --- 1f. a forge comment URL anchor a tool just returned now matches itself. The
#     issue number always sits right before the "#" (".../issues/787#issuecomment-165925"), so a
#     bound tested on "#" always sees a digit there and never matches; bounded on "issuecomment-"
#     instead, the left neighbour is "#", which is never alphanumeric. ---
T1f="$TMP/t1f.jsonl"
mktranscript "$T1f" '{"type":"tool_result","content":"{\"html_url\": \"https://forge/x/issues/787#issuecomment-165925\"}"}'
out=$(run_gate SendMessage message "see https://forge/x/issues/787#issuecomment-165925" "$T1f"); rc=$?
[[ $rc -eq 0 ]] && pass "the full forge URL anchor a tool just returned, cited verbatim: allowed" \
  || fail "the forge URL anchor a tool just returned was refused (rc=$rc): $out"
# control: a different comment id in the same URL shape is still refused
out=$(run_gate SendMessage message "see https://forge/x/issues/787#issuecomment-165926" "$T1f"); rc=$?
[[ $rc -eq 2 ]] && pass "control: an unminted comment id in the same URL shape is still refused" \
  || fail "control: an unminted comment id in a URL anchor was allowed (rc=$rc): $out"
# control: a truncated id in the full URL form is still refused (right bound kept)
out=$(run_gate SendMessage message "see https://forge/x/issues/787#issuecomment-16592" "$T1f"); rc=$?
[[ $rc -eq 2 ]] && pass "control: a truncated id in the full URL form is still refused (right bound kept)" \
  || fail "control: a truncated full-form id matched inside the real one (rc=$rc): $out"

# --- 1g. (c153733) a commit SHA at the START of a tool-output LINE is allowed. A
#     multi-line tool result (git ls-remote: one "<sha>\trefs/heads/<branch>" row per line) has a REAL
#     newline right before the second SHA; re-serializing the parsed JSON with json.dumps turns that
#     real newline into the two PRINTABLE characters "\" and "n", so the character the old code
#     actually searched before the SHA was the letter "n" — alphanumeric, and the left-boundary check
#     silently refused an id that was plainly present. ---
T1g="$TMP/t1g.jsonl"
SHA_LINE2="2bdf7a11c91234567890abcdef1234567890abcd"
mktranscript "$T1g" "{\"type\":\"tool_result\",\"content\":\"11538e2dabc1234567890abcdef1234567890ab\\trefs/heads/main\\n${SHA_LINE2}\\trefs/heads/dev\"}"
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see $SHA_LINE2 for context" "$T1g"); rc=$?
[[ $rc -eq 0 ]] && pass "a commit SHA at the START of a tool-output line (after a real newline) is allowed" \
  || fail "a SHA at the start of a tool-output line was wrongly refused (rc=$rc): $out"
# control: the SHA on the FIRST line (no preceding newline at all) still matches, as it always did
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see 11538e2d for context" "$T1g"); rc=$?
[[ $rc -eq 0 ]] && pass "control: a SHA prefix on the transcript's very first line still matches" \
  || fail "control: a SHA prefix on the first line was wrongly refused (rc=$rc): $out"

# --- 1h. a tool's own BARE NUMERIC id field (not embedded in any string — a JSON
#     number, e.g. a Gitea MCP tool's own `"comment_id": 165925`) is now searchable text too, so a
#     short "c<N>" citation of it is allowed. ---
T1h="$TMP/t1h.jsonl"
mktranscript "$T1h" '{"type":"tool_result","comment_id":165925,"issue_number":9,"success":true}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c165925 for context" "$T1h"); rc=$?
[[ $rc -eq 0 ]] && pass "a bare numeric comment_id field, cited as c<N>: allowed" \
  || fail "a bare numeric comment_id field was not recognized (rc=$rc): $out"
# control: a DIFFERENT number in the same shape (e.g. issue_number) must not satisfy a different id
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c999999 for context" "$T1h"); rc=$?
[[ $rc -eq 2 ]] && pass "control: an unminted short-comment id is still refused even with other bare numbers present" \
  || fail "control: an unrelated bare number let an unminted id through (rc=$rc): $out"

# --- 1i. coa SEND-BACK on a prior PR (c189239): the bare-digits variant used to be unscoped, so a
#     made-up comment id passed whenever its digits merely coincided with ANY number leaf anywhere in
#     the transcript — a port, a run id, a byte count, a token count. None of those name a comment;
#     only a "comment_id" field, an "id" field inside a comment object, or "comment NNN" prose does. ---
T1i="$TMP/t1i.jsonl"
mktranscript "$T1i" '{"type":"tool_result","content":"listening on port 3100, run 23519"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c3100 for context" "$T1i"); rc=$?
[[ $rc -eq 2 ]] && pass "coa c189239: a port number coinciding with a guessed comment id is refused" \
  || fail "coa c189239: a port number let a guessed comment id through (rc=$rc): $out"

T1i2="$TMP/t1i2.jsonl"
mktranscript "$T1i2" '{"type":"tool_result","run_id":165925}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c165925 for context" "$T1i2"); rc=$?
[[ $rc -eq 2 ]] && pass "coa c189239: a run_id field coinciding with a guessed comment id is refused" \
  || fail "coa c189239: a run_id field let a guessed comment id through (rc=$rc): $out"

T1i3="$TMP/t1i3.jsonl"
mktranscript "$T1i3" '{"type":"tool_result","content":"wrote 165925 bytes"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c165925 for context" "$T1i3"); rc=$?
[[ $rc -eq 2 ]] && pass "coa c189239: a byte count coinciding with a guessed comment id is refused" \
  || fail "coa c189239: a byte count let a guessed comment id through (rc=$rc): $out"

# control: a REAL comment_id field with the same digits is still allowed — this is the legitimate
# case the bare-digits mechanism exists for, not something this fix should also close.
T1i4="$TMP/t1i4.jsonl"
mktranscript "$T1i4" '{"type":"tool_result","comment_id":165925}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c165925 for context" "$T1i4"); rc=$?
[[ $rc -eq 0 ]] && pass "control: a real comment_id field with the same digits is still allowed" \
  || fail "control: a real comment_id field was wrongly refused (rc=$rc): $out"

# control: an "id" field inside a single comment object (a forge comment-LISTING tool's own per-comment
# shape — an "id" alongside a "body") also counts; an "id" field on an unrelated object (no "body"
# sibling — an issue, a PR) does not.
T1i5="$TMP/t1i5.jsonl"
mktranscript "$T1i5" '{"type":"tool_result","comments":[{"id":165925,"body":"text","user":"someone"}]}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c165925 for context" "$T1i5"); rc=$?
[[ $rc -eq 0 ]] && pass "coa c189239: an id field inside a comment object (with a body sibling) is allowed" \
  || fail "coa c189239: an id field inside a comment object was wrongly refused (rc=$rc): $out"

T1i6="$TMP/t1i6.jsonl"
mktranscript "$T1i6" '{"type":"tool_result","issue":{"id":165925,"title":"not a comment"}}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c165925 for context" "$T1i6"); rc=$?
[[ $rc -eq 2 ]] && pass "coa c189239: an id field on a NON-comment object (no body sibling) is refused" \
  || fail "coa c189239: an id field on an unrelated object was wrongly allowed (rc=$rc): $out"

# control: the "comment NNN" prose form (cos dispatch's own third id-bearing context)
T1i7="$TMP/t1i7.jsonl"
mktranscript "$T1i7" '{"type":"tool_result","content":"see comment 165925 above for the full details"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c165925 for context" "$T1i7"); rc=$?
[[ $rc -eq 0 ]] && pass "coa c189239: \"comment NNN\" prose counts as an id-bearing context" \
  || fail "coa c189239: \"comment NNN\" prose was not recognized (rc=$rc): $out"

# --- 1i8. gap 1: a guessed comment id that equals a DIFFERENT, already-settled
#     comment's id — seen only via a listing, not a create call — must not pass on that coincidence
#     alone when it sits close to one a create call genuinely minted in this same transcript. Both
#     observed cases were a post batched with a message citing a guessed id; the hook allowed it, and
#     the real id differed. ---
T1i8="$TMP/t1i8.jsonl"
mktranscript "$T1i8" \
  '{"type":"tool_result","comment_id":200100}' \
  '{"type":"tool_result","comments":[{"id":200080,"body":"an older, unrelated comment","user":"someone"}]}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c200080 for context" "$T1i8"); rc=$?
[[ $rc -eq 2 ]] && pass "gap 1: a guessed id matching a NEARBY but different comment's id (not the one minted) is refused" \
  || fail "gap 1: a near-miss guessed id was wrongly allowed (rc=$rc): $out"
# control: citing the id a create call ACTUALLY minted, same transcript, still allows
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c200100 for context" "$T1i8"); rc=$?
[[ $rc -eq 0 ]] && pass "gap 1 control: citing the id actually minted (exact match) still allows" \
  || fail "gap 1 control: the actually-minted id was wrongly refused (rc=$rc): $out"
# control: a comment id far from any mint (outside the near-miss window) is unaffected by this guard
T1i9="$TMP/t1i9.jsonl"
mktranscript "$T1i9" \
  '{"type":"tool_result","comment_id":200100}' \
  '{"type":"tool_result","comments":[{"id":100000,"body":"a long-settled, unrelated comment","user":"someone"}]}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c100000 for context" "$T1i9"); rc=$?
[[ $rc -eq 0 ]] && pass "gap 1 control: a seen id far outside the near-miss window is unaffected" \
  || fail "gap 1 control: a far-away, genuinely seen id was wrongly refused (rc=$rc): $out"

# --- 1j. (cisa P1): only tool RESULTS and user/peer messages count as "minted" — the
#     assistant's OWN text and its own tool_use.input never do. A top-level "assistant" entry is the
#     model's own turn; Claude Code wraps a real tool_result the same way it wraps a genuine human
#     prompt (both arrive as a "user"-type entry), so excluding only "assistant" keeps both. ---
T1j="$TMP/t1j.jsonl"
mktranscript "$T1j" '{"type":"assistant","tool_use_input":{"message":"see c555556 for context"}}'
out=$(run_gate SendMessage message "see c555556 for context" "$T1j"); rc=$?
[[ $rc -eq 2 ]] && pass "an id seen ONLY in an earlier assistant tool_use input is refused" \
  || fail "an id from an assistant tool_use input was wrongly allowed (rc=$rc): $out"
# the mirror control: the SAME id, this time seen in a genuine tool RESULT, is allowed
T1j2="$TMP/t1j2.jsonl"
mktranscript "$T1j2" '{"type":"tool_result","content":"comment posted: https://forge/x/issues/9#issuecomment-555557"}'
out=$(run_gate SendMessage message "see c555557 for context" "$T1j2"); rc=$?
[[ $rc -eq 0 ]] && pass "control: the same id shape seen in an earlier tool_result is allowed" \
  || fail "control: an id seen in a tool_result was wrongly refused (rc=$rc): $out"
# assistant PROSE (not a tool_use input, just the model's own text) is excluded the same way
T1j3="$TMP/t1j3.jsonl"
mktranscript "$T1j3" '{"type":"assistant","content":"I will cite c555558 once it exists"}'
out=$(run_gate SendMessage message "see c555558 for context" "$T1j3"); rc=$?
[[ $rc -eq 2 ]] && pass "an id seen only in the assistant's OWN prose is refused" \
  || fail "an id in assistant prose was wrongly allowed (rc=$rc): $out"
# item 3: the PENDING call's own body, already flushed to the transcript (as an
# assistant tool_use entry, the live timing case the docstring names) must not satisfy itself
T1j4="$TMP/t1j4.jsonl"
mktranscript "$T1j4" '{"type":"assistant","tool_use_input":{"name":"SendMessage","input":{"message":"confirming c555559 now"}}}'
out=$(run_gate SendMessage message "confirming c555559 now" "$T1j4"); rc=$?
[[ $rc -eq 2 ]] && pass "item 3: the pending call's own body, already flushed as a tool_use entry, does not satisfy itself" \
  || fail "item 3: the pending call's own flushed body wrongly allowed itself (rc=$rc): $out"

# --- 2. the SAME id with no earlier occurrence is refused ---
T2="$TMP/t2.jsonl"
mktranscript "$T2" '{"type":"tool_result","content":"unrelated"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c76292 for context" "$T2"); rc=$?
[[ $rc -eq 2 ]] && pass "id with no earlier occurrence: refused" \
  || fail "id with no earlier occurrence was allowed (rc=$rc): $out"

# --- 2b. a DIFFERENT installation's server label still refuses — the suffix match does not depend
#     on which org/instance name sits between the two leading "__" markers ---
T2b="$TMP/t2b.jsonl"
mktranscript "$T2b" '{"type":"tool_result","content":"unrelated"}'
out=$(run_gate mcp__some-other-org__gitea_comment_on_issue comment "see c76292 for context" "$T2b"); rc=$?
[[ $rc -eq 2 ]] && pass "a differently-prefixed MCP tool name is still gated by its suffix: refused" \
  || fail "a differently-prefixed MCP tool name was not gated (rc=$rc): $out"

# --- 2c. the exact surface named in the fleet-wide SEND-BACK request: a peer-DM tool over MCP,
#     citing a guessed forge comment id in the same batch as the post that would create it ---
T2c="$TMP/t2c.jsonl"
mktranscript "$T2c" '{"type":"tool_result","content":"unrelated"}'
out=$(run_gate mcp__ccd_session_mgmt__send_message message "see c120571 for context" "$T2c"); rc=$?
[[ $rc -eq 2 ]] && pass "a guessed comment id cited over an MCP send-message tool: refused" \
  || fail "a guessed comment id over an MCP send-message tool was not gated (rc=$rc): $out"

# --- 2d. the known-good mirror: the SAME tool, citing an id that was actually minted first ---
T2d="$TMP/t2d.jsonl"
mktranscript "$T2d" '{"type":"tool_result","content":"comment posted: https://forge/x/issues/9#issuecomment-120571"}'
out=$(run_gate mcp__ccd_session_mgmt__send_message message "see c120571 for context" "$T2d"); rc=$?
[[ $rc -eq 0 ]] && pass "a REAL comment id cited over an MCP send-message tool, minted first: allowed" \
  || fail "a real, earlier-minted comment id over an MCP send-message tool was wrongly blocked (rc=$rc): $out"

# --- 3. an id the USER typed this turn is allowed ---
T3="$TMP/t3.jsonl"
mktranscript "$T3" '{"type":"tool_result","content":"unrelated"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "re your c99999" "$T3" "please reply to c99999"); rc=$?
[[ $rc -eq 0 ]] && pass "id present in the user's own prompt: allowed" \
  || fail "id in the user's prompt was blocked: $out"

# --- 4. a placeholder is refused regardless of transcript content ---
T4="$TMP/t4.jsonl"
mktranscript "$T4" '{"type":"tool_result","content":"#i=PENDING appears right here, verbatim"}'
out=$(run_gate mcp__perpetuator__state_item_upsert notes "card #i=PENDING" "$T4"); rc=$?
[[ $rc -eq 2 ]] && pass "#i=PENDING placeholder: refused even if the literal text is in the transcript" \
  || fail "placeholder was allowed (rc=$rc): $out"

out=$(run_gate SendMessage message "ping <id> when ready" "$T4"); rc=$?
[[ $rc -eq 2 ]] && pass "angle-bracket placeholder <id>: refused" \
  || fail "angle-bracket placeholder was allowed (rc=$rc): $out"

out=$(run_gate SendMessage message "see the <comment-id> once minted" "$T4"); rc=$?
[[ $rc -eq 2 ]] && pass "angle-bracket placeholder <comment-id>: refused" \
  || fail "angle-bracket placeholder <comment-id> was allowed (rc=$rc): $out"

# --- 4b. ordinary Markdown/HTML tags are NOT placeholders — the fleet ships a <sub> footer routinely ---
out=$(run_gate SendMessage message "posted.

<sub>Seat: some-seat</sub>" "$T4"); rc=$?
[[ $rc -eq 0 ]] && pass "a <sub>...</sub> attribution footer: not a placeholder, allowed" \
  || fail "a <sub> footer was refused as a placeholder (rc=$rc): $out"

out=$(run_gate SendMessage message "<details><summary>more</summary>text</details>" "$T4"); rc=$?
[[ $rc -eq 0 ]] && pass "<details><summary> markup: not a placeholder, allowed" \
  || fail "<details>/<summary> markup was refused as a placeholder (rc=$rc): $out"

# --- 4c. a placeholder INSIDE a fenced example is stripped before the placeholder check runs,
#     same as a real id would be (the docstring's own ordering claim) ---
out=$(run_gate SendMessage message 'example: ```see #i=<uuid> in the old format```' "$T4"); rc=$?
[[ $rc -eq 0 ]] && pass "placeholder inside a fenced block: not flagged" \
  || fail "placeholder inside a fenced block was refused (rc=$rc): $out"

# --- 4d. an all-digit run (a date, a count) is not a commit sha ---
T4d="$TMP/t4d.jsonl"
mktranscript "$T4d" '{"type":"tool_result","content":"unrelated"}'
out=$(run_gate SendMessage message "landed on 20261028" "$T4d"); rc=$?
[[ $rc -eq 0 ]] && pass "an 8-digit date is not treated as a commit sha: allowed" \
  || fail "an 8-digit date was refused as a commit sha (rc=$rc): $out"

# --- 5. an id inside a FENCED code block the body quotes is not flagged ---
T5="$TMP/t5.jsonl"
mktranscript "$T5" '{"type":"tool_result","content":"unrelated"}'
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment 'example: ```see c12345 in the old format```' "$T5"); rc=$?
[[ $rc -eq 0 ]] && pass "id inside a fenced block: not flagged" \
  || fail "id inside a fenced block was blocked: $out"

# --- 6. an ungated tool is never touched ---
T6="$TMP/t6.jsonl"
mktranscript "$T6" '{"type":"tool_result","content":"unrelated"}'
out=$(run_gate SomeOtherTool comment "see c76292" "$T6"); rc=$?
[[ $rc -eq 0 ]] && pass "a tool not in the declared list: never checked" \
  || fail "an undeclared tool was blocked: $out"

# --- 7. malformed stdin fails OPEN, and says so (cisa non-blocking note 1, c138010) ---
out=$(printf 'not json' | GOVERNANCE_GATED_TOOLS="$GATED" python3 "$HOOK" 2>&1); rc=$?
[[ $rc -eq 0 ]] && pass "malformed hook payload: fails open (rc 0), not a refusal" \
  || fail "malformed payload did not fail open (rc=$rc)"
[[ "$out" == *"not checking"* ]] && pass "malformed hook payload: says it is NOT CHECKING, not silently clean" \
  || fail "malformed hook payload failed open with no 'not checking' signal: $out"

# --- 7b. an UNREADABLE transcript (path given, file absent) fails open, and says so too ---
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c76292 for context" "$TMP/no-such-transcript.jsonl" 2>&1); rc=$?
[[ $rc -eq 0 ]] && pass "unreadable transcript: fails open (rc 0)" \
  || fail "unreadable transcript did not fail open (rc=$rc)"
[[ "$out" == *"not checking"* ]] && pass "unreadable transcript: says it is NOT CHECKING, not silently clean" \
  || fail "unreadable transcript failed open with no 'not checking' signal: $out"

# --- 7c. no transcript_path AT ALL in the hook payload fails open, and says so ---
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c76292 for context" "" 2>&1); rc=$?
[[ $rc -eq 0 ]] && pass "no transcript_path in the payload: fails open (rc 0)" \
  || fail "no transcript_path did not fail open (rc=$rc)"
[[ "$out" == *"not checking"* ]] && pass "no transcript_path: says it is NOT CHECKING, not silently clean" \
  || fail "no transcript_path failed open with no 'not checking' signal: $out"

# --- 7d. gap 2: the FAST read is bounded to a tail window, but an id minted further
#     back than it now falls back to a full, unbounded re-parse before refusing — a session whose
#     transcript is far larger than the window (one observed case: ~89 MB) no longer refuses an id
#     minted near the start as if it were never minted at all. Built with python for speed — bash
#     line-by-line padding of this size is minutes slower for no benefit. ---
T7D_FAR="$TMP/t7d-far.jsonl"
T7D_NEAR="$TMP/t7d-near.jsonl"
python3 - "$T7D_FAR" "$T7D_NEAR" <<'PY'
import json, sys
far, near = sys.argv[1], sys.argv[2]
mint = json.dumps({"type": "tool_result", "content": "comment posted: https://forge/x/issues/9#issuecomment-999001"}) + "\n"
pad = json.dumps({"type": "tool_result", "content": "x" * 500}) + "\n"
pad_count = (11 * 1024 * 1024) // len(pad)  # ~11 MB of padding: past the 10 MB tail window
with open(far, "w") as fh:
    fh.write(mint)              # the real mint sits BEFORE 11 MB of padding -> falls outside the tail window
    for _ in range(pad_count):
        fh.write(pad)
with open(near, "w") as fh:
    for _ in range(pad_count):  # ~11 MB of padding FIRST
        fh.write(pad)
    fh.write(mint)               # the real mint sits in the last few hundred bytes -> inside the tail window
PY
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c999001 for context" "$T7D_FAR"); rc=$?
[[ $rc -eq 0 ]] && pass "an id minted before the tail-read window is recovered by the unbounded fallback" \
  || fail "an id minted outside the 10 MB tail window was wrongly refused (rc=$rc): $out"
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c999001 for context" "$T7D_NEAR"); rc=$?
[[ $rc -eq 0 ]] && pass "the same id minted INSIDE the tail-read window is still found (fast path, no fallback needed)" \
  || fail "an id minted inside the 10 MB tail window was not found (rc=$rc): $out"
# control: the unbounded fallback is not an always-allow — an id genuinely absent from an
# over-the-window file (never minted anywhere, not just outside the tail) is still refused
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c999002 for context" "$T7D_FAR"); rc=$?
[[ $rc -eq 2 ]] && pass "control: an id never minted at all, in an over-the-window file, is still refused" \
  || fail "control: a never-minted id in a large file was wrongly allowed (rc=$rc): $out"

# --- 8. a MISSING gated-tool list fails open, and says so — never a silent allow ---
T8="$TMP/t8.jsonl"
mktranscript "$T8" '{"type":"tool_result","content":"unrelated"}'
MISSING="$TMP/does-not-exist.json"
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c76292 for context" "$T8" "" "$MISSING" 2>&1); rc=$?
[[ $rc -eq 0 ]] && pass "no gated-tool list: fails open (rc 0)" \
  || fail "no gated-tool list did not fail open (rc=$rc)"
[[ "$out" == *"not checking"* ]] && pass "no gated-tool list: says it is NOT CHECKING, not silently clean" \
  || fail "no gated-tool list allowed with no 'not checking' signal: $out"

# --- 9. a VALID but EMPTY gated-tool list ({}) is "checked, nothing gated" — distinct from a missing
#     or unreadable one. Only the stderr note tells the two apart; this is mutant M7 (coa SEND-BACK on
#     a prior PR, `is None` → `not gated` would treat {} the same as "not checking"). ---
T9="$TMP/t9.jsonl"
mktranscript "$T9" '{"type":"tool_result","content":"unrelated"}'
EMPTY="$TMP/empty-gated.json"
printf '{}\n' > "$EMPTY"
out=$(run_gate mcp__perpetuator__gitea_comment_on_issue comment "see c76292 for context" "$T9" "" "$EMPTY" 2>&1); rc=$?
[[ $rc -eq 0 ]] && pass "an empty-but-valid gated-tool list ({}): allowed (nothing is gated)" \
  || fail "an empty gated-tool list wrongly blocked (rc=$rc): $out"
[[ "$out" != *"not checking"* ]] && pass "an empty-but-valid gated-tool list ({}): no 'not checking' note — it WAS checked" \
  || fail "an empty gated-tool list ({}) wrongly printed 'not checking': $out"

echo "── id-provenance-gate: the REAL transcript line shapes (coa SEND-BACK c201689) — every KAT below"
echo "   is built from the harness's own captured shape, not a hand-written stub"

# --- R1. in the real shape: a REPLAYED assistant turn (api-request-blob) is the SAME
#     content as a live one, and must be excluded the same way. ---
TR1="$TMP/r1.jsonl"
mktranscript "$TR1" "$(real_replayed_assistant_line 'see c555601 for context')"
out=$(run_gate SendMessage message "see c555601 for context" "$TR1"); rc=$?
[[ $rc -eq 2 ]] && pass "real shape: an id seen only in a REPLAYED assistant turn (api-request-blob) is refused" \
  || fail "real shape: a replayed assistant turn's own text was wrongly allowed (rc=$rc): $out"
# control: the same id, this time in a real tool_result, allows
TR1b="$TMP/r1b.jsonl"
mktranscript "$TR1b" "$(real_tool_result_line '{"comment_id":555602}')"
out=$(run_gate SendMessage message "see c555602 for context" "$TR1b"); rc=$?
[[ $rc -eq 0 ]] && pass "real shape control: the same id shape in a real tool_result is allowed" \
  || fail "real shape control: a real tool_result was wrongly refused (rc=$rc): $out"
# control: a LIVE assistant turn (type:"assistant", the stub shape) is excluded too
TR1c="$TMP/r1c.jsonl"
mktranscript "$TR1c" "$(real_assistant_text_line 'mentioning c555603')" "$(real_assistant_tool_use_line 'see c555603')"
out=$(run_gate SendMessage message "see c555603 for context" "$TR1c"); rc=$?
[[ $rc -eq 2 ]] && pass "real shape control: a LIVE assistant turn (prose and its own tool_use) is still excluded" \
  || fail "real shape control: a live assistant turn was wrongly allowed (rc=$rc): $out"

# --- R2. cos dispatch / cisa c201669 finding 2: model-written text still counts as a mint through a
#     compaction summary — a "summary" line, or a "user" line marked isCompactSummary. ---
TR2="$TMP/r2.jsonl"
mktranscript "$TR2" "$(real_summary_line 'earlier we discussed c555604')"
out=$(run_gate SendMessage message "see c555604 for context" "$TR2"); rc=$?
[[ $rc -eq 2 ]] && pass "a compaction summary (type:summary) is excluded — the model wrote that text" \
  || fail "a compaction summary's own text was wrongly allowed (rc=$rc): $out"
TR2b="$TMP/r2b.jsonl"
mktranscript "$TR2b" "$(real_compact_user_line 'earlier we discussed c555605')"
out=$(run_gate SendMessage message "see c555605 for context" "$TR2b"); rc=$?
[[ $rc -eq 2 ]] && pass "a compaction summary wrapped as a user turn (isCompactSummary) is excluded too" \
  || fail "an isCompactSummary user line was wrongly allowed (rc=$rc): $out"
# control: a genuine human prompt (same "user" wrapper, no isCompactSummary flag) still allows
TR2c="$TMP/r2c.jsonl"
mktranscript "$TR2c" "$(real_user_prompt_line 'please see c555606')"
out=$(run_gate SendMessage message "see c555606 for context" "$TR2c"); rc=$?
[[ $rc -eq 0 ]] && pass "control: a genuine user-typed prompt (no isCompactSummary flag) still allows" \
  || fail "control: a genuine user prompt was wrongly refused (rc=$rc): $out"

# --- R3. retry-bypass: this hook's own prior refusal, echoed back as a failed tool result, must not
#     become its own provenance (coa SEND-BACK c201689 finding 1). ---
TR3="$TMP/r3.jsonl"
mktranscript "$TR3" "$(real_denial_echo_line "BLOCKED: cites 'c555607' (short-comment), which no earlier tool result or user message in this transcript contains — cite it after the call that mints it has answered.")"
out=$(run_gate SendMessage message "see c555607 for context" "$TR3"); rc=$?
[[ $rc -eq 2 ]] && pass "a retried call's own prior BLOCKED refusal, echoed back as a failed tool result, is never its own provenance" \
  || fail "a denial echo was wrongly treated as provenance (rc=$rc): $out"
# control: an is_error tool result that is NOT a denial echo still doesn't count as provenance either
TR3b="$TMP/r3b.jsonl"
mktranscript "$TR3b" "$(real_error_tool_result_line '{"error":"not found","comment_id":555608}')"
out=$(run_gate SendMessage message "see c555608 for context" "$TR3b"); rc=$?
[[ $rc -eq 2 ]] && pass "control: an is_error tool result's own content is never provenance, denial echo or not" \
  || fail "control: an is_error tool result's content was wrongly treated as provenance (rc=$rc): $out"
# a denial echo WITHOUT is_error set (isolates the BLOCKED-text skip from the is_error skip): still
# never its own provenance, whichever wrapper happens to carry the text
TR3c="$TMP/r3c.jsonl"
mktranscript "$TR3c" "$(real_tool_result_line "BLOCKED: cites 'c555609' (short-comment), which no earlier tool result or user message in this transcript contains — cite it after the call that mints it has answered.")"
out=$(run_gate SendMessage message "see c555609 for context" "$TR3c"); rc=$?
[[ $rc -eq 2 ]] && pass "a denial echo with no is_error flag at all is still never its own provenance (the BLOCKED-text skip alone)" \
  || fail "a denial echo without is_error was wrongly treated as provenance (rc=$rc): $out"

# --- R3d. coa SEND-BACK c202763 on a prior PR: a queued_command attachment is how a subagent's result
#     and a peer's own message reach this session — real provenance, not the harness's own synopsis.
#     The PRE-FIX code excluded every type:"attachment" line outright, refusing both shapes below. ---
TR3d="$TMP/r3d.jsonl"
mktranscript "$TR3d" "$(real_queued_command_attachment_line 'subagent finished: see c555610' 'task-notification')"
out=$(run_gate SendMessage message "see c555610 for context" "$TR3d"); rc=$?
[[ $rc -eq 0 ]] && pass "A1: an id first seen in a subagent result (queued_command, task-notification) is allowed" \
  || fail "A1: a subagent result's queued_command attachment was wrongly refused (rc=$rc): $out"
TR3e="$TMP/r3e.jsonl"
mktranscript "$TR3e" "$(real_queued_command_attachment_line 'peer says: see c555611' 'peer-prompt')"
out=$(run_gate SendMessage message "see c555611 for context" "$TR3e"); rc=$?
[[ $rc -eq 0 ]] && pass "A2: an id first seen in a peer message (queued_command, peer prompt) is allowed" \
  || fail "A2: a peer message's queued_command attachment was wrongly refused (rc=$rc): $out"
# control: a DIFFERENT attachment (no queued_command marker) still carries no provenance
TR3f="$TMP/r3f.jsonl"
mktranscript "$TR3f" "$(real_other_attachment_line 'an image paste mentioning c555612')"
out=$(run_gate SendMessage message "see c555612 for context" "$TR3f"); rc=$?
[[ $rc -eq 2 ]] && pass "control: a non-queued_command attachment (an image paste) still carries no provenance" \
  || fail "control: a non-queued_command attachment was wrongly treated as provenance (rc=$rc): $out"

# --- R4. coa SEND-BACK c201689 finding 3: a tool result's JSON payload arrives as a STRING, not an
#     already-parsed object — id_context/minted_ids must parse it, not just search its raw text. ---
TR4="$TMP/r4.jsonl"
mktranscript "$TR4" "$(real_tool_result_line '{"comments":[{"id":201176,"body":"a real listing entry"}]}')"
out=$(run_gate SendMessage message "see c201176 for context" "$TR4"); rc=$?
[[ $rc -eq 0 ]] && pass "coa finding 3: a bare numeric id field inside a REAL (string-wrapped) tool result is allowed" \
  || fail "coa finding 3: a numeric id field in a real tool result was not recognised (rc=$rc): $out"
# control: a DIFFERENT number in the same real shape (run_id, not id-bearing) must not satisfy a guess
TR4b="$TMP/r4b.jsonl"
mktranscript "$TR4b" "$(real_tool_result_line '{"run_id":201176}')"
out=$(run_gate SendMessage message "see c201176 for context" "$TR4b"); rc=$?
[[ $rc -eq 2 ]] && pass "control: a run_id field in a real tool result does not let a guessed comment id through" \
  || fail "control: a run_id field wrongly let a guessed id through (rc=$rc): $out"

# --- R5. coa SEND-BACK c201689 finding 4 / field evidence E1: the card-anchor URL form, still
#     refused because "#i=" is bounded on the "e" of a preceding word like "state". ---
TR5="$TMP/r5.jsonl"
mktranscript "$TR5" "$(real_tool_result_line '{"url":"https://forge/x/state#i=0b1cd2e3-f4a5-6789-0abc-def123456789"}')"
out=$(run_gate SendMessage message "see https://forge/x/state#i=0b1cd2e3-f4a5-6789-0abc-def123456789" "$TR5"); rc=$?
[[ $rc -eq 0 ]] && pass "coa finding 4 / E1: a card-anchor URL (…state#i=<uuid>) a tool just returned now matches itself" \
  || fail "coa finding 4 / E1: the card-anchor URL was wrongly refused (rc=$rc): $out"
# control: a truncated uuid in the same URL form is still refused (right bound kept)
out=$(run_gate SendMessage message "see https://forge/x/state#i=0b1cd2e3-f4a5-6789-0abc-def1234" "$TR5"); rc=$?
[[ $rc -eq 2 ]] && pass "control: a truncated uuid in the same card-anchor URL form is still refused" \
  || fail "control: a truncated card-anchor uuid matched inside the real one (rc=$rc): $out"

# --- R6. cisa SEND-BACK c201669 finding 4 / coa finding 5: the near-miss guard, in the real shape —
#     a bare guess near a mint still refused; EITHER of two close mints allowed; a listing id cited by
#     its full forge anchor (not the bare "cN" guess form) allowed even when near a mint. ---
TR6="$TMP/r6.jsonl"
mktranscript "$TR6" \
  "$(real_tool_result_line '{"comment_id":556100}')" \
  "$(real_tool_result_line '{"comments":[{"id":556080,"body":"an older, unrelated comment"}]}')"
out=$(run_gate SendMessage message "see c556080 for context" "$TR6"); rc=$?
[[ $rc -eq 2 ]] && pass "real shape: a bare short-comment guess near a real mint (not the mint itself) is still refused" \
  || fail "real shape: a near-miss guess was wrongly allowed (rc=$rc): $out"
out=$(run_gate SendMessage message "see c556100 for context" "$TR6"); rc=$?
[[ $rc -eq 0 ]] && pass "real shape control: citing the id actually minted (exact match) still allows" \
  || fail "real shape control: the actually-minted id was wrongly refused (rc=$rc): $out"
# two close mints: citing EITHER one, by its own exact digits, allows regardless of the other
TR6b="$TMP/r6b.jsonl"
mktranscript "$TR6b" \
  "$(real_tool_result_line '{"comment_id":556100}')" \
  "$(real_tool_result_line '{"comment_id":556110}')"
out=$(run_gate SendMessage message "see c556100 for context" "$TR6b"); rc=$?
[[ $rc -eq 0 ]] && pass "coa finding 5: citing one of two close mints (c556100, the other at 556110) allows" \
  || fail "coa finding 5: one of two close mints was wrongly refused (rc=$rc): $out"
out=$(run_gate SendMessage message "see c556110 for context" "$TR6b"); rc=$?
[[ $rc -eq 0 ]] && pass "coa finding 5: citing the OTHER of the two close mints also allows" \
  || fail "coa finding 5: the other close mint was wrongly refused (rc=$rc): $out"
# a listing id cited by its full forge anchor (not the bare digit guess) allows even near a mint
TR6c="$TMP/r6c.jsonl"
mktranscript "$TR6c" \
  "$(real_tool_result_line '{"comment_id":556200}')" \
  "$(real_tool_result_line '{"content":"comment posted: https://forge/x/issues/9#issuecomment-556180"}')"
out=$(run_gate SendMessage message "see https://forge/x/issues/9#issuecomment-556180 for context" "$TR6c"); rc=$?
[[ $rc -eq 0 ]] && pass "coa finding 5: a listing id cited by its full forge anchor, near a mint, still allows" \
  || fail "coa finding 5: a verbatim forge-anchor citation near a mint was wrongly refused (rc=$rc): $out"

# --- R7 (coa field evidence E3): a subagent's hand-back report is itself a tool result to the parent
#     session — an id the subagent's own call minted, relayed in that hand-back, counts as seen. ---
TR7="$TMP/r7.jsonl"
mktranscript "$TR7" "$(real_tool_result_line '{"content":"Subagent report: posted comment c556300 on the ticket."}')"
out=$(run_gate SendMessage message "see c556300 for context" "$TR7"); rc=$?
[[ $rc -eq 0 ]] && pass "coa E3: an id relayed in a subagent's own hand-back (itself a tool result) is allowed" \
  || fail "coa E3: an id relayed via a subagent hand-back was wrongly refused (rc=$rc): $out"

# --- R8. refusal laundering: when this hook refuses a call, the harness writes ONE transcript line that
#     carries the refusal text twice — inside the is_error tool_result AND as a top-level
#     `toolUseResult` string ("Error: PreToolUse:<tool> hook error: [command hook N]: BLOCKED: ...").
#     The second copy must not become provenance, or a fabricated id passes on its second attempt. ---
real_refusal_line() {  # real_refusal_line <refusal-text> <toolUseResult-text> -> the real two-copy line
  python3 -c 'import json,sys; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"tool_result","is_error":True,"content":sys.argv[1],"tool_use_id":"t"}]},"toolUseResult":sys.argv[2]}))' "$1" "$2"
}
REFUSAL="PreToolUse:SendMessage hook error: [command hook 1]: BLOCKED: cites '#issuecomment-999999' (issuecomment), which no earlier tool result or user message contains."
TR8="$TMP/r8.jsonl"
mktranscript "$TR8" "$(real_refusal_line "$REFUSAL" "Error: $REFUSAL")"
out=$(run_gate SendMessage message "see https://forge/x/pulls/7#issuecomment-999999 for context" "$TR8"); rc=$?
[[ $rc -eq 2 ]] && pass "real shape: a refusal line (is_error block plus top-level toolUseResult) is not its own provenance" \
  || fail "real shape: a refusal line laundered its own id (rc=$rc): $out"
# a FAILED Bash call: is_error inner content plus a top-level "Error: Exit code N" toolUseResult. The
# output of a failed command (a SHA a failed push printed) is still something the agent saw.
SHA_FAIL="1a2b3c4d5e6f708192a3b4c5d6e7f8091a2b3c4d"
TR8b="$TMP/r8b.jsonl"
mktranscript "$TR8b" "$(real_refusal_line "Exit code 1
rejected: tip
$SHA_FAIL local" "Error: Exit code 1
rejected: tip
$SHA_FAIL local")"
out=$(run_gate SendMessage message "local tip was $SHA_FAIL" "$TR8b"); rc=$?
[[ $rc -eq 0 ]] && pass "a SHA printed by a FAILED command (is_error block plus top-level Error: toolUseResult) is allowed" \
  || fail "a failed command's SHA was refused (rc=$rc): $out"
# isolates the contains-match: no is_error anywhere, the wrapper sits mid-string rather than at its start
TR8c="$TMP/r8c.jsonl"
mktranscript "$TR8c" "$(real_tool_result_line "Error: PreToolUse:SendMessage hook error: [command hook 2]: BLOCKED: cites 'c888802' (short-comment), which no earlier result contains.")"
out=$(run_gate SendMessage message "see c888802 for context" "$TR8c"); rc=$?
[[ $rc -eq 2 ]] && pass "a wrapped refusal (hook error: ... BLOCKED:) with no is_error flag is never provenance" \
  || fail "a wrapped refusal without is_error counted as provenance (rc=$rc): $out"
# control: text that merely mentions "hook error:" with no denial after it is still ordinary output
TR8d="$TMP/r8d.jsonl"
mktranscript "$TR8d" "$(real_tool_result_line "a hook error: was logged while posting comment 888803")"
out=$(run_gate SendMessage message "see c888803 for context" "$TR8d"); rc=$?
[[ $rc -eq 0 ]] && pass "control: output mentioning 'hook error:' without a BLOCKED denial after it still counts" \
  || fail "control: an unrelated 'hook error:' mention was wrongly dropped (rc=$rc): $out"

# only the cited-id token of a quoted refusal is dropped; the rest of the same output stays provenance
SHA_Q="4f1e2d3c5b6a79880123456789abcdef01234567"
QUOTED="PreToolUse:SendMessage hook error: [command hook 1]: BLOCKED: cites 'c777001' (short-comment), which no earlier tool result or user message contains."
TR8e="$TMP/r8e.jsonl"
mktranscript "$TR8e" "$(python3 -c 'import json,sys; t=sys.argv[1]+"\n"+sys.argv[2]; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":t}]},"toolUseResult":{"stdout":t,"stderr":""}}))' "$QUOTED" "commit $SHA_Q")"
out=$(run_gate SendMessage message "tip $SHA_Q" "$TR8e"); rc=$?
[[ $rc -eq 0 ]] && pass "output that quotes a refusal still carries its OTHER ids (a real SHA is allowed)" \
  || fail "a SHA beside a quoted refusal was dropped with it (rc=$rc): $out"
out=$(run_gate SendMessage message "see c777001 now" "$TR8e"); rc=$?
[[ $rc -eq 2 ]] && pass "the id the quoted refusal cited is still refused" \
  || fail "the id inside a quoted refusal became provenance (rc=$rc): $out"
TR8f="$TMP/r8f.jsonl"
mktranscript "$TR8f" "$(python3 -c 'import json,sys; t=[{"type":"text","text":"Report: tip is "+sys.argv[2]+". The gate said: Error: "+sys.argv[1]}]; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":t}]},"toolUseResult":t}))' "$QUOTED" "$SHA_Q")"
out=$(run_gate SendMessage message "tip $SHA_Q" "$TR8f"); rc=$?
[[ $rc -eq 0 ]] && pass "a subagent hand-back (list-valued toolUseResult) quoting a refusal still carries its real SHA" \
  || fail "a hand-back's SHA beside a quoted refusal was dropped (rc=$rc): $out"
out=$(run_gate SendMessage message "see c777001 now" "$TR8f"); rc=$?
[[ $rc -eq 2 ]] && pass "a hand-back quoting a refusal does not make the refused id provenance" \
  || fail "the refused id in a hand-back became provenance (rc=$rc): $out"

# the hook run BY HAND in a shell: the refusal reaches the transcript bare, after an exit-code prefix,
# with an inner result that is not is_error
TR8g="$TMP/r8g.jsonl"
mktranscript "$TR8g" "$(python3 -c 'import json,sys; t="Exit code 2\n"+sys.argv[1]; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":t}]},"toolUseResult":"Error: "+t}))' "BLOCKED: cites 'c777002' (short-comment), which no earlier tool result or user message contains.")"
out=$(run_gate SendMessage message "see c777002 now" "$TR8g"); rc=$?
[[ $rc -eq 2 ]] && pass "a refusal printed by a hand-run hook (exit-code prefix, no is_error) is never provenance" \
  || fail "a hand-run hook's refusal became provenance (rc=$rc): $out"
# an echo truncated before its closing quote
TR8h="$TMP/r8h.jsonl"
mktranscript "$TR8h" "$(real_tool_result_line "output cut off: BLOCKED: cites 'c777003")"
out=$(run_gate SendMessage message "see c777003 now" "$TR8h"); rc=$?
[[ $rc -eq 2 ]] && pass "a refusal echo truncated before its closing quote is never provenance" \
  || fail "a truncated refusal echo became provenance (rc=$rc): $out"
# a double quote or backslash-quote after "cites " is not this gate's output; a later real SHA survives
SHA_D="5a6b7c8d9e0f1a2b3c4d5e6f708192a3b4c5d6e7"
TR8i="$TMP/r8i.jsonl"
mktranscript "$TR8i" "$(real_tool_result_line "BLOCKED: cites \"x\" then commit $SHA_D and BLOCKED: cites \\'y\\' end")"
out=$(run_gate SendMessage message "tip $SHA_D" "$TR8i"); rc=$?
[[ $rc -eq 0 ]] && pass "a later real SHA is not swallowed by a non-matching double-quote or backslash-quote lookalike" \
  || fail "a real SHA was swallowed by an over-matching strip (rc=$rc): $out"

# --- R8w. a WORDED id in the refusal echo: the strip token stops at whitespace, so in
#     BLOCKED: cites 'comment 987654' the bare number survives. It must still not be provenance:
#     the worded kind matches only c<N>/issuecomment-<N> in text and the bare number only in id_context. ---
REFUSAL_W="PreToolUse:SendMessage hook error: [command hook 1]: BLOCKED: cites 'comment 987654' (worded-comment), which no earlier tool result or user message contains."
TR8w="$TMP/r8w.jsonl"
mktranscript "$TR8w" "$(real_refusal_line "$REFUSAL_W" "Error: $REFUSAL_W")"
out=$(run_gate SendMessage message "see comment 987654 for context" "$TR8w"); rc=$?
[[ $rc -eq 2 ]] && pass "R8w: a worded id's own two-copy refusal echo is not provenance for the retry"   || fail "R8w: a worded-id refusal laundered its own number (rc=$rc): $out"

# --- R9. regression KATs: three real shapes the older hook refused ---
SHA40="0123456789abcdef0123456789abcdef01234567"
TR9a="$TMP/r9a.jsonl"
mktranscript "$TR9a" "$(python3 -c 'import json,sys; s=sys.argv[1]; t="abc\n"+s+"\trefs/heads/main"; print(json.dumps({"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":t}]},"toolUseResult":{"stdout":t+"\n","stderr":""}}))' "$SHA40")"
out=$(run_gate SendMessage message "merged at $SHA40 today" "$TR9a"); rc=$?
[[ $rc -eq 0 ]] && pass "R9a: a full SHA at the start of a Bash result's second line is allowed" \
  || fail "R9a: a Bash-result SHA after a newline was refused (rc=$rc): $out"
TR9b="$TMP/r9b.jsonl"
mktranscript "$TR9b" "$(python3 -c 'import json,sys; t="peer: fix landed →"+sys.argv[1]+" on branch"; print(json.dumps({"type":"user","message":{"role":"user","content":t},"origin":{"body":t}}))' "9f8e7d6c")"
out=$(run_gate SendMessage message "see 9f8e7d6c for the fix" "$TR9b"); rc=$?
[[ $rc -eq 0 ]] && pass "R9b: a short SHA right after a non-ASCII character in a peer message is allowed" \
  || fail "R9b: a peer-message SHA after a non-ASCII char was refused (rc=$rc): $out"
TR9c="$TMP/r9c.jsonl"
mktranscript "$TR9c" "$(real_tool_result_line 'posted comment 210159 on the ticket')"
out=$(run_gate SendMessage message "see c210159 for context" "$TR9c"); rc=$?
[[ $rc -eq 0 ]] && pass "R9c: a short comment id cited as c<N> after a result saying 'comment <N>' is allowed" \
  || fail "R9c: a short comment id from prose was refused (rc=$rc): $out"

# --- R10. no ticket reference may live in the hook or this file: a rule stands on its own. Caught:
#     <name>#<digits>, and a hash-digits form after a space (a bare ticket number). Not caught: "#issuecomment-"
#     anchors, shell comment lines ("# text"), a "#!" line. The pattern is built from parts so this
#     file does not match itself. ---
HASH='#'
TICKET_RX="([A-Za-z0-9_.-]+| )${HASH}[0-9]+"
for f in "$HOOK" "${BASH_SOURCE[0]}"; do
  if grep -qE "$TICKET_RX" "$f"; then
    fail "$(basename "$f") holds a ticket reference: $(grep -noE "$TICKET_RX" "$f" | head -3 | tr '\n' ' ')"
  else
    pass "$(basename "$f") holds no ticket reference (<name>#<digits> or a bare #<digits>)"
  fi
done

echo
if [[ $fails -eq 0 ]]; then echo "  ✅ all checks passed"; exit 0
else echo "  ❌ $fails failed"; exit 1; fi
