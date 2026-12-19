# Financial

How billable work is invoiced and how a retainer's invoices are audited.

On client work, the client's billing format and cadence win on *their* invoice; your record-keeping
discipline always applies (`core/AGENTS.md` → *Precedence of guidance*).

## Invoicing

- **One append-only invoice doc per engagement** (the narrative; the record is the ledger, see
  *An invoice is born in the ledger*), newest period at top — never a folder of per-week
  files, never split across files.
- Each period: a **paste-ready ≤500-char summary** (the verbatim line item) + a Work-Performed
  breakdown by category with hour estimates + decisions captured + key deliverables + closing total.
- Lead the summary with **business-owner-visible impact** (go-lives, sales-ready milestones, cost
  savings), not infra minutiae.
- **Rate & cadence are per engagement**, declared in that engagement's own config — never in shared
  governance. Rates, caps, billing days, payment rails and contractor terms are ENGAGEMENT facts and
  PERSONAL data: they live in a private layer (contractor terms with that contractor's invoice record;
  client terms in that engagement's overlay), and shared governance carries only the rule that they
  are declared per engagement.

## An invoice is born in the ledger, and the ledger numbers it

**Scope:** you keep books in an accounting system (a ledger) and you issue the invoice. Where the
*payer's* system issues the number (a customer portal, self-billing, a purchase-order-bound
remittance), their number wins on their deliverable (*Precedence of guidance*). Record theirs as the
reference and still post the invoice in your ledger.

- **The invoice exists once it is posted in the ledger.** A document drafted outside it (Markdown, a
  word processor) is the work narrative and quotes the ledger's number. It is never the record of the
  amount owed. Unpaid invoices are read from the ledger's receivables aging, never from a hand-kept
  list, mail folders or bank exports.
- **The ledger assigns every number, from as few series as the law allows: one per issuing entity
  unless a tax rule requires more** (credit notes, establishments, a yearly restart). Each series is
  gapless and ledger-assigned. The number never encodes the customer, project or job: those are fields. Per-customer prefixes drift in shape, collide, and hide
  gaps. A number is never typed by hand, never reused, and never renumbered once a customer has seen
  it. A cancelled invoice keeps its number and is marked cancelled.
- **Mirror case: history that predates the rule.** Already-issued invoices keep the number the
  customer saw. Import them with that number as a reference field, never re-issued under a new one.
  Import unpaid ones as opening balances, so receivables are complete on day one. Import paid ones
  only where the ledger has not already booked that income another way (a bank feed): the same
  money imported twice is income counted twice.
- **Before sending anything, check the ledger for the same invoice already sent.** The cheapest
  duplicate to stop is the one still in the outbox.

## ⚠️ Auditing a retainer: count ELAPSED weeks, and name the dollars

A **flat weekly retainer invoiced on sub-week windows compresses cadence** — several short periods
bill as several weeks, and the compression is invisible in a list of invoices because every line
looks correct on its own. Audit it against the calendar, not the invoice count: **invoices per
ELAPSED week**, plus the **holes** between periods (a gap is as much a finding as an overlap, and
points the other way).

**State the dollar delta, never the drift.** *"Cadence drifted"* is unactionable and sounds like a
process quibble; *"N invoices across M elapsed weeks = $X"* is a number the payer and the payee can
both check, and it is the only form that can be settled.

⚠️ **Work billed twice under two names is REWORK, not a deduction.** When the same deliverable
appears under two branch or task names, the finding is a **delivery** one with a **process** fix
(naming, ticket hygiene, one work item per deliverable) — it is not evidence of overbilling and must
not be written up as a clawback. Getting this wrong converts a fixable process gap into an
accusation, which is expensive in a way the amount never justifies. Where genuine double-billing is
suspected, that is a separate finding requiring its own evidence.
