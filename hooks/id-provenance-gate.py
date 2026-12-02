#!/usr/bin/env python3
"""id-provenance-gate.py — PreToolUse[declared message/comment-posting tools]: refuse a body that
cites an id no earlier tool result or user message contains.

  <hook JSON on stdin> | id-provenance-gate.py

WHY THIS EXISTS: a parallel tool batch cannot see its own sibling results. An agent that posts a
comment and, in the SAME batch, sends a message citing that comment's id is guessing the id — it has
not been returned yet. The guess is wrong (another comment's id, or nothing at all), and prose rules
asking agents to sequence these calls have not held across repeated measurement.

SHAPE: a floor gate, not advice — refuse first, explain on the channel the harness returns to the
model (stderr, exit 2), the same contract every hook in this directory uses. Exit 0 allows.

WHAT IT CHECKS: provenance, not correctness. An id copied from an earlier tool result that was itself
wrong still passes — this gate only proves the id was SEEN before, not that what it names is right.

WHICH TOOLS ARE GATED, AND NOT HERE: this file names no vendor tool and no installation's
fully-qualified tool path — those are the installation's own labels, not a rule this repo can state
once for every fleet (the server half of an MCP tool's name is whatever that installation calls it,
and a literal name baked into core is also exactly the kind of disclosure a shared repo must not
carry). The gated set and which field each one carries its outgoing body in are declared externally —
see LOADING THE GATED-TOOL LIST below — and a tool is gated either by an EXACT name match (a
harness-native tool, declared once and spelled the same everywhere a harness runs) or by its name
ENDING in "__" + a declared suffix (an MCP tool: the fully-qualified name carries one more "__"
segment naming the server instance, which this gate must not depend on, or it silently stops gating
the moment that instance is renamed, reinstalled, or run as a different one).

LOADING THE GATED-TOOL LIST: a JSON object, suffix/name → list of body field names, at
$GOVERNANCE_GATED_TOOLS, or ~/.governance/gated-tools.json when that is unset — the same
env-var-then-dotfile convention bin/redaction-check uses for its own private pattern list, and for
the same reason: a value this repo ships is a rule for every fleet, so the list of WHICH tools and
fields actually apply here can never be one of this repo's own files.

A MISSING OR UNREADABLE LIST MEANS "NOT CHECKING", NEVER A SILENT ALLOW: every call still exits 0 (a
mis-wired gate must not block every message in the fleet), but it says so on stderr first, the same
way redaction-check's own private-name leg reports NOT CHECKED rather than reporting clean.

READS: the hook's own JSON on stdin (`tool_name`, `tool_input`, `transcript_path`) — Claude Code's
PreToolUse hook contract. The transcript file, read fresh each call, holds exactly the turns and tool
results that happened BEFORE this pending call: a sibling call in the same parallel batch has not
written its result there yet, which is exactly the gap this gate exists to close.

FAILS OPEN on anything it cannot parse (no transcript path, unreadable file, malformed JSON, no
gated-tool list): a mis-wired gate should not block every message in the fleet. It fails open LOUDLY,
not silently, for the same reason `bash-safety-gate.sh` keeps the python3 fallback optional — a
missing dependency must not become an outage of every tool this gate sits in front of, but a mis-wired
install must still show itself on stderr as "not checking", never read as a clean pass. (Scope note,
not a contradiction of that file's own OPPOSITE choice there: that gate protects against a destructive
command, where failing closed is cheap; this one sits in front of ordinary comment/message tools used
constantly, where failing closed on a parse error would halt the fleet over this gate's own bug, not
the thing it checks for.)

ID SHAPES extracted from the OUTGOING body (never from the transcript — the transcript is only ever
searched, not parsed for ids):
  - a forge comment anchor:  #issuecomment-<digits>
  - a short comment form:    c<digits>        (a house convention: "c76292")
  - a worded comment form:   comment <digits> (4+ digits, any case: "comment 76292")
  - a state-card anchor:     #i=<token>       (a uuid, or a bare placeholder)
  - a commit sha:            a bare 7-40 hex-digit run, word-bounded

PLACEHOLDERS always refuse, independent of the transcript: `#i=PENDING` and an angle-bracket stand-in
whose name IS an id word (`<id>`, `<uuid>`, `<sha>`, `<comment-id>`, ...) are never a real id, so "it
doesn't appear yet" is not the finding — it should never have been typed as a citation at all. An
angle-bracket tag that is not an id word (`<sub>`, `<details>`, `<summary>`, ...) is ordinary Markdown
HTML, such as an attribution footer, and is never a placeholder.

FENCED CODE the body itself quotes (```...```) is stripped before extraction: a body illustrating or
quoting example text is not making a live citation, and flagging it would teach the rule's own
violators to stop reading the refusal.
"""
import json
import os
import re
import sys

GATED_TOOLS_ENV = "GOVERNANCE_GATED_TOOLS"
DEFAULT_GATED_TOOLS = os.path.join(os.path.expanduser("~"), ".governance", "gated-tools.json")

# Bounds the per-call cost of reading the transcript: without this, re-reading the whole file on
# every gated call scales with session length, and a long-running session pays that cost on every
# message it sends. The cost traded for the bound: an id minted further back than this window is
# treated as not seen (the same refusal as never minted at all), so a very long session citing a very
# old id would need this raised. 10 MB is several thousand ordinary turns deep — widen it if a real
# session shows a true citation falling outside the window.
MAX_TRANSCRIPT_READ_BYTES = 10 * 1024 * 1024

FENCE_RX = re.compile(r"```.*?```", re.DOTALL)

ID_PATTERNS = [
    ("issuecomment", re.compile(r"#issuecomment-(\d+)")),
    ("short-comment", re.compile(r"(?<![A-Za-z0-9_])c(\d{3,7})(?![A-Za-z0-9_])")),
    ("worded-comment", re.compile(r"(?i)(?<![A-Za-z0-9_])comment\s+(\d{4,9})(?![A-Za-z0-9_])")),
    ("card-anchor", re.compile(r"#i=([0-9a-fA-F-]{8,36})")),
    ("commit-sha", re.compile(r"(?<![A-Za-z0-9_])([0-9a-f]{7,40})(?![A-Za-z0-9_])")),
]
PLACEHOLDER_LITERAL_RX = re.compile(r"#i=PENDING\b")
PLACEHOLDER_TAG_RX = re.compile(r"<([A-Za-z][A-Za-z0-9_-]*)>")
# A bare word that NAMES an id, not an HTML/Markdown tag (<sub>, <details>, <summary>, ... are real
# markup the fleet ships routinely, e.g. an attribution footer, and are never a citation stand-in).
PLACEHOLDER_WORDS = {"id", "uuid", "sha", "hash", "token", "n", "num", "number", "pending"}


def _is_placeholder_word(name):
    key = name.lower().replace("-", "").replace("_", "")
    return key in PLACEHOLDER_WORDS or key.endswith(("id", "sha", "uuid"))


def load_gated_tools(path):
    """→ (dict name/suffix → (field, ...), note). The dict is None — never {} — when the list could
    not be used: None means 'not checking', {} would mean 'checked, nothing is gated'."""
    if not path or not os.path.isfile(path):
        return None, f"no gated-tool list at {path or '(unset)'}"
    try:
        with open(path, encoding="utf-8") as fh:
            raw = json.load(fh)
    except (OSError, ValueError) as e:
        return None, f"gated-tool list at {path} is unreadable: {e}"
    if not isinstance(raw, dict):
        return None, f"gated-tool list at {path} is not a JSON object"
    out = {}
    for name, fields in raw.items():
        if isinstance(name, str) and isinstance(fields, list) and fields and all(isinstance(f, str) for f in fields):
            out[name] = tuple(fields)
    return out, f"{len(out)} tool(s) declared"


def gated_fields(tool_name, gated):
    """The body-field names for tool_name, or None when it is not gated. An EXACT key match covers a
    harness-native tool name (spelled the same everywhere); a tool_name ENDING in "__" + a declared
    key covers an MCP tool whose fully-qualified name carries one more leading segment — the
    installation's own label for the server — that this gate must never depend on."""
    if tool_name in gated:
        return gated[tool_name]
    for name, fields in gated.items():
        if tool_name.endswith("__" + name):
            return fields
    return None


def strip_fences(text):
    return FENCE_RX.sub("", text)


def extract_ids(text):
    """Return [(kind, raw_match_string), ...] for every id-shaped reference in text.

    A span already claimed by an EARLIER pattern in ID_PATTERNS is never claimed again by a later
    one: "c120571" is both a short-comment (c + 6 digits) and a 7-char run of hex digits (c is a
    valid hex letter), and the two kinds check different things in the transcript — the short form's
    own id vs. a literal sha string that was never minted. Without this, a real, present short-comment
    citation is refused as an absent commit-sha. Patterns are listed most-specific first for exactly
    this reason."""
    claimed = []  # [(start, end), ...], in match order
    found = []
    for kind, rx in ID_PATTERNS:
        for m in rx.finditer(text):
            start, end = m.span()
            if any(start < c_end and end > c_start for c_start, c_end in claimed):
                continue
            raw = m.group(0)
            if kind == "commit-sha" and not re.search(r"[a-f]", raw):
                continue  # an all-digit run (a date, a count) is not a sha: a sha has a hex LETTER
            found.append((kind, raw))
            claimed.append((start, end))
    return found


def extract_placeholders(text):
    found = [m.group(0) for m in PLACEHOLDER_LITERAL_RX.finditer(text)]
    found += [m.group(0) for m in PLACEHOLDER_TAG_RX.finditer(text) if _is_placeholder_word(m.group(1))]
    return found


def id_variants(kind, raw_id):
    """Other textual forms the SAME id is known to appear under in a transcript. A house short-comment
    convention (c76292) and a forge's own anchor (#issuecomment-76292) can name the same comment; a
    literal string match on raw_id alone misses that every time one form was minted and the other is
    what got cited, which is the common case (a tool result returns the forge's full anchor, a human
    or an earlier turn writes the short form back).

    The anchor is searched WITHOUT its "#": a forge URL always puts the issue number right before it
    (".../issues/787#issuecomment-165925"), so a left bound tested on "#" always sees a digit there
    and a URL a tool just returned could never match itself. Bounded on "issuecomment-" instead, the
    left neighbour is the "#" (or a line start), which is never alphanumeric — so the bare form still
    matches inside the full "#issuecomment-" anchor, it just no longer REQUIRES the "#" to be the
    character right before the match.

    The bare digits are deliberately NOT a variant here (coa SEND-BACK c189239): they are
    checked separately, against `id_context` only (see `bare_digits` and `read_transcript` below), not
    against the whole flattened transcript — a port, a run id, a byte count or a token count sharing
    the same digits must never count as the comment id being "seen".

    A card anchor gets the SAME "#"-stripped treatment, for the same reason (coa SEND-BACK c201689,
    finding 4): a state URL always puts something word-like right before it (".../state#i=<uuid>"),
    so a left bound tested on "#" sees that word character, not the "#" itself, and a URL a tool just
    returned could never match itself. Bounded on "i=" instead, the left neighbour is the "#" (or a
    line start), which is never alphanumeric."""
    digits = re.search(r"\d+", raw_id)
    digits = digits.group(0) if digits else ""
    if kind in ("short-comment", "issuecomment", "worded-comment"):
        return {f"c{digits}", f"issuecomment-{digits}"}
    if kind == "card-anchor":
        m = re.search(r"#i=(.+)", raw_id)
        return {raw_id, f"i={m.group(1)}"} if m else {raw_id}
    return {raw_id}


def bare_digits(kind, raw_id):
    """The digit string to look up in `id_context`, or None when this kind never accepts a bare
    number (a commit-sha's "digits" would be its own hex run with no letters removed, which already
    matches far too broadly on its own; a card-anchor's token is not numeric)."""
    if kind not in ("short-comment", "issuecomment", "worded-comment"):
        return None
    m = re.search(r"\d+", raw_id)
    return m.group(0) if m else None


def _contains_bounded(haystack, needle, right_boundary=True):
    """True if needle appears in haystack with no alphanumeric character immediately before it
    (always checked), and — when right_boundary is set — none immediately after it either.

    A plain substring check lets a truncated guess match inside a longer real id — "c13801" is IN
    "c138010" — which is a false ALLOW (the safe direction for this accident gate), but it is
    exactly the shape this gate exists to catch: a guessed id that was never actually minted
    passing because a real, different id happens to start the same way. Comment ids use both
    bounds: a truncated id IS a different id, with no abbreviation convention.

    A commit SHA is the opposite case: citing a short PREFIX of a
    full SHA a tool already returned is the normal, correct form (`0bf5a697` for a SHA a forge API
    returned in full), so the right bound must NOT apply there — only the left, so the match still
    cannot start mid-word inside an unrelated longer hex run."""
    tail = r"(?![0-9A-Za-z])" if right_boundary else ""
    return re.search(r"(?<![0-9A-Za-z])" + re.escape(needle) + tail, haystack) is not None


def body_text(fields, tool_input):
    parts = []
    for f in fields:
        v = tool_input.get(f)
        if isinstance(v, str) and v:
            parts.append(v)
    return "\n".join(parts)


# The ONLY JSON keys whose number a bare "c<N>"/"issuecomment-<N>" citation may match (coa SEND-BACK
# c189239): walking every number leaf as searchable text, as a prior version of this file
# did, let a made-up comment id pass whenever its digits merely coincided with a port, a run id, a
# byte count or a token count anywhere in the transcript — none of those name a comment. "comment_id"
# is the field name a forge comment-creation tool mints this id under in its own return value. "id"
# counts only inside a dict that is ITSELF a single forge comment object — recognised by also carrying
# a "body" key (the shape a forge comment-LISTING tool returns one of per comment) — so an unrelated
# object's own "id" field (an issue, a PR, a package) never qualifies.
ID_CONTEXT_KEYS = {"comment_id"}

# The prose form of the same id-bearing context: a human or an earlier turn writing "comment 165925"
# out in words, rather than the short "c165925" convention or a JSON field. Bounded on both sides so
# it cannot start or end mid-word; "comment" itself is case-insensitive the way the rest of a reply
# would be typed.
COMMENT_PROSE_RX = re.compile(r"(?<![A-Za-z0-9_])comment\s+(\d{3,7})(?![A-Za-z0-9_])", re.IGNORECASE)


# gap 1: how close a cited comment id may sit to one a create call actually minted
# before it is treated as a guess, not a citation — two observed cases both guessed within single
# digits of the real id. Widened past that for margin: a guess landing on some OTHER already-settled
# comment's id within this window is still a guess at what the next id would be, not a citation of
# that other comment (nothing about either call names it).
NEAR_MISS_WINDOW = 50


def _near_minted_mismatch(digits, minted_ids):
    """True when `digits` sits within NEAR_MISS_WINDOW of some id a comment-CREATE call actually
    returned, but is not that id itself. In a busy repo, comment ids mint close together, and a
    session has often already read a listing that holds the neighbouring ones — so a guess off by a
    few can equal a real, DIFFERENT comment's id already in the transcript, and the plain provenance
    check (proving the digits appear somewhere, not that they're what THIS call will get) passes it.

    An EXACT match against a mint is never flagged — checked FIRST, against the whole set, before any
    distance is computed (cisa SEND-BACK c201669): when two real creates land close together (two
    comments posted minutes apart), the earlier code still walked every OTHER minted id looking for a
    near miss even once it found digits itself sitting in the set, so citing one genuine mint got
    refused merely for having a second genuine mint nearby. That's the ordinary, legitimate case this
    gate exists to allow, never the guess this check exists to catch."""
    if digits in minted_ids:
        return False
    try:
        n = int(digits)
    except ValueError:
        return False
    for minted in minted_ids:
        try:
            if abs(int(minted) - n) <= NEAR_MISS_WINDOW:
                return True
        except ValueError:
            continue
    return False


def _is_comment_object(obj):
    return isinstance(obj, dict) and "id" in obj and "body" in obj


# cisa SEND-BACK c201669 / coa SEND-BACK c201689: the hook's own refusal text ("BLOCKED: cites …")
# can itself land back in the transcript, wherever a retried call's prior failure is echoed (a tool
# result the harness marks is_error, or some other line carrying that text) — and that echo CONTAINS
# the very id it refused. Counting it would turn one refusal into a working retry: deny once, resend
# the identical citation, and the gate's own denial becomes the citation's provenance. Checked on the
# text itself, not on which wrapper carries it, because that wrapper is not something this gate can
# enumerate completely (coa's own finding 1: a denial can arrive attached to more than one shape).
# A refusal of this gate can land in the transcript wrapped by the harness ("PreToolUse:<tool> hook
# error: [command hook N]: BLOCKED: cites '<id>' ..."), written twice on one line (the is_error
# tool_result and a top-level `toolUseResult`), or bare when the hook is run by hand in a shell. In
# every case only the cited-id TOKEN is removed, wherever it appears: the rest of the leaf (a
# command's other output, a report that quotes the refusal and also reports a real SHA) is still
# provenance. An id inside the token is by definition one this gate refused. The shape comes from
# the message this file emits, `BLOCKED: cites {raw_id!r}` (or `BLOCKED: cites a placeholder id
# ({id!r})`): every id kind it knows holds no quote or backslash, so repr always single-quotes it.
# The token is the literal text, an optional placeholder lead-in, a single quote, a run of characters
# that are not a quote or whitespace, and an optional closing quote (a truncated echo lacks it).
DENIAL_TOKEN_RX = re.compile(r"BLOCKED: cites (?:a placeholder id \()?'[^'\s]*'?")


def _strip_denial_ids(text):
    """Return `text` with every refusal-cites token removed."""
    return DENIAL_TOKEN_RX.sub("BLOCKED: cites", text)


def _is_assistant_authored(obj):
    """True for a transcript LINE that is the model's own turn — never provenance. Two shapes carry
    the same content: a LIVE assistant turn (`{"type": "assistant", ...}`, the shape a hand-written
    test fixture already uses) and a REPLAYED one (coa's own measurement of a real session: the
    harness re-sends every earlier assistant turn on a later request as `{"type": "api-request-blob",
    "message": {"role": "assistant", ...}}` — 355 such lines in one 40 MB transcript). Filtering on
    the outer `type` alone misses the second shape entirely; the signal that holds across both is the
    MESSAGE's own role, so that is what this checks, with the outer `type` kept as a fallback for the
    flatter shape a stub fixture (and no real transcript) ever writes."""
    if not isinstance(obj, dict):
        return False
    if obj.get("type") == "assistant":
        return True
    message = obj.get("message")
    return isinstance(message, dict) and message.get("role") == "assistant"


def _is_compaction_summary(obj):
    """True for the harness's OWN auto-generated synopsis of earlier turns, or any OTHER line that is
    not something a tool returned or a person (or peer) actually sent — never provenance, however
    closely it may happen to quote text that WAS once provenance. Covers a dedicated `type: "summary"`
    line and a `type: "user"` line the harness marks `isCompactSummary: true` (a summary wrapped the
    same way a real user turn is).

    coa SEND-BACK c202763 (an earlier PR): a blanket `type: "attachment"` exclusion was a
    regression against main — a `queued_command` attachment is how a SUBAGENT's finished result (a
    task notification) and a PEER's own message both reach this session, and the commit that added
    this check already says "a human (or peer) actually typed" counts as provenance. That IS
    provenance, not a synopsis. A `type: "attachment"` line is excluded now ONLY when it is not that
    shape — an image paste, a file, or any other attachment with no `queued_command` marker — so the
    one real case coa measured is kept, and everything else stays excluded exactly as before."""
    if not isinstance(obj, dict):
        return False
    if obj.get("type") == "summary":
        return True
    if obj.get("type") == "attachment":
        attachment = obj.get("attachment")
        kind = attachment.get("type") if isinstance(attachment, dict) else None
        return kind != "queued_command"
    if obj.get("isCompactSummary") is True:
        return True
    message = obj.get("message")
    return isinstance(message, dict) and message.get("isCompactSummary") is True


def _walk_leaves(obj, id_context=None, minted_ids=None):
    """Yield every STRING leaf's text, depth-first — used for the textual id forms (c<N>,
    issuecomment-<N>, a commit sha, a card anchor) and for the prose "comment NNN" context below.
    Number leaves are never yielded as general searchable text (that was the bug: see ID_CONTEXT_KEYS
    above) — instead, when `id_context` (a set) is given, a number found as the value of an id-bearing
    KEY is added to it directly, in its decimal text form. `bool` is checked before `(int, float)`
    because `bool` is a subclass of `int` in Python and `True`/`False` are never an id.

    A STRING leaf that is ITSELF valid JSON is also parsed and walked recursively (coa SEND-BACK
    c201689, finding 3): the real harness wraps a tool's JSON payload as a STRING inside a nested
    `{"type": "text", "text": "…"}` block, not as a parsed object — so an id-bearing key living inside
    that payload (a `comment_id`, an `id` beside a `body`) was never reached at all, leaving
    `id_context`/`minted_ids` empty in production even though every KAT built on a hand-written,
    already-parsed stub passed. In a leaf that starts with this gate's OWN
    denial text (`BLOCKED: …`), or holds `hook error:` followed later by it, only the cited-id token
    is removed (text and any JSON it parses as alike) and the rest of the leaf is kept — a retried
    call's prior refusal, if echoed back anywhere in the transcript, must never become its own
    provenance, but output that merely quotes a refusal still carries its other ids.

    A dict marked `is_error` (the real shape a FAILED tool call's result carries) is skipped whole:
    its own content may just echo back whatever the agent's call supplied, which proves nothing was
    actually seen or minted by anything other than the agent itself."""
    if isinstance(obj, str):
        obj = _strip_denial_ids(obj)
        yield obj
        try:
            parsed = json.loads(obj)
        except ValueError:
            parsed = None
        if isinstance(parsed, (dict, list)):
            yield from _walk_leaves(parsed, id_context, minted_ids)
    elif isinstance(obj, bool):
        return
    elif isinstance(obj, (int, float)):
        return
    elif isinstance(obj, dict):
        if obj.get("is_error") is True:
            return
        is_comment = _is_comment_object(obj)
        for k, v in obj.items():
            if id_context is not None and isinstance(k, str):
                key_l = k.lower()
                is_mint_key = key_l in ID_CONTEXT_KEYS
                if is_mint_key or (key_l == "id" and is_comment):
                    val = None
                    if isinstance(v, bool):
                        pass
                    elif isinstance(v, (int, float)):
                        val = str(v)
                    elif isinstance(v, str) and v.strip().isdigit():
                        val = v.strip()
                    if val is not None:
                        id_context.add(val)
                        if is_mint_key and minted_ids is not None:
                            minted_ids.add(val)
            yield from _walk_leaves(v, id_context, minted_ids)
    elif isinstance(obj, list):
        for v in obj:
            yield from _walk_leaves(v, id_context, minted_ids)


def read_transcript(path, bounded=True):
    """-> (text, id_context, minted_ids) — text is every STRING leaf from every JSON line in the
    transcript, each leaf and each line joined by a REAL newline; id_context is the set of digit
    strings found either as the value of an id-bearing JSON key (see ID_CONTEXT_KEYS / _walk_leaves)
    or in a "comment NNN" prose mention within that same text; minted_ids is the narrower subset
    that came specifically from a comment-CREATE call's own return (the near-miss guard below). Returns
    (None, None, None) on an unreadable file. Best-effort: a line that doesn't parse is skipped,
    never fatal — the transcript is a log, not a contract.

    Walking the parsed structure, rather than re-serializing the whole object with `json.dumps`,
    matters for one reason: a tool's own multi-line output (`git ls-remote`, one ref per line) holds
    a REAL newline before an id that starts a line. `json.dumps` re-encodes
    that real newline as the two PRINTABLE characters `\\` and `n` — so the character immediately
    before the id, in the text actually searched, is the letter "n", which IS alphanumeric, and the
    left-boundary check in `_contains_bounded` silently refuses an id that plainly was present. Each
    leaf's own text already has its real newlines restored by `json.loads` before this function ever
    sees it; joining leaves (and lines) with an actual "\\n" character — never the two-character
    escape — keeps that boundary genuine everywhere a tool's own output used one.

    Bounded to the last MAX_TRANSCRIPT_READ_BYTES of the file by default (a tail read, binary-seek so
    the byte offset is unambiguous): the first line after the seek is dropped unconditionally, since
    the seek almost certainly landed inside it, not at its start. `bounded=False` reads the WHOLE file
    instead — an id minted earlier than this window in a session whose transcript is far larger than
    it (one observed case: ~89 MB) would otherwise be refused as if
    never minted at all. Callers use this only as a FALLBACK, after the cheap bounded read has
    already failed to find the id: the common case (an id within the window, which is most of them)
    never pays for a second, full parse of the file."""
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as fh:
            if bounded and size > MAX_TRANSCRIPT_READ_BYTES:
                fh.seek(size - MAX_TRANSCRIPT_READ_BYTES)
                fh.readline()
            raw = fh.read()
    except OSError:
        return None, None, None
    chunks = []
    id_context = set()
    minted_ids = set()
    for line in raw.decode("utf-8", errors="replace").splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except ValueError:
            continue
        # The model's own turn (prose or its own pending tool_use.input, live or replayed) and the
        # harness's own compaction summary are never provenance — see _is_assistant_authored and
        # _is_compaction_summary above for the shapes each one covers. A real tool_result and a real
        # human prompt both arrive as a "user"-role entry (the Anthropic API sends a tool_result back
        # that way), so excluding only these two keeps both of those, and excludes nothing else.
        if _is_assistant_authored(obj) or _is_compaction_summary(obj):
            continue
        chunks.append("\n".join(_walk_leaves(obj, id_context, minted_ids)))
    text = "\n".join(chunks)
    id_context.update(m.group(1) for m in COMMENT_PROSE_RX.finditer(text))
    return text, id_context, minted_ids


def main():
    raw = sys.stdin.read()
    try:
        hook_input = json.loads(raw) if raw.strip() else {}
    except ValueError:
        print("id-provenance-gate: not checking — unparseable hook payload", file=sys.stderr)
        return 0  # fails open: an unparseable hook payload is this gate's bug, not a refusal

    gated_path = os.environ.get(GATED_TOOLS_ENV) or DEFAULT_GATED_TOOLS
    gated, note = load_gated_tools(gated_path)
    if gated is None:
        print(f"id-provenance-gate: not checking — {note}", file=sys.stderr)
        return 0

    tool_name = hook_input.get("tool_name", "")
    fields = gated_fields(tool_name, gated)
    if fields is None:
        return 0

    tool_input = hook_input.get("tool_input") or {}
    text = body_text(fields, tool_input)
    if not text:
        return 0

    scan_text = strip_fences(text)

    placeholders = extract_placeholders(scan_text)
    if placeholders:
        print(
            f"BLOCKED: cites a placeholder id ({placeholders[0]!r}) — "
            "resolve the real id after the call that mints it has answered, never a stand-in.",
            file=sys.stderr,
        )
        return 2

    ids = extract_ids(scan_text)
    if not ids:
        return 0

    transcript_path = hook_input.get("transcript_path", "")
    if not transcript_path:
        print("id-provenance-gate: not checking — no transcript_path in the hook payload", file=sys.stderr)
        return 0
    transcript, id_context, minted_ids = read_transcript(transcript_path)
    if transcript is None:
        print(f"id-provenance-gate: not checking — transcript unreadable at {transcript_path!r}", file=sys.stderr)
        return 0  # fails open: no transcript to check against is this gate's limitation, not a finding

    user_prompt = hook_input.get("prompt", "")  # the current turn's own user message, if the harness provides it
    if user_prompt:
        id_context.update(m.group(1) for m in COMMENT_PROSE_RX.finditer(user_prompt))

    # gap 2: the bounded tail read can push an id minted far earlier in a long session
    # outside the window it searches — refusing it as if never minted at all. Paid only as a FALLBACK,
    # the first time the bounded read fails to find an id: a full, unbounded re-parse of the whole
    # file, memoized so a second refusal-bound id in the same call does not pay for it twice.
    full_scan_done = False
    full_transcript = full_id_context = full_minted_ids = None

    def full_scan():
        nonlocal full_scan_done, full_transcript, full_id_context, full_minted_ids
        if not full_scan_done:
            full_scan_done = True
            full_transcript, full_id_context, full_minted_ids = read_transcript(transcript_path, bounded=False)
        return full_transcript, full_id_context, full_minted_ids

    for kind, raw_id in ids:
        variants = id_variants(kind, raw_id)
        right_boundary = kind != "commit-sha"  # a short SHA is a left-aligned PREFIX of a full one
        digits = bare_digits(kind, raw_id)

        found = any(_contains_bounded(transcript, v, right_boundary) for v in variants) or (
            user_prompt and any(_contains_bounded(user_prompt, v, right_boundary) for v in variants)
        )
        if not found and digits is not None and digits in id_context:
            found = True
        all_minted = set(minted_ids)
        if not found:
            ft, fic, fmi = full_scan()
            if ft is not None:
                if any(_contains_bounded(ft, v, right_boundary) for v in variants) or (
                    digits is not None and fic is not None and digits in fic
                ):
                    found = True
                if fmi:
                    all_minted |= fmi

        if found and digits is not None and kind == "short-comment" \
                and _near_minted_mismatch(digits, all_minted):
            # A match elsewhere is not enough when the cited digits sit suspiciously close to an id a
            # comment-create call actually minted, and aren't that id itself — a guess at the next id
            # can coincidentally equal a different, already-settled comment's id and pass on that
            # coincidence alone. Scoped to the bare "cN" form only (cisa SEND-BACK c201669): it is
            # ONLY digits, with no further text to go on, so a near miss there really is ambiguous.
            # The forge's own full anchor ("#issuecomment-N") is not — if that exact, non-numeric
            # text appears, it is because the anchor really was seen, not a coincidental digit match,
            # so a genuine "#issuecomment-N" citation of a comment a listing actually returned must
            # never be vetoed merely for sitting near an unrelated mint.
            found = False

        if found:
            continue
        print(
            f"BLOCKED: cites {raw_id!r} ({kind}), which no earlier tool result or user message in "
            "this transcript contains — cite it after the call that mints it has answered.",
            file=sys.stderr,
        )
        return 2

    return 0


if __name__ == "__main__":
    sys.exit(main())
