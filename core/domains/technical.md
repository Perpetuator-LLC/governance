# Technical

How things are built: toolchain, infrastructure as code, deploys, testing, and the checks that prove work done.

A repo's own instruction file wins on repo-local specifics; on client work the client's technical
conventions win on *their deliverable's shape* (`core/AGENTS.md` → *Precedence of guidance*).

## Toolchain — use what exists, never reinvent

Every repo pins its language/dependency tooling; **always use what's there**. Never global-install,
never bare `pip`, never ad-hoc venvs outside the established toolchain.

| Language | Version manager | Dependency manager | Pin file |
|---|---|---|---|
| Python | pyenv (`.python-version`) | **poetry** (`pyproject.toml`) | `poetry.lock` |
| Node | volta / nvm (`package.json`.volta / `.nvmrc`) | **npm** (`package.json`) | `package-lock.json` |

`cd` into a service → the pin auto-activates. Use `poetry install`/`poetry run`, `npm install`/
`npm run`. In monorepos, copy a sibling service's structure. **Prefer building minimal in-house over
adding a dependency**: stdlib-first, reuse already-trusted deps, pin versions.

## Simplest thing that works — last responsible moment

**The rule.** If a thing doesn't add value, and we aren't sure it will, **delay or avoid it until the
last responsible moment** — the point at which deferring the decision costs more than making it now.
This is not procrastination and not "never build it": it is deciding when you have the *most*
information, which is always later than when the idea first appears. The applied test is a single
question — ***what breaks if we add this later?*** If the honest answer is "nothing", defer; if it is
"a rewrite / a migration / a lost customer", that IS the last responsible moment, so build it now.

**Why, mechanically:** every line of code is a **liability, not an asset**. It has to be written once
and then tested, reviewed, kept green through every dependency and framework upgrade, read and
correctly understood by whoever touches it next, and supported in production for as long as it
lives. Speculative code pays that tax forever in exchange for a maybe. A new-code coverage gate
(e.g. 98% of new lines) makes the tax *immediate and visible* rather than deferred — that is a
feature, not friction: it prices speculation at the moment of writing.

**The cycle, applied per change: test fails → code passes → refactor to LESS code that still
passes.** The first two steps are ordinary TDD; the third is the one that gets skipped, and it is
where the liability above actually gets paid down. "Liability" tells you not to write speculative
code; it says nothing about the code that already exists. Making reduction the closing step of every
change turns cleanup from a periodic campaign — which never gets scheduled — into a habit with a
natural trigger.

**Target net-negative PRODUCTION code as features land, and report the split.** Tests growing while
production shrinks is the shape you want, and a single net figure hides exactly that:

```
production code   +33 / -67   = net -34      # the feature, smaller than before
specs             +59 /  -8   = net +51      # what made that reduction safe
```

A new-code coverage gate is what makes this safe rather than reckless: it is the **licence to
delete**, not a tax on writing. A team without one cannot refactor confidently, so its code only
ever grows.

**Order is not ceremony.** Writing the failing test first makes it reproduce the defect *before* a
fix exists, which is the only moment you can prove the test would have caught it. It also pays a
second dividend: *tightening* a passing assertion often exposes a further defect the loose one
passed over — so when a test goes green easily, sharpen it once before believing it.

**A shared component's SHOWCASE must carry every STATE, not just every component.** A variant's
state that exists in code and on no page is one nobody inspects until a customer does — the
absence-as-health class (a missing signal read as a healthy one) pointed at a design vocabulary. When
you add a variant, add its states to the page that exists to be looked at.

**Direction of travel — reduction is a deliverable.** Deleting code, dead branches, unused config,
stale tickets, and options nobody chose is real progress and gets reported as such. Between two
working designs, the smaller diff wins. A change that *removes* more than it adds is usually the
better change. Before adding an abstraction, ask whether deleting the thing that seemed to need it
is cheaper.

**When genuinely unsure, the answer is `don't` — and say why.** "Add it cheaply now and see" is how
untested, unowned surface area accumulates; the cheap add is never the expensive part, the decade of
support is. Surface the deferral explicitly (ticket it as a decision, not as work) so the option
stays visible without the code existing.

**Canon this rests on** (read these, don't re-derive them): **YAGNI** — implement when you actually
need it, never when you merely foresee needing it (Beck/XP). **KISS.** **Beck's four rules of simple
design**, in priority order: passes its tests → reveals intent → no duplication → fewest elements.
**Lean's last responsible moment** (Poppendieck) — keep options open while the cost of keeping them
open is lower than the cost of choosing wrong. **Gall's law** — a working complex system is always
found to have evolved from a working simple one.

**Exhibit:** a 124-commit shared-component migration merged with 29 untested new lines; the new-code
gate caught it at consolidation time and the cleanup cost a full session of spec-writing — the tax
landed on the consolidator, not the author. Same session: three feature branches carrying
492-commits-stale duplicates of already-merged work were deleted outright, which was the
highest-value change of the day and produced zero new code.

## Three roles per change: build, test, refactor

**Every unit of work passes through three roles each session: BUILD writes the code; TEST writes
tests independently of BUILD, ideally a different agent and a different model, so the tests are not
the author grading their own work; REFACTOR improves the code while every test stays green.** This is
the role-separation half of the cycle above (*Simplest thing that works*'s test-fails → code-passes →
refactor); that rule is about the SEQUENCE of steps, this one is about who performs each step and why
it must not be the same mind throughout.

**With two or more agents, split the roles across them. With one agent, it performs all three in
order and labels which role made each commit** — the sequence still holds even when the headcount
does not, and the label is what lets a later reader tell "the author re-reading their own work" from
"an independent check" apart, after the fact.

**Why independence matters more than headcount:** a test written by the same mind that wrote the code
inherits that mind's blind spots. It proves the code does what its author believes it does, not what
the requirement actually demands — the two differ exactly where the author was wrong, which is the
one place a self-written test cannot catch it. A different agent, and ideally a different model,
approaches the same requirement without the author's assumptions already built in; that is what makes
"the tests pass" mean more than "the author still agrees with themselves."

**Prefer fixed roles with checks and balances over many agents with overlapping authority.** Adding
agents without separating what each one is accountable for multiplies coordination cost without
multiplying any actual check: two agents both free to touch build, test and refactor at will is not
more independent than one agent doing all three badly — it is the same absence of a check, with more
actors to coordinate around it.

**Name the four ROCK properties alongside SOLID, carried by every change this cycle produces:**
- **Reversible.** Every change is undoable, with its rollback path named when it ships, not
  reconstructed under pressure afterward.
- **Observable.** Behaviour that matters emits a metric, an alert or a receipt; silence is not
  success — the same absence-as-health trap a checker falls into when firing is mistaken for being
  right (technical.md → *A checker that FIRES is not a checker that is RIGHT*), pointed at the system
  under change rather than at the thing that checks it.
- **Choke-pointed.** Each invariant is enforced at one place, by scope, never by a soft rule a
  reviewer has to remember to apply (technical.md → *An invariant with more than one SOURCE is
  answered by ONE choke-point function*).
- **Known-answer tested.** Tests are scenarios with a hand-derived expected answer, each shown to
  fail on the bug it guards before it is trusted to catch one — the same two-demonstration proof a
  new gate owes before anyone acts on its output (technical.md → *A checker that FIRES is not a
  checker that is RIGHT*), applied to a test as much as to a checker.

**Scope:** a unit of work substantial enough to carry its own risk — a feature, a bug fix, a refactor
someone could get meaningfully wrong. **Where it is wrong:** a one-line config change or an emergency
revert does not need three roles and a rollback plan written in advance; the fix IS the rollback, and
routing it through a build/test/refactor cycle delays the response the emergency exists to need. The
discriminator is whether getting it wrong costs more than the ceremony: when it does, the roles pay
for themselves before the session ends; when it does not, skip them and say why.

## AVAILABILITY is a selection column, not a footnote

**"Can we actually get this hardware on the day we need it?" ranks beside price and specs — a
citable price is not an offer.** A published SKU with committable pricing can be *region-dry*: the
name resolves, the calculator works, the quota looks fine, and there is still no capacity to hand
you. Measured: a GPU instance family was **dry across two regions (placement score 1/10)** while its
Savings-Plan pricing looked perfectly committable.

- **Know which instrument reserves CAPACITY and which only buys a DISCOUNT.** A **Savings Plan
  reserves nothing** — it is a spend commitment in exchange for a rate. The capacity-reserving
  instruments are a **Zonal Reserved Instance** or an **On-Demand Capacity Reservation**, and the
  standard shape is **Capacity Reservation + Savings Plan paired**: the reservation holds the
  hardware, the plan discounts it. Committing to a Savings Plan for capacity you cannot get is the
  worst of both — locked spend, no machine.
- **Check the availability signal BEFORE the price signal drives a decision**: placement scores /
  `describe-instance-type-offerings` per AZ / quota, in the exact regions and AZs you intend to use.
  Record what you measured and when; capacity is a moving target, so an availability check has a
  short shelf life and belongs beside the decision it justified.
- **Per-provider numbers age fast and belong beside the workload; the selection rule does not.** Keep
  the measured figures with the placement decision they justified, and the rule here.
- **Sibling of the catalog-identifier check** (search for a second, competing definition of a name
  before relying on it): that one says the NAME may be retired; this one says the name may be
  perfectly VALID and the hardware still unobtainable. Both fail the same way — a plan that looks
  committed on paper meets reality at apply time — so both want a **plan-time assertion against the
  live API**, not a value copied from a doc.

## IaC-first — production & infra changes

**Production state is only touched through committed, testable, environment-loaded surfaces — never
ad-hoc SQL/shell typed on a box or handed over.** Every read or write against a prod/infra system
goes through, in order: (1) the app's own **committed command surface** (management command, CLI
subcommand, rake task) run under the standard runtime env-injection (the secret store's
exec-injector) so secrets load normally; (2) a **committed script/playbook** (ansible/tofu/repo
`scripts/`), reviewed, versioned, re-runnable; (3) only for genuine one-time break-glass, a hand-over
block — and then the SECOND occurrence gets scripted and the first gets an issue to backfill the
command surface. Schema/data changes belong in migrations. Handing the human an ad-hoc mutation of a
live host (inline `python`/`sed` heredocs against live files, `docker` CLI state changes, console
clicks, hand-edited on-box configs) is a VIOLATION even when it "works" and even for a one-off — it
creates drift the IaC can't see and a step no audit can replay. If the IaC doesn't exist yet, WRITING
it (playbook/role/script, committed and merged) IS the task; then hand over its one-line invocation.
**Establish the absence before you author** — list the committed surface (the playbooks, scripts or
command directory) and search it for the VERB, not for your phrasing of it. "I have not seen one" is
not evidence that none exists, and a mature repo often already has the thing under a name you did not
guess. Writing a second one costs twice: the duplicate itself, and the review that now has to decide
which is canonical. **A safety gate's refusal of your hand-authored version is evidence you should
re-run this search, not evidence of a capability boundary.** Inline credential handling is exactly
what such gates match on, and it is exactly what the existing surface already abstracts behind a
reviewed include — so the refusal usually means *you wrote the wrong thing*, not *you may not do
this*. Read the refusal as a routing signal before you report it upward as a blocker.
**Litmus:** if the recipe contains inline SQL or a `python -c` against a prod service, stop and write
the command/script instead. Verification counts as interaction — "check how many rows are expired" is
a management command, not a paste-block of SQL. Ad-hoc commands are for read-only diagnosis only.
**A shared, long-lived environment is applied from a merged commit (the default branch, or the release
commit that was tested), not from the branch under review:** the next apply from another branch would undo
the unmerged change. This does not bind a plan, an environment made to be thrown away, or an urgent fix
cut from the deployed revision, which is merged right after.

## An upgrade is a redeploy that runs without your change

**When you change how a vendor component behaves — a config it regenerates at start, a file inside
its image, an option its own installer rewrites — the change has two homes: the deploy code that
applies it, and a PROBE that asserts the behaviour and runs after every upgrade or redeploy.** Without
the probe, an upgrade that resets the file shows up as nothing at all: the component still works, only
differently, so nothing alerts. IaC-first, followed correctly, does not close this gap by itself — a
one-shot apply and an image upgrade that silently resets a file both evade IaC written exactly as the
rule above asks, because IaC with no drift probe cannot tell "still configured" from "quietly
reverted."

**Scope:** a behaviour layered on top of a vendor default, where the vendor does not itself promise to
preserve it across versions. **Where it is wrong:** a setting the vendor exposes as supported
configuration, and itself preserves across upgrades, needs only the deploy code — there is nothing
drifting to probe for. And where the change can be dropped in favour of a mechanism the vendor
supports natively, prefer that over adding a probe: a probe is the ongoing cost of keeping a patch,
and the cheapest one to run is the one the removed patch no longer needs.

## A done-when names the COMMITTED SURFACE that takes its receipt

**IaC-first's constructive half.** IaC-first says *don't verify by hand-poking prod*. Stated alone,
that closes the only escape hatch a team had and leaves it with **no legal way to take its own
receipt** — so this says: when you plan the work, make sure something committed can do the verifying.

**The rule.** When you write a ticket's done-when, **name the command, endpoint, or artifact an agent
will run to prove it** — and if none exists, **building it is part of the ticket, not a follow-up.**

**The measured instance** (one release's receipt battery):

| Ticket | Receipt surface | Agent could take it? |
|---|---|---|
| 1 | a migrations-listing management command | ✅ |
| 2 | an analysis management command with `--json` output | ✅ |
| 3 | anonymous HTTP walk | ✅ |
| 4 | a schedule-firing management command | ✅ |
| **5** | **none** | ❌ |

Four of five were verifiable because a committed surface *happened* to exist. The fifth behaviour was
reachable only through the GraphQL schema, so taking its receipt needed either an authenticated
mutation against a live environment — barred by IaC-first *and* by handling a real user's token — or
a management command nobody had written.

The rule in one line:

> **A feature verifiable only by a logged-in human is a feature that will keep being verified by a
> logged-in human.**

> **And its operational twin: a surface reachable only by ssh is a surface that will keep being
> reached by ssh.**

⚠️ **THIS IS A SECOND-RUNG FAILURE, which is why it survives review.** Moving operational work into a
**committed, reviewed command** buys testability, review and auditability — and it buys **no
reachability at all**. A command that can only be invoked from a shell on the box has **MOVED** the
shell requirement, not removed it. Nothing looks wrong, because the first rule was followed correctly;
the gap only appears when someone forbidden to ssh discovers the surface is unreachable. A shop still
writing ad-hoc scripts never gets far enough to find it.

**So when writing or reviewing an operator command, ask: *who can invoke this, and from where?*** If
the answer is *"anyone with a shell on the host"*, the command is **half-built** — and note that the
remote path, being allowlisted and audited, is precisely the property plain shell access never gave
you. Measured cost: a diagnosis that took ~15 queries across logs, analytics, traces and git, when
one existing command would have answered it directly — its exact argument was known within two
minutes and could not be invoked.

Two corollaries from the same session, both about a reading taken from the wrong source:
- **A `/health` version is authoritative ONLY for the service that serves it.** A web host's health
  endpoint returned the FRONTEND's commit; reading backend code at that SHA would have produced a
  confident wrong answer. Get the deployed SHA from the service you are actually asking about.
- **Operational attribution must not route through the analytics pipeline.** If *"which user did this
  failure belong to"* is answerable only from an analytics event, it is unanswerable **exactly when
  analytics is down** — which is when you are debugging.

**The cost is not the one missed receipt.** It is that the fifth ticket shipped **complete-as-built
and unverified**, and every future change to that path inherits the gap — permanently, and invisibly,
because **four of five green receipts read as a verified battery**. That is the *success-shaped
failure* family: a done-when that cannot be executed is not a weaker check, it is an **absent** one,
and a ticket closed without it looks identical to one closed with it.

**Not framework-specific.** The same shape produces an FE feature reachable only through a logged-in
browser session, an infra change verifiable only by SSH-ing in and looking, a gateway capability
exercisable only with a human's token. Each ends the same way: **a human round-trip per verification,
forever.**

**The cheap fix is a dry-run-by-default smoke command committed alongside the feature.** The
expensive one is discovering the gap at release time, when the tool cannot be added without growing a
release-gating PR — which is precisely when it was discovered.

**For a user-facing outcome, the surface to name is the user's own**: what renders where the person
looks, and what will be observed there. A receipt that the code landed is not that observation
(`operations.md` → *"Verified" for a user-visible outcome means OBSERVED on the user's surface*).

### Every shell session is a tool request

The rule above catches the gap when the work is *planned*. Most shell use is not planned: an operator
or an agent opens a session because it is the fastest way to read one value or do one thing. That is
legitimate. Shell access is the floor that still works when every higher surface is down, and
banning it only moves the work somewhere less visible. **So shell access stays allowed, and each use
is treated as a measurement of a missing tool.**

**The practice.** Whenever anyone runs a command on a host over a remote shell, or asks a human to:

1. **Name the action, not the command**: *"read the container runtime's version on host X"*, not the
   pipeline that happened to do it.
2. **Name the surface that would have done it without a shell**, smallest first:
   - **publish the fact through a read path that already exists**: a metric, an inventory endpoint,
     a status page. This is often the whole fix, and it grants nothing new;
   - **a typed, allowlisted tool** for the action, under the same permission model and audit trail as
     every other tool, and read-only if the session was a read;
   - **a committed, reviewed command** if the action must stay on the host, reachable through the
     remote path rather than a login.
3. **File it** where the work is tracked, deduplicated by action. **Build it now when the session was
   a hand-off**: a human ran it because an agent could not, which costs a round trip on every future
   use. Otherwise build it on the second occurrence.

**Scope, stated so it is not over-read:**
- **The replacement is never a general remote shell.** A tool that runs arbitrary commands is a shell
  with a weaker audit trail and a larger blast radius, reachable by anything that can call tools,
  including a prompt-injected agent. Replace the *action*, at its narrowest.
- **Some actions stay behind a login on purpose**: break-glass recovery when the tool plane itself is
  down, and capabilities whose misuse is unbounded, such as network control or irreversible
  destruction. For those the record says *kept on the shell deliberately, and why*. That is the
  finding, not a missing tool. A tool that depends on the system it exists to repair is not a
  replacement for the shell that repairs it.
- **A read is both the easy case and the common one.** Most sessions are reads, and a metric or an
  inventory field retires them without granting anything.

## A limit on something that grows by accretion is checked by the change that could breach it

**A ceiling enforced only by a test someone runs by hand is not a ceiling.** Things that grow one
reasonable addition at a time (a context budget, a file size, a dependency count) cross their limit
with no single change to blame: every addition is defensible, nothing weighs the total, and the breach
is found later by whoever happens to run the check. Measured: a resident instruction file stayed over
its budget across several trims, each overage traceable to a separate reasonable addition by a
different writer, and the recorded cause was that the size test ran only when someone ran the suite.

- **Check at the moment of change:** at render, install or commit. Refuse an over-limit result unless
  the same change also moves the ceiling, so every addition carries either its own trim or an explicit
  ceiling decision.
- **Scope:** limits with many independent writers. A limit with one writer, or one already checked by
  a gate that runs on every change, needs nothing added.

## Tofu/Terraform state is remote-or-nothing

**Never run a first `tofu apply` against a local state file in an ephemeral checkout.** Agent
worktrees, scratch dirs, and un-pushed clones get reaped; a `terraform.tfstate` that lived only
there is gone with them, and the real cloud resources it tracked become unmanaged orphans that can
then only be retired by hand (measured: a root's state was lost to worktree reaping, and its teardown
had to be done via console clicks + raw cloud CLI calls, exactly the ad-hoc surgery IaC-first bans).

- **Backend before first apply.** Declaring a remote backend (S3 + lockfile, or the org's standard)
  is part of scaffolding a new tofu root — the same commit that adds the first resource adds the
  `backend` block. `tofu init` against local state is acceptable ONLY for a plan-never-apply dry run.
- **State never lives in git either** — it carries secrets/IDs; the backend, not the repo, is its home.
- **The litmus at hand-over:** before handing the human any `tofu apply`, run `tofu init
  -backend=false -input=false` mentally against the config — if there is no `backend` block, adding
  one IS the task.
- **Recovery when state is already lost:** don't recreate — `tofu import` each live resource under a
  fresh backend-backed root, verified by a no-op plan; until imported, mutations to those resources
  are break-glass and must be logged in the owning plan doc.

## Tofu plan/apply split — agent plans, human applies the planfile

**The agent runs `tofu plan -out=<planfile>` itself — iterating until the plan is exactly right —
and the human's entire job is one command: `tofu apply <planfile>`.** Never hand over a block where
the human runs a bare `apply` (or worse, `plan && apply`) and is expected to eyeball the diff at the
prompt: the human is the *authorizer*, not the *reviewer of last resort*.

- **Why the planfile matters:** `apply <planfile>` executes the byte-exact change set the agent
  reviewed — tofu refuses the planfile if the state moved underneath it. This structurally prevents
  the stale-context apply (measured: an apply run from a checkout on an old branch destroyed a live
  IAM user and 409'd on two others; a planfile reviewed by the agent, with the human running only
  `apply`, makes that class impossible).
- **Plan is agent-runnable.** `tofu plan` is read-only against the cloud; ambient credentials
  (AWS_PROFILE, rendered credential files) get *used* by the provider, never read into context —
  a ban on secrets in agent context does not apply. Enabling a normally-disabled key (e.g. a
  bootstrap key) is the human's authorization step and comes first; from then on the agent plans,
  reviews, re-plans.
- **The agent REVIEWS the plan, not just runs it:** assert the expected counts and name them in the
  hand-over ("10 add / 0 change / 0 destroy — the 2 destroys you'd see are X, there are none").
  Any unexpected `destroy` stops the line, never ships in a planfile.
- **A plan with MORE changes than you authored is a FINDING — diagnose which side drifted before
  shipping.** Not just destroys: an unexpected **update that WIDENS access** is the dangerous shape,
  because it reads as routine. Mechanism: a decision supersedes an IaC statement, the code is never
  updated, and the next unrelated apply **silently re-applies the superseded grant**. Real case: a
  one-line change to an auditor role planned 3 updates; the third would have re-granted a prod-capable
  restore role read access to a personal write-once bucket — re-crossing a separation boundary the
  human had built 5 days earlier — because a prior agent had codified that statement while it still
  matched live. **Procedure:** (1) enumerate every non-`no-op` change and diff the before/after policy
  actions + Sids, not just the counts; (2) establish **which side is stale** — config-ahead-of-live
  and live-ahead-of-config need opposite fixes, and the tell is that correcting the stale side makes
  the change *vanish* from the plan; (3) when removing a superseded grant, leave a **do-NOT-re-add
  comment naming the supersession**, or the next agent re-codifies it from live drift; (4) any second
  effect that survives review gets **NAMED in the hand-over** so the human approves it knowingly
  rather than having it smuggled in under an unrelated headline.
- **Hand-over shape:** agent output = a committed/scripted plan step + the planfile path + the
  reviewed summary; human input = enable-key (if gated) → `tofu apply <planfile>` → disable-key.
  Wrap both sides in the repo's script (`plan.sh` / `deploy.sh`) when the root is used more than once.
- **A planfile is a plaintext secret with a lifetime: write it OUTSIDE the checkout, and delete it
  when the step that consumes it ends.** A saved plan carries the resolved input variables, including
  any credential passed as a variable, plus a copy of prior state. Written into the repo tree, it
  outlives the task and is read by every backup and indexer that sweeps the tree. The delete depends
  on the flow, and the rule for one flow is wrong for the other:
  - *One process plans and applies* (a wrapper script): plan into `mktemp -d` (0700) and remove that
    directory in an `EXIT` trap. **The trap alone is not enough.** It runs on INT, TERM and HUP. A
    SIGKILL skips it (a harness timeout, `kill -9`, a crash). The out-of-tree directory is what keeps
    that leftover out of the repo.
  - *Split flow* (the agent plans, the human applies later): an `EXIT` trap on the plan step would
    delete the reviewed plan before the human applies it. Plan into a durable private directory, not a
    temp directory the OS may reap first. The **apply** wrapper deletes the planfile afterwards,
    **whether apply succeeded or failed**.
  - **Detect what both miss.** Sweep for planfiles by NAME, flagging any older than a day. Match every
    name shape in use: `*.tfplan`, bare `tfplan`, and `*.plan` beside `*.tf`. Measured: a sweep for one
    extension missed 7 of 15. Never open a found planfile to triage it. Name, path and age are enough
    to ask its owner whether it is still to be applied.
- **The agent-run plan IS the ceremony pre-flight — it exercises the ENTIRE auth path, backend
  included.** `tofu init`+`plan` touch the state bucket AND the lock table before any provider call;
  a hand-over composed without the agent running them first ships untested auth. Measured: a
  bare-`apply` ceremony was handed to the human and died in their hands on an `AccessDenied` writing
  the state-lock table — an agent-run plan would have caught it privately. Compounding it, the
  backend config example named a profile whose backend permissions were never verified, while the
  repo's own backend example named a different one — **the backend profile is part of the auth path
  and gets the same satisfiable-on-target verification as an ssh/sudo prompt**. Note the state-lock
  is bookkeeping, not an infra action — but the human can't tell a lock-denial from a real one
  mid-ceremony, which is exactly why it must fail on the agent first.
- Composes with the two standards above: remote state makes the planfile trustworthy across
  checkouts; IaC-first makes the script the only mutation surface.

## Service topology: software/state split

Every service separates **software** (image/repo, rebuildable) from **state** (ONE named
docker volume: DB data via `PGDATA` subdir + dumps + anything needed for identical
resurrection). The **runnable unit** for DR is: image (or repo@ref) + state volume +
secret store + object storage (media) + edge/DNS — restore = provision box, restore
volume, `up` at the ref. Two hard rules paid for in a prod outage:

- **A stateful-path flip (PGDATA/volume/bind relocation) NEVER ships ahead of its data
  migration.** The migration is atomic with, or precedes, the compose change — otherwise a
  routine deploy silently boots the service on EMPTY storage while the real data sits in
  the abandoned path. Stage-first, and gate on data-present.
- **Image ↔ state is a compatibility contract**, not a pairing: restore is always
  *volume → migrate with this image → verify counts*, never "attach and up".

## Closed-vocabulary values are ENUMS at every boundary, and the INPUT boundary is the one that leaks

A value drawn from a fixed set (a scope, a tier, a status, a kind) is an enum in the database, an enum
type in the API schema **for arguments as well as fields**, and something the UI *iterates from the
schema* rather than re-declares. The typical half-done shape is: the storage column has choices, the
API declares an enum type for output, and then every mutation argument is typed as a free string with
a comment listing the legal values. That shape passes review because "the enum exists" — and it is the
defect, because the boundary that admits data is the string one. Two clients (a UI and an automation
path) then each carry their own idea of the legal set, and a user is shown rows they cannot create.

Rules:
- **Argument types are the gate.** A free-string argument next to an existing enum type is a bug,
  not a shortcut. Test it by introspection (no argument named for the enum is typed `String`), not by
  grep.
- **A list of tokens is a list of enum members**, not a JSON array of strings validated by an `if`
  inside one mutation. Put the validation in the type so every path shares it.
- **The UI enumerates the schema's enum** (codegen or introspection) and renders labels generically;
  a hand-written label map in the client is a second definition of the same vocabulary — exactly what
  a second-definition check is meant to catch.
- **Every writer goes through the same typed boundary.** An automation/agent path that reaches the
  storage layer with a wider vocabulary than the UI is how "impossible" rows appear.

Copy the repo's existing end-to-end enum (there is usually one) rather than inventing a new pattern.

### "We don't know" is a member of the vocabulary, never folded into a default

**An enum derived from input a producer may omit carries an explicit unknown member.** Mapping the
empty case onto a real member — the commonest, the catch-all, the first — makes the record assert
something nobody measured, and nothing downstream can undo it: the two are now the same value. A
report that aggregates the field shows the unknown bucket rather than distributing it. Where the
bucket exists only because of a cutover (records written before the field existed), say so in the
field's documentation, so it drains instead of becoming permanent.

**Scope:** derived or denormalised fields (source, channel, category, tier, attribution) computed
from optional input. **Where it is wrong:** an absence with one meaning BY CONTRACT, such as an
omitted priority the schema defines as `normal` or an absent flag meaning `false`; there the empty
value *is* the default, and an unknown member adds a state nothing can act on. The test is whether
the producer *decided* to omit the value or *failed* to send it.

### A list put into a one-value slot becomes ONE value, with no error

**When a text template has a slot for one value and the value can be a list, the list is stringified
into a single element, its items joined with commas.** A call meant to fetch several keys fetches one
key that does not exist, and nothing errors. Encode the collection for the slot's type (a list as a
list), and assert the element count at the boundary. **Where it is wrong:** a type-aware builder (a
structured request object, a JSON tool's typed argument) already binds a list as a list, and adding
encoding there double-encodes it.

### A FILTER argument is a boundary too, and the failure there is matching SEMANTICS

The shape above is an argument that is *untyped*. A filter can be typed and still wrong: **a filter
over a closed vocabulary must match EXACTLY.** A substring lookup there accepts values the vocabulary
does not contain and answers with a **superset** of the intended rows. Two failure modes, one
invariant — keep them together, because a reviewer who fixes one and not the other has fixed nothing:

- **the exact option is absent or unusable**, so a caller reaches for the loose one; and
- **the argument looks exact and is not** — the dangerous half, because a careful reader is not warned.

⚠️ **The grep shape: two arguments for the SAME field that disagree on matching semantics.** One
enum-typed and exact, one string-typed and loose, over the same closed set — **one of them is wrong
by construction.** Searching for loose lookups alone is noise: substring matching is correct and
intended on a display name or a description. What makes it a defect is the field ranging over a
**closed set**.

**Take the inventory from the GENERATED SCHEMA, not the filter class.** Frameworks generate arguments
from a declarative field list, so they appear nowhere in the source you are reading and the class
body systematically under-reports what the API exposes. A reviewer grepping only the source sees the
hand-written half and concludes the surface is smaller than it is.

**The consequence class is not "a wrong row" — it is a wrong row that biases a DECISION.** Nothing
errors, nothing is empty, so nothing is ever filed. Measured instance: a vocabulary value annotated
in source as deprecated in favour of three successors **over-matches exactly those three**, so a query
asking *"how much is the deprecated thing still used?"* returns four times its true value — a
measurement that lies in the direction of inaction, about the very migration it was run to check. A
wrong number nobody acts on is a bug; a wrong number that argues against finishing a migration gets
acted on.

**Narrowing a shipped filter is a semantic change to a contract, so price the blast radius first.**
Enumerate every consumer before tightening it — and have the owning agent confirm its own side rather
than accepting your reading of their code. That check costs minutes and is what separates narrowing
from breaking.

⚠️ **PARTIAL compliance on one object is a stronger smell than total absence.** Where nothing is
typed you can believe the rule was never applied. Where two fields of four are typed and two ship the
closed vocabulary as a plain string — with the correct vocabulary already defined server-side and
simply not exposed — somebody applied the rule, stopped, and nothing noticed. Measured on a single
type carrying four plan-related fields: two enum-typed and correct, two closed-but-untyped, inches
apart. **Look for the half-done object, not the untouched one.**

⚠️ **And the cost GROWS, which is the argument for urgency this rule otherwise lacks: a closed
vocabulary shipped as a string teaches consumers to PARSE it.** Downstream code starts taking the
value apart — splitting on a delimiter, matching a prefix — and that parsing works only because the
current serialisation happens to suit it. **Typing the field later then breaks those consumers
silently**, because the wire format changes to the vocabulary's member names: no error, no empty
state, just a value that never matches again. Measured instance sat on a billing indicator.

**So fixing a loose vocabulary is not a free correction — check how consumers CONSUME it first.** The
remediation and the defect have the same root: the loose type invited parsing where mapping belonged.
Typing the field is still right; doing it without reading the consumers is how a correctness fix
becomes an outage.

⚠️ **A commented-out attempt is evidence somebody sketched, not evidence it cannot work.** It reads
as *"this was tried and failed"* and is treated as a closed question. Measured on one such block:
across all history **no commit ever carried it uncommented** — it was never live, so there was no
failure to learn from. Check the history before inheriting the conclusion.

**A filter that is accepted and never applied returns everything, and looks filtered.** A wrapper
that collects unknown arguments and drops them accepts any filter and returns the whole collection,
which the caller reads as the filtered answer. Before trusting a filter argument, prove it
discriminates: pass a value that must return zero, and require zero. (Comparing counts with and
without it fails on data where the filter legitimately matches everything.) The same holds for an
option that asks for complete or uncached data: a caller whose decision depends on completeness
confirms that it got it. An ordinary read needs no such check.

**The other direction: a pattern that decides what to HIDE fails silently.** An over-broad query hands
back extra rows and the reader sees them; an over-broad exclusion removes rows, and what remains looks
like a complete answer. Wherever a pattern suppresses (an index's exclusion list, a log redactor, a
skip list, an alert inhibition): match on a word or token boundary, never a bare substring, above all
for a short pattern; report a count of what was suppressed beside what was kept; and test it against
something it must hide and something adjacent it must not. **Where it is wrong:** a deliberately
broad, fail-closed suppressor (a secret scrubber on an outbound channel should over-redact rather than
miss); the count is still required, because it shows the cost you accepted.

## One naming rule for every identity, checked in every store

**An agent or service is named once, by one rule, and every store spells that same name.** A
secret path, an auth role, a key-store item, a chat account, a lane table and a scheduler label all
name the same agent. Left to each store, the names drift into several shapes, a retired name stays
live in one store after it left the others, and nobody can tell which entries are one agent. That
is an audit gap, and on a credential store it is a security gap: a key nobody can attribute is a
key nobody rotates.

Rules:
- **The rule is DATA: closed lists of words, and one shape per kind.** The lists are the segments a
  name is built from (which lanes or roles exist, which places they run, which harnesses); the shape
  says how a kind of identity joins them (`{lane}-{place}-{harness}`, `svc-{service}-{place}`). Each
  list is a closed vocabulary (*Closed-vocabulary values are ENUMS*): a word not on it is not a name.
- **Every segment is always present.** A shape with an optional segment is two shapes, and readers
  stop being able to tell them apart. If one identity seems to need an exception, change the rule
  for all of them, and migrate the rest.
- **A name parses one way only.** If two words on the lists can combine into the same string, the
  lists are wrong; the check refuses the name as ambiguous rather than picking a reading.
- **A store's spelling is a fixed prefix and suffix around the name** (`agent-{name}-key`,
  `secret/agents/{name}`), declared once beside the lists. A store that needs a different
  spelling adds a derived form; it never shortens or reorders the name.
- **A retired word is listed with its successor, and refused everywhere.** Renaming an identity that holds a credential is a credential
  event: the new name gets a new credential and the old one is revoked, in the same rotation, never
  as a hand move.
- **A display name may differ from the identifier only by a rule that covers every identifier of
  that kind** (a machine's shown name beside its stable id). A one-off alias is drift.
- **A check fails the build on any name that breaks the rule, in every store that holds names.**
  `bin/name-check --spec <file>` reads the lists and shapes from the organisation's layer and the
  names from each store's export. It reports *not checked*, never clean, when it cannot read either.

**Scope:** identities a system authenticates or authorises (agents, services, probes) and the
stores that key on them. **Where it is wrong:** a human's account, which the identity provider
names; and a third-party product's own identifiers, which you do not choose. Those are mapped to a
conforming name in one table, not renamed.

## An invariant with more than one SOURCE is answered by ONE choke-point function

**Money (an allowance pool plus a paid balance), a quota, a permission: when an invariant can be
satisfied from more than one source, exactly one function answers it, and every caller uses that
function.** Adding a source means adding it *inside* that function, and shipping a test that fails
when any caller reads a source directly. The guard is on the **call shape**, not the import: a caller
that imports the helper and then reads a balance itself passes every "does it use the helper?" grep
while bypassing it — calling a shared helper is not using it. The scan fails on a call shape it does not
recognise, instead of skipping it, and it ships one known-bad example for each shape it knows.

**A feature that adds a source without the choke point is not done.** Its done-when names the
choke-point function and the bypass test **by name**, and its walk exercises the **consuming** path
(spend from the new source), not only the acquiring one (grant or buy it). The failure it prevents is
quiet: the new source is acquired correctly, shown correctly, and never spent, because one consumer
still reads the old source directly.

## A write path that does more than STORE is a choke point too

The rule above is about reading an invariant from several sources. Its mirror is the write side, and
it fails more quietly: **when an existing write path does something beyond storing the value —
strips identifying metadata, normalises an encoding, derives a companion artifact, enforces a size
bound — every new writer must go through one function, and the extra step must be asserted on the
NEW path.**

The danger is that the second writer looks trivially correct. Storing bytes *is* the obvious job; the
sanitisation is invisible at the call site, absent from the field's name, and usually documented
only in the first caller. So a CLI, an importer, a migration or a fixture loader gets written that
"just sets the field", and the result is indistinguishable from the correct one on every screen —
the artifact renders, the tests pass, and the thing that was being stripped is now published.

**"Both callers use the same helper" is not an assertion, it is the thing that stops being true.**
It is true on the day the second caller is written and silently false after the next refactor, which
is exactly when nobody re-reads it. So the test for the extra step is repeated against the new path,
on input that actually carries what is being defended against — not because that caller is suspected,
but because the duplicated assertion is the only thing that fires when the paths diverge.

Two corollaries:

- **Put the permission check in the CALLERS, not the shared function.** The API enforces
  authorisation; an operator tool exists to act without it. A `skip_permissions=True` parameter on
  the shared function is how a bypass becomes reachable from the request path.
- **A field whose write path sanitises should be hard to write any other way.** If setting it
  directly is one line, someone will write that line.

## A first run creates: a patch alone fails on a clean system

**A store's *patch* (merge a field into an existing record) is not a create.** Against a path that does
not exist yet it returns not-found. So a bootstrap written as *"patch the field in"* fails on a clean
environment and succeeds forever after, and the only person who ever sees the failure is the first
user of a new environment, the one least able to tell a bug from their own mistake. A first run uses
the create verb, or creates then patches; say in the script which one it takes. **Where it is wrong:**
when another system owns the record's creation, not-found is correctly fatal, and turning it into a
create hides the missing dependency.

## A tool that BYPASSES the permission model is shaped by how cheaply it can be verified

Operator tooling that repairs live data — fixing a lockout, correcting ownership, setting content
nobody can reach through the product — necessarily acts outside the authorisation model. That is
legitimate and often the only option: a permission system working correctly will produce states that
cannot be repaired from inside it. What makes it safe is not restraint in what it can do, but how
hard it is to run blind:

| Property | Why |
|---|---|
| **Read-only subcommands exist and are the obvious first move** | Most "something is broken" reports are answered by a listing. An inspect step that is awkward to reach gets skipped. |
| **Every mutating action takes a dry run that names the row** | The dry run must print the same lines as the real one, or it is not a rehearsal of it. |
| **Targets match EXACTLY; ambiguity is an error that lists the candidates** | Silently taking the first match is how the wrong production row gets edited. |
| **The undo is printed at the moment of the change** | An operator who has just made a mistake should not have to derive the reversal. Capture the prior state *before* mutating, or the hint names the new value. |
| **The repair tool cannot create the condition it exists to fix** | It runs outside the model's own guards, so the guards it bypasses have to be restated in it. |

⚠️ **The last row is the one that gets missed.** A model-level guard (a check that refuses to remove
the last administrator, a constraint that keeps a record reachable) is enforced on the path the
product uses. A tool that writes underneath that path does not inherit it — so the tool built to
resolve lockouts will happily create one. Enumerate the guards on the path being bypassed and
re-assert the ones that still apply.

Exclusions are a design statement: name the operations deliberately left out and why, so the next
person extends it on purpose rather than discovering the gap mid-incident.

## Gate the AFFORDANCE on the same predicate as the action

When a server refuses an action, the client must not offer it. This is not a security fix — the
refusal already holds — and that is precisely why it gets deprioritised: nothing leaks, so it reads
as cosmetic. What it actually produces is a control that can only ever fail, which a user reasonably
reports as a broken product, or as a permissions bug that does not exist.

Three things make the fix stick:

- **Gate the handler as well as the view.** A handler that trusts the template hiding it is one
  refactor from being wrong, and the template is the easier of the two to change.
- **A permission fix ENUMERATES the sibling surfaces.** Ungated controls cluster: they were written
  together, they sit on the same screen, and a fix scoped to the one that was reported leaves the
  rest. Gating one control and stopping is how the same defect is filed twice.
- **Mutation-check the gate.** A suite that goes green *before* the gate is added proves nothing
  about it — it never rendered the control. Remove the guard, watch the new test fail, restore it.
  Without that step "tests pass" is compatible with the gate not existing. When the defect was at a
  call site, the test drives that call site, and putting the old expression back must turn it red; a
  test of the helper alone stays green.

  **The restore has to survive the driver dying.** A script that edits the source in place and then
  crashes, times out or is killed between "write the mutant" and "restore" leaves the mutant in the
  tree. The next commit ships it, and if no test covers that line, nothing goes red. Where the
  toolchain allows, mutate a copy and the tree is never touched: a scratch worktree, or an overlay
  such as Go's `go test -overlay`. Otherwise check that every mutant applies before writing any,
  restore in a `finally`, and compare the file with a saved copy before committing, because
  `finally` does not run on SIGKILL. A mutation tool that never edits the tree in place needs none
  of this.

  **A mutant run that ends in a timeout, a panic or a crash is not a kill; it is the end of the
  run.** Where tests share one process (most test runners, per package or per file), the crash
  stops every test queued after it, and a gate that counts the failures logged before the crash
  reports "the suite caught the mutant" when most of the suite never saw it. Report each test as
  KILLED, SURVIVED or NOT RUN; every test the crash prevented is NOT RUN, and a gate with any NOT
  RUN fails rather than passes. NOT RUN means stopped by the crash, not a platform skip or an
  expected-failure mark, which read the same on the unmutated run. A mutant that does not compile is
  NOT RUN as well, for every test: the build refused it and no test saw it. A hang counts as a kill
  only for the one test whose own assertion bounds the time, and only when the unmutated code passes
  that test inside the same bound; the rest of the suite must still run against the mutant. The usual
  fix is a bounded client or deadline in the test harness, so an unanswered call fails one test
  instead of hanging the run, plus a gate that fails by name on a panic or timeout the UNMUTATED
  run does not also produce. A test that expects one (a death test, an expected-panic test, a
  slow-client test that asserts a timeout) is scored by its own assertion, never by the gate: a
  blanket "any panic fails" makes that gate impossible to pass, and the cheapest way out is to
  delete the security test.
  **Where it is wrong:** a runner that gives each test its own process, where the crash is raised
  by the mutated code inside that test. There the crash is a real difference in behaviour for that
  one test, and no other test was stopped by it.

⚠️ **A user reporting "I can do X" is usually reporting an AFFORDANCE, not a capability.** They saw
the control; they may never have watched the request fail. Establish which before filing it as a
hole in the server — the remedies are unrelated, and the wrong one sends people to audit a
permission model that is working.

## A DRY RUN must enumerate what it CASCADES, not only what it MATCHES

A destructive command's preview is the whole safety mechanism, and the usual
implementation quietly breaks it: the preview counts **the rows the command
matched**, while the deletion also takes **everything the database removes on
its behalf**. Those two sets are different precisely when a match has pulled in
something that was never meant to be in scope — so the preview is silent in the
one case a human is relying on it to speak.

The shape, which recurs wherever a cleanup matches on a naming convention:

- the command matches *test* records by a marker — a name prefix, an email
  domain, a slug convention;
- one matched record is a **parent** with a cascading relationship;
- a **real** child has attached itself to that parent since the marker was
  minted, through ordinary use that nobody recorded;
- the preview reports the matched set, which does not include the child;
- applying it deletes the child, and the report never named it.

**So the preview must be computed from the delete, not from the filter.** Ask
the database what a deletion would remove — most ORMs can collect exactly this —
or enumerate the cascading relations explicitly and count them. A preview that
re-implements the filter is testing the filter against itself. The list of people
to tell comes from the same change set, not from a *published* or *active* flag;
compare the two counts. A flag that marks a record as deleted may still exclude it.

Two corollaries:

- **Refuse the entangled case rather than reporting it.** When a matched parent
  owns a child that the markers do not match, that is not a line in a report to
  be read carefully at 2am — it is a signal that the marker no longer means what
  it meant. Fail, name the entanglement, and make the operator scope it by hand.
- **The absence of a backup changes the severity, not the design.** A cleanup
  whose preview under-reports is a defect either way; without a restore path it
  is an unrecoverable one, and "we can restore" is a claim that itself needs a
  proven restore, not an assumed one.

## A refusal must name the way out

Refusing rather than guessing is right — an ambiguous or missing target should
stop the command, not be resolved by picking something. But a refusal that
states only what failed leaves the person exactly where they were, and they will
route around it: guessing at identifiers, reading internal records to reverse
out a value, or reaching for a lower-level tool with none of the guard rails
that just stopped them. **The detour is usually more dangerous than the action
they were refused.**

So a refusal carries the next move, concretely: the command to run, with the
argument already filled in where it can be.

```
No user matches 'name' (tried username and email, exact).
  Find it with: <tool> users --search 'name'
```

⚠️ **This also tells you when a tool is missing a capability.** If a refusal has
no way out to name, the gap is not in the error message — it is in the tool. An
exact-match lookup with no search beside it demands the identifier the operator
is trying to discover, which is the one thing they cannot supply. Finding
nothing to write in the error is the signal to build the missing subcommand, not
to word the refusal more carefully.

The rule generalises past CLIs: an API error, a validation message and a
permission denial are all refusals, and each one is where a person decides
whether to work with the system or around it.

**A guard a person can hit ships with its way out in the same change.** The unblock command or
procedure lands in the same pull request as the guard, is named in the refusal, and is exercised once
in its tests. **Where it is wrong:** when the only way out is a human decision, the way out is the
record that decision creates; name where it is written.

### A REDACTED step still owes its failure a reason

The extreme case of a refusal that names nothing is a step that **must** hide its
output — a task that handles a credential and is therefore silenced, masked or
logged at a redacted level. Hiding the *payload* is right. Hiding the *failure*
with it is not: the run reports a bare non-zero exit, and the next step is
guesswork on a credential path — which is precisely where people start switching
the redaction off "just to see".

**So the step carries its reason out on a channel it has characterised as
value-free:** an HTTP status, an error class, or a status word the step itself
chooses and writes somewhere the silenced output does not reach. A follow-up step
turns that word into a real failure with a message naming which leg broke.
Diagnosis without exposure.

⚠️ **Scope — a tool's raw error output is NOT value-free by default.** Some tools
echo their input when they fail: a parser's traceback can print the document it
could not parse, a CLI can repeat the argument it rejected. Forwarding that
channel from a credential step publishes the credential in the failure message.
Characterise what a tool's error channel carries before forwarding it; where you
cannot, map it to a status word and forward only the word. Truncate either way.

## Public engine, private config

An IaC repo has two kinds of content, and only one of them can ever go public:

| Layer | Contains | Home | Publishable |
|---|---|---|---|
| **Engine** | playbooks, roles, compose files, scripts, tests — *how* things are done | the main repo | yes, by design |
| **Config** | inventories, host addresses, network policy, per-site values — *what* it's done to | a **private overlay repo** | never |
| **Secrets** | credentials | the secret store only | never, in either repo |

The engine reads the overlay by path (`-e policy_dir=…`), so the public half is complete,
runnable, and reviewable, while the private half stays a small diffable set of data files.
The split is what makes "should this repo be public?" answerable at all — otherwise a single
internal hostname anywhere in the tree vetoes publishing the whole thing forever.

**The same split governs the repo's WRITING, and there the divider is AUDIENCE, not polish.** Two
top-level directories: **`docs/`** is the published manual — architecture, API reference, runbooks,
decision records, guides — readable by anyone who gets the repo, including a customer, a
contributor or a future owner. **`notes/`** is internal: working notes, investigations, scratch
analysis, session and hand-off records, and anything naming internal hosts, engagement specifics or
unshipped plans.

⚠️ **Do not split it by draft-versus-finished.** That is a lifecycle property, it already has a
`status` field, and a draft can be perfectly publishable while a polished internal analysis never
is. Audience is the property that decides whether a file can be shipped, open-sourced, handed to a
client or attached to a proposal — and it has to be answerable **from the path, before anyone opens
the file.** A tree that mixes the two turns "can we publish this?" into a per-file review every
single time.

What follows immediately:

- **Publishing, or handing the repo to someone else, becomes one reviewable operation** — remove
  the internal directory — instead of a file-by-file audit. **If that operation would not be safe,
  the split is already broken, and that is the bug to fix** rather than a reason to audit.
- **A redaction sweep starts in the published directory.** An internal hostname or ticket reference
  there is the finding; the same string in the internal directory is expected and is not.
- **Internal is not unreviewed.** Those files are committed and reviewed like any others — they are
  in the repo because the next person working here needs them, and separate because the next
  *reader* may not be one of us.
- **Session records and hand-off exports are always internal**, whatever they contain: they name
  people, seats and systems by construction.

⚠️ **The published half lives IN the repository, not in the forge's wiki.** A wiki is a **separate
git repository** — its own URL, its own refs — so moving a directory in the code repo never
populates it and nothing holds the two in step. Measured on one forge: a repo's wiki URL resolved
successfully with **zero refs** while the code repo listed dozens of branches, so the wiki looked
available and was simply a different, empty repository. Its pages are also a flat namespace of
names rather than paths, which means it **cannot carry the audience boundary this rule depends on**:
there is no directory to remove and no path to read the answer from.

The deciding property is the same one that makes the split work at all: **documentation kept beside
the code changes in the same commit and is reviewed in the same pull request.** A wiki drifts
because nothing ties a page to the change that invalidated it.

**Private is not a licence to commit secrets.** The overlay is *lower-sensitivity*, not
*safe*; the same secret-scanning gate and the same store-everything-else rule apply. If a value
would burn on disclosure, it belongs in the store even in the private repo.

Do the split **when you create the config**, not when you decide to publish — retrofitting
means rewriting history. Scope of a *policy* is a separate question from location of its *config*;
see `security.md` → *Pick the rung from the CONSUMER*.

## The engagement is the top-level namespace in every system

An organisation that works for several engagements — its own business, clients,
a household — keeps each one's resources apart in **every** system that holds
them: the forge organisation, the identity realm, the secret store's path prefix,
the storage bucket or vault. **Use the same engagement key as the top-level
segment everywhere** (`<engagement>/…` in the forge, a realm named for it,
`<mount>/<engagement>/…` in the secret store).

What it buys: a policy can be written against a prefix, so a mistake inside one
engagement cannot grant another's; *"what does this engagement own?"* is one
listing per system; and offboarding an engagement is deleting one namespace
rather than hunting through a shared one.

**A person is an owner too — one rule, two kinds of owner.** Data private to one
person sits under that person; data shared across an engagement sits under the
engagement. Every space has exactly **one** owner, and its audience follows from
the owner: the engagement's members, or that one person. A person who belongs to
several engagements does not get one merged store — they get access to several
spaces, and any single view of "everything I can see" is **composed** from
separately-gated spaces, never filtered out of one shared store. A filter bug in a
shared store is a leak; a composition bug is a missing panel.

⚠️ **Scope — five limits, each the mirror of a way to over-apply it:**

- **Shared platform services are not split per engagement.** One identity server,
  one secret store, one forge serve every engagement; the namespace lives
  *inside* them (a realm, a path, an organisation), never as a duplicate server.
- **The operator's own platform is an engagement too.** Resources that genuinely
  serve every engagement — CI runners, resolvers, monitoring — belong to the
  operator's own namespace, not to an unnamed shared bucket nobody owns.
- **Private is not the same as personal.** A person's working notes *for* an
  engagement belong to the engagement, held privately — the owner is whose data
  it is, not who may read it. They leave with the engagement, not with the person.
- **A private area inside a shared space is only as private as the whole space.**
  Every clone, backup and history of the shared store carries it, so a per-path
  permission on the serving layer does not make it private. Give each person
  their own space, so the boundary sits at storage. A namespace-holding account
  need not be a login: it can exist with sign-in disabled until the person wants
  it. *Permission tiers* on shared content — who may edit and who may only read —
  are fine inside one space; **privacy** is not.
- **Conform on creation or on touch, not by migration.** A new resource takes the
  namespace from day one. An existing one moves when it is being changed anyway,
  because a live path has consumers that must move with it; a sweep that
  relocates working resources to satisfy a convention trades real outages for
  tidiness. The convention is a direction to trend in, not a gate.

**An AI writes where its connection is scoped, and sharing is a move.** Where AIs work in these spaces
(one per person and one shared, say), each space has one AI connection scoped to it, with its own token,
and one rules page that no AI can edit. The platform enforces that (a protected path, a write gate),
not a request. Page shapes and routing inside a space live on its rules page, so they are its owner's
conventions; the core holds only the boundary. Measured: two assistants in one household wrote the same
weekly document in two shapes for a week, because each carried its own conventions instead of reading
one page per space.
- **The write target follows the connection.** Private work goes to the person's own space, and shared
  work goes to the shared space only when the request names it. **Where one connection spans several
  spaces, its default target is configured, never inferred** from the content: the first wrong guess
  puts private work in every clone and backup of the shared space.
- **Sharing is a move, with a pointer left behind,** never a per-document permission (the private-area
  limit above). **Its mirror, unsharing,** moves the document back, and leaves no pointer in the shared
  space when the title itself is private: a pointer names what it points at.
- **Scope:** spaces stored in version control with access per repository, and AI connections with
  per-space tokens. Storage that enforces access per document is a different system; the move is still
  the safer default there, but not the only correct one.

**A lookup must key on the segment too.** Segmenting where things are *stored* does not help if the
code that *finds* them keys on a name alone. Where one service serves several identity realms or
tenants, a secret or credential lookup keyed on the username returns another tenant's secret the day
a second realm mints the same name, and it returns it as a successful read. Key on (realm, subject),
never on the name. The same defect at the authorisation layer: role names flattened across clients
into one set, so a role that grants everything in one tenant's client grants it in all of them.
**Scope:** shared services with more than one realm or tenant. A single-realm deployment is not
exposed, which is exactly why the defect ships: it is correct until the second realm exists.

The rule below is this one applied to a local disk, which has no namespaces of
its own.

## A local checkout names its organisation when repo names collide

A forge namespaces repositories by organisation (`org-a/secrets`, `org-b/secrets`); a local disk does
not. Two same-named repos cloned side by side either collide or are told apart by path accident, and
an agent standing in `~/projects/secrets` will confidently act on whichever org's repo happens to be
there. **Keep the plain name in the forge; prefix the local directory with the organisation**
(`org-a-secrets`, `org-b-secrets`). Never infer which organisation a checkout belongs to from its
directory name: read its remote.

## A projects root holds one clone per repository, and nothing else

**On a machine where agents work across many repositories, the directory they share is an index:
every entry in it reads as "a repository someone works in".** A restore, a parked copy, a second
checkout or a vendored clone left beside the real ones is read the same way, and an agent sent to
"the repo" may work in whichever entry it finds first. So the top level of the projects root has
four kinds of entry and no others:
- `<root>/<repo>`: exactly one clone of each repository you work in, named as the forge names it
  (organisation-prefixed only when names collide, as above).
- `<root>/worktrees/<repo>-<branch>`: the only place for a second checkout of any repository. No
  other directory holds linked worktrees, **including one inside a clone** (`<repo>/.worktrees/`):
  a scan of the top level cannot see it, so it is checked by asking each clone for its worktrees.
  A detector or an index that walks a tree skips second checkouts and prints how many it skipped, or it
  counts each file once per copy; a tool whose subject is the copies reads them all. **A scan for secrets
  or private data also reads every copy,** because a second checkout can hold files the first one lacks.
  **Scope:** a coding harness that creates and removes worktrees in its own directory owns their
  lifecycle; they are listed, not counted, and a leftover is that harness's cleanup to run.
- `<root>/_ref/<name>`: third-party clones you only read. A fork you commit to and propose from is a
  repository you work in, so it belongs at the top level, not here.
- `<root>/_soak/<date>/`: entries archived with a recorded backup, waiting out their retention. A
  purge is a dated, scheduled step, never a hand removal.

Restores, backups, scratch and build output go in a scratch area or a state directory, never here.
A repository with no remote is reported, because it is the only copy and nothing else will notice
if it is lost.

**Check it, report only:** `bin/projects-conformance --root <dir> --ref-list <file>` lists every
non-conforming entry by class and moves nothing. Which clones are third-party is **declared** in
the list, never inferred: a fork in your own account has a remote shaped exactly like a repository
you develop. Without a list, the tool reports that class as not checked, never as zero.

**Scope:** a shared projects root on a multi-repository machine. A machine that holds one
repository has nothing to index. **The mirror:** moving an entry is not free either. Some entry is
some agent's working directory, and a move it did not make leaves that agent working in a path that
no longer exists. So a move is that agent's own step, recorded where its working directory is
declared, never a bulk tidy-up.

## Environment facts are STATED in a registry, never inferred

**Which systems exist, which hosts are production, and which merges deploy are facts to look up,
never to infer.** An inference from one repository's history, a session's transcripts, or a naming
pattern returns confident wrong answers, and its errors fall in the unsafe direction: *"cloud
providers: none"* reads as *"nothing here to protect"*.

- **Production hosts are listed BY NAME.** A heuristic such as "hosts whose name contains `prod`" is
  not a safety control. It is a list of the hosts that happen to be named conveniently, and it
  silently exempts every production host that is not. Measured: an automated environment scan
  concluded "no cloud providers, no deploy targets" for a machine managing several, and its hostname
  heuristic missed the largest production host.
- **Write the facts machine-readably, in one authoritative place:** providers, production hosts,
  and which merges deploy. Where a pull-based deployer watches a branch, **a merge is the deploy**,
  so release-scope rules apply at merge time. Anything that makes a safety decision (a classifier, a
  permission rule, an agent choosing whether a command is risky) reads that place.
- **A roster assembled from memory has the same defect one layer up.** Count members from the
  registry rather than recalling them; a hand list that drops one entry is indistinguishable from a
  complete one.
- **Reconcile a registry against the systems it describes in BOTH directions, and report both.** On
  the system but missing from the registry is the direction everyone checks. In the registry but
  missing from, or dead on, the system is the one a hand sweep misses, because a person checks the
  rows in front of them, and it is not a bookkeeping nit: it is coverage you believe you have.
  Measured: a manual sweep of a credential registry found stale users, keys that should have been
  switched off, and two backup uploaders that had never used their key. No detector found any of
  them, because nothing compared the two sides. A registry that *is* the system of record has nothing
  to reconcile against.
- **Scope:** any decision that depends on *"is this production?"* or *"what systems exist?"*. The
  registry is only as good as the process that writes it, so provisioning writes the row before it
  creates the resource.

## A worker claims its registry row at BOOT, not at the next rotation

**The row that says who currently holds a seat is only as current as the last thing that wrote it,
and "the next rotation sweep will catch it" is a schedule, not a guarantee.** A worker that boots in
place of a dead, restarted, or replaced seat writes its own identity into that seat's registry row as
part of booting, in the same act, never deferred to a periodic sweep — and the write is a
compare-and-swap against the row's last-known holder, or is preceded by a liveness check of that
holder, never an unconditional overwrite. Measured: a registry check run at successive rotations
found the count of rows claiming "current" with nothing behind them growing — not shrinking —
because every row's only writer was the rotation sweep itself, and any worker that started or
restarted between sweeps left its row stale for the whole gap in between.

**Where a claim at boot is wrong even within scope: the previous holder is still alive.** A worker
started as a replacement while the old one is only slow, partitioned, or mid-drain takes over the row
unconditionally, the router sends it work, and the live old one goes invisible — two holders, one row,
no error from either. That is the measured case with one property inverted: the predecessor present
instead of dead. When the predecessor still answers, the newcomer refuses the claim or records a
conflict instead of taking the row.

**Scope:** any seat, worker, or process whose "who currently holds this" row a router, monitor, or
human reads to decide where to send work or whether something is alive.

**Where it is wrong:** a resource with no successor — a one-shot job, a worker being retired rather
than replaced — has no boot-time claim to make, because nothing takes its row over. The right action
there is to retire the row at shutdown, not leave it stale waiting on a claim that will never come. A
crash has no shutdown to retire the row at, so the periodic sweep stays as a backstop for that case —
no longer the only writer, but still the thing that flags a row stale when nothing claimed or retired
it.

## Deploys & health — pull-based

- **Boxes deploy themselves** (webhook, HMAC-verified, + catch-up timer gated on CI-green
  commit status). CI holds no credential that can reach a box; SSH stays operator-only.
- **Two health surfaces, never conflated**: `/health/` = liveness (shallow, no DB — the
  container healthcheck) and `/health/ready/` = readiness (DB reachable + no unapplied
  migrations, 503 on fail — what MONITORING probes). A liveness-only monitor watched a
  total functional outage stay green.
- **Monitoring must not share fate with what it watches**: in-app dead-men (celery/beat)
  are a layer; the authoritative probe is external (blackbox → Alertmanager).
  The same holds for any **detector and the corrector it guards**: on one host, timer, agent or
  credential, one fault disables both, and no alert fires because the alerting half is the one that
  died. Separate them, or add an independent heartbeat that alerts when the detector goes quiet.
  **Where it is wrong:** a corrector whose own failure already raises an alert in a separate system.
- **Scripts re-exec'd by path need the git exec bit AND `exec bash "$path"`** — checkout
  restores committed modes; a 0644 script killed a prod deploy with "Permission denied".
- **compose v1→v2 RENAMED the images it builds, so old rollback targets no longer resolve.** v1
  joined project and service with an underscore (`myproj_web`), v2 uses a hyphen (`myproj-web`).
  Nothing warns you: the upgrade is silent, new builds tag the new name, and the break only surfaces
  the day you need it — a rollback to a pre-upgrade tag, or any script/compose file/runbook that
  names an image literally, fails with "no such image" during an incident. Before trusting a
  rollback path after a compose upgrade, `docker image ls` the ACTUAL names on the box and reconcile
  both spellings (retag the survivors, or pin `image:`/`container_name:` explicitly so the name stops
  depending on the compose version).
- **A Docker network added for one narrow purpose (a database side link) is created `--internal`
  (compose: `internal: true`), or it can take over the container's default route.** Docker takes a
  multi-network container's default gateway from the highest-priority non-internal network, then in
  name order, so a new network that sorts first silently moves all of the container's outbound
  traffic. Measured on Docker 29: adding `aaa-side` beside `zzz-main` moved the default route to
  `aaa-side`'s gateway; the same network created `--internal` left it on `zzz-main`. Create it
  internal before the first attach (changing it later means detaching and recreating every member),
  and assert `docker network inspect -f '{{.Internal}}'` reads `true`. **Scope:** a host-local network
  that should not carry the container's outbound traffic. When the side network must reach outside
  itself, keep it non-internal and pin the main one instead (`--gw-priority`, Engine 28 and later);
  measured, that also kept the route.
- **A change that stops a host's services fetches everything it needs first: packages, images, and
  the rollback's too.** The host may serve its own DNS, registry mirror or proxy, so once its services
  stop, the network the upgrade expected is gone, and a rollback that needs the network fails the
  same way. Then prove the stop-to-start window runs offline, with downloads refused
  (`apt-get install --no-download`, `docker compose up --pull never`): a step that quietly reaches
  out, such as an `always` pull policy or a package script that downloads, defeats the cache. Check
  that the cache fits on the disk before you start. **Scope:** an in-place engine, runtime or
  OS-package upgrade on a host that runs its own infrastructure services. An immutable rebuild with
  its artifacts baked in is outside it.

## A deploy narrowed to one service leaves its siblings on the old shared config

**It updates the shared file and restarts only the service it names, so the siblings keep running the
old config, with no error.** When the change touches the shared part, apply it to every reader, or list
the ones still to do.

**Scope:** a config that several services share and read only at start. **Where it is wrong:** a change
confined to the named service. Widening that deploy restarts healthy services for nothing.

**Where a proxy reloads by itself, start the new backend first.** Merging the change that moves a live
address is then the moment it takes effect, and an address whose backend does not exist yet is an outage.

## A deployable repo stands alone — the stack-repo properties

A repository that something deploys from carries everything needed to deploy it, gate it and find it
**without its former siblings**, and stays publishable later. Each property below is implicit in a
monorepo and breaks silently when a stack is extracted, so each is a review check.
`templates/stack-repo/` is the layout (properties 1–3, 6 and 11–13 ship in it as working files), and
`governance scaffold --template stack-repo --out DIR` creates whatever a repository is missing without
overwriting anything.

1. **CI reports a status on the default branch before anything deploys from the repo.** A status-gated
   pull deployer reads "no status" as "not green" and waits forever, so a new repo without CI is a
   silent deploy stop.
2. **The secret-scan gate proves its rules fire**: a positive fixture caught by a named rule id, and a
   negative fixture of env and template shapes (empty values, `${VAR}` placeholders) that nothing
   catches. A clean scan alone cannot tell "no secrets" from "rules that match nothing". Exclude the
   scanner's own fixtures by a narrow, named path, and test that a real positive outside that path is
   still caught.
3. **The README has a `Contracts` section**, one line per cross-repo runtime edge: external networks
   joined (and their owner), hostnames resolved that another repo's containers own, ports exposed to
   others, secret-store path *prefixes* read — names only. Splitting repositories does not split the
   runtime fabric, and this list is the only place that coupling stays visible.
4. **Deploy parameters are data in the repo's own deploy vars**: repo slug, watch path, target dir,
   state file, unit name. A shared role's defaults name some other repository, so inheriting them
   deploys the wrong thing or nothing.
5. **Shared substrate is vendored under drift detection, never hand-copied**: every file copied from a
   shared home is listed in a manifest, and CI fails on unexplained divergence. A hand-copy diverges the
   first time either side changes — and the second hand-carry is the trigger to automate.
6. **No hard-coded checkout paths, home directories or sibling-repo slugs**; a script derives its repo
   root from its own location. Such a path works only on the machine that wrote it, which is why the
   template's lint fails the build on one.
7. **The registry row exists before the repository does** (what / where / why / status), and the
   deploy credential's scope is verified by a read against the new repository, never assumed. A
   credential still scoped to the old repository fails at the first deploy, when nobody is watching.
8. **Extraction is copy → gate → re-point → prove no-op → delete, and the copy is a squash import**
   with a provenance line (donor and commit), never history-preserving when the donor's history holds
   credentials or organisation identifiers — that history stays in the donor. The donor keeps its copy
   (behind a thin `MOVED.md` pointer) and rollback stays "re-run the old deployer" until the new
   repository's deployer has logged an identical-tree no-op and one real change has deployed end to end.
9. **A retire pass precedes any move**: artifacts with no deploy path, roles nothing references and
   decommission playbooks for things already gone are deleted in place first, never migrated. A move
   gives dead weight a new home and the look of being owned.
10. **One decision log per repository**, holding only the decisions it owns; a cross-cutting decision
    stays in the donor's or the platform's log and is linked, not copied — two copies drift, and each
    reads as the authoritative one.
11. **The repository splits into a generic `module/` and a private `overlay/`**: the module is
    parameterised and publishable, the overlay holds the organisation's hosts, inventory, secret paths,
    dashboards, probes and alerts — core, adapter, local, as in a governance render. Publishing later
    is then "publish `module/`, relocate `overlay/`" instead of an audit of every file.
12. **Core services are consumed through declared inputs, never literals** — identity issuer URL,
    secret-store address and path prefix, edge network name, an optional bus URL — listed under
    `Contracts` → *Inputs*, and the module starts with none of them set (a plain env file, no SSO). A
    module that needs one organisation's core services just to start cannot be tried, tested or
    published anywhere else, and a test that renders its config with empty inputs is what proves it.
13. **CI lints `module/` for the organisation's terms** — its domains, private network names and
    secret-path prefixes, from a denylist the overlay owns — and for checkout paths and references into
    `overlay/`; a missing denylist is *not checked*, never clean. Genericness without a gate decays on
    the first urgent fix.

## An integration that MIRRORS external state ships a push handler AND a pull reconcile

**Any code path that copies state owned by an external system into the local store ships three
things in the same change, or it is not done:** a **push handler** (webhook or callback) that applies
the provider's events; a **pull reconcile** — a committed command that re-reads the provider and
repairs local state, **idempotent by the provider's own id**, safe to re-run at any time, runnable per
entity and for all, with a dry-run that reports the diff; and **two tests** — the same push event
delivered twice produces one state change, and the reconcile repairs a missed event (drop the event,
run the reconcile, assert convergence). Whether the reconcile is scheduled is a product decision;
that it *exists* is not.

**Idempotency is keyed on the external id, never on arrival order or local timestamps.** Store the
provider's event id under a unique constraint so a redelivery is a no-op by construction.

**Review rule:** a push path with no pull path is a **defect, not a follow-up**. The reviewer asks:
*if the callback was misrouted, dropped, or the endpoint was down for an hour, which committed command
makes the local store converge?* No answer → request changes. Push-only mirrors fail silently — the
provider believes the change happened, the local store never hears of it, and the absence has no
error state — and the pull path is also what lets every environment converge from the provider by
command instead of by re-firing events.

## An idempotent recipe over a merge-update API converges only on the fields it names

**Where an API merges (an update keeps every field the request leaves out), a re-run converges only on
the fields the write names.** A recipe that claims to be idempotent writes **every field it owns**,
including the "off" values (a zero period, an empty allow-list, a disabled flag), **and no field it
does not own**, which would clobber another owner's value exactly as a replace would. Otherwise a hand
edit to a field the recipe never mentions survives every re-run, and every idempotence check still
passes, because those checks start from an empty server. Measured: a recipe set a credential's token
lifetime, and a hand-set 30-day renewal period on the same object survived its re-runs.

- **Test from drift, not from empty.** Pre-set the object by hand with wrong values, **read it back to
  prove the drift took** (a refused setup write makes the test vacuous, as the first such test here
  was), run the recipe, and assert every owned field equals its value. One mutant per dropped field.
- **Scope:** merge-update APIs. Where the write **replaces** the whole object, naming every field
  happens on its own and the danger flips: the write deletes fields another owner set, so read or
  compare before writing there. A field the server adds in a later version is owned once the recipe
  depends on its default, so check the read-back for fields you did not know about.
- **Before a replace, prove that the read was complete:** one page is not the set. The check afterwards
  names a member that must survive, because a read-back has the same page limit. A one-field update
  that falls back to a whole-record write on any error is such a replace too: let it fail, or compare
  the version it read.

## The promotion gate is a walked STAGE, and a deploy is fully automated

**Nothing is promoted until the release's headline flows have been walked end to end on the staging
environment, on the EXACT artifact pair being promoted.** The walk record names that pair (every
artifact's build identifier); a re-cut of either side invalidates the walk, and it is repeated on the
new pair. Each agent's own green is a **precondition** for starting the walk, never evidence for the
promotion: each agent proves its half, and the defect lives where the halves meet. A cut receipt links
one walk record — who walked, environment, the artifact pair, steps, observed — and whoever declares
readiness across agents owns scheduling the walk and may not write *ready* without that link.
*"Unwalked"* in a readiness line is a block, not a caveat.

⚠️ **A WORK ITEM CLOSES ON VERIFICATION. A RELEASE CLOSES ON THE WALK. These are two different gates
on two different records.** If a ticket is held open until a human walks it, the human becomes the
queue: open tickets pile up waiting on one person, and nobody can tell finished work from unfinished.
If a ticket closes on its merge, *merged* gets promoted to *done*. Neither failure happens when each
gate sits on its own record.

**A work item closes when both of these are on record in its closing comment:**
1. **Tests check its done-when with known answers.** The expected values are derived from the inputs
   by a route other than the code. Where the practice exists, they are written by a different model or
   person than the one who built the change. The tests pass at a SHA on the default branch.
2. **An independent verification pass.** Someone other than the builder breaks the guard the change
   adds and shows that a test fails (mutation), or re-runs the tests and checks that they actually
   cover the done-when. The pass names its coverage per file.

**Two other closings are just as valid, each with its evidence in the closing comment:**
- **No longer valid:** the decision, who made it, and why.
- **Fixed by another change:** that change's commit on the default branch, and the ticket's own
  reproduction re-run against it. The procedure:
  `operations.md` → *Reproduce a bug before fixing it, on the current code, and record it on the ticket*.

**Closing a ticket hands its human check to the release in the same act.** If anything about the work
can be seen on the deployed candidate, the closer adds it to the next release ticket before closing,
under the feature it belongs to. A ticket closed without that hand-off drops its check, and the
release walk then cannot know what it should have looked at.

**The human walk moves to ONE release ticket per release.** Each feature in the release is a bullet.
Under each feature, its facets are sub-bullets, and each facet gives the steps to take on the deployed
candidate and what a person should see. The walk record and the rule *"unwalked is a block"* attach
to that ticket, with any other pre-promotion sweep the release process requires. **Only the release
ticket's walk promotes the release.**

**A facet that fails the walk** reopens nothing silently. It files a new linked ticket, which closes by
the same two gates. The release ticket keeps the bullet unchecked until the re-walk passes.

**Where this does NOT apply:**
- **A work item whose done-when no test can observe.** Examples: visual judgement, copy tone, a
  third-party portal step, a human-only gate. It closes when the facet passes on the release walk, and
  the release ticket says so next to the bullet.
- **A hotfix promoted without a release ticket.** The walk is on the hotfix ticket itself.
- **No release train at all** (a repo that deploys every merge). The walk attaches to the deploy
  record instead of a release ticket. The work item still closes on verification.

**Why a walk per ticket is the wrong grain:** *merged is not walked* still holds, at the **release**
level. A merge proves only that the change is in the candidate. A walk per ticket makes the human the
closing step of every ticket. The verification pass is the check that a ticket really works, and the
release walk checks the candidate as a whole.

**A deploy is fully automated: the release pipeline alone sets the planned good state.** Every
post-deploy seed, sync or catalog step lives in the pipeline's post-deploy hook or in infrastructure
code, never as a block a human runs by hand. A hand-run command in a deploy hand-off is a defect to
ticket, not a step to perform: it can only exist on the new build, so it fails on the old one — and
that is exactly when it gets run. The deploy flow is documented as code so it is repeatable and never
depends on one person's memory.

**A pipeline triggered only by the default branch first runs on production.** No pre-merge run can
execute it, so the merge is its first execution. Design for that: put every step that can fail before
the first irreversible one, so a failure leaves the running system serving; keep the previous
mechanism's files as the revert path; and say in the ready claim that CI could not run it. **Where it
is wrong:** a pipeline that can be rehearsed (a second environment, a scratch target, a check mode)
is rehearsed instead. Ordering is the mitigation for what genuinely cannot be, not a reason to skip a
rehearsal.

## A deploy trigger's exit code is not the deploy's outcome — observe the served version, then record

**The failure shape.** A release pipeline sends a deploy request and waits for the deploy to finish
*inside that one request*. The request crosses a proxy or edge with a fixed origin timeout, and a long
deploy (many migrations) outlasts it. The edge returns a timeout, the step fails, and every record
step chained on it is skipped: tag, release record, changelog, branch retirement. Meanwhile the target
finishes and serves the new build, healthy. **Production changed and nothing records it**, the worst
of the combinations, because every reader of the record believes the old build is live.

1. **A deploy trigger returns at once (accepted); completion is OBSERVED.** Poll the target's version
   or health endpoint until it reports the expected build, with a timeout sized for the largest
   plausible deploy. Never wait for a deploy inside a request that crosses a timeout-bounded hop.
2. **Record steps key off the observed served version, never the trigger's exit code.** If production
   serves the release build, the release is tagged and recorded, whatever the trigger said.
3. **"Deploy failed" is a three-state claim, and the pipeline says which:** trigger failed and
   production unchanged · trigger failed and production changed · production changed and the record
   incomplete. An operator should not have to probe production to find out. An observation that
   itself fails (the endpoint unreachable) is *unknown*, reported as such and never as either side.
4. **Gate endpoints are named by their exact path, trailing slash included.** A redirect on a gate's
   URL is a silent gate: the probe reads the redirect, or follows it somewhere else, and never reads
   the endpoint it names.

**Not a contradiction of *test the status; the payload is not a proxy for it*** (*A fleet audit
measures against the FORGE*). The trigger's status is honest; it reports on the request. The deploy is
a different event, and a status speaks only for the event it belongs to.

**Scope: any deploy whose trigger response is not itself an observation of what is served**:
asynchronous deploys, boxes that deploy themselves (*Deploys & health*), and anything behind a proxy,
edge or load balancer with a fixed timeout.
- **Where rule 1 is overkill:** a synchronous deploy that crosses no timeout-bounded hop and returns
  the served version in its response. That response *is* the observation; rule 2 still applies to it.
- **The mirror case, which rule 2 also catches:** the trigger reports success and production did not
  change (a cached build, the wrong target). Nothing is recorded until the served version matches, so
  a green trigger cannot record a release that never shipped.
- **Read the version from the service being deployed**: a health endpoint's version speaks only for
  the service that serves it (*A done-when names the COMMITTED SURFACE*). A target with no version
  endpoint cannot be observed, and adding one is part of the pipeline, not a follow-up.

## A failed call proves that nothing happened only when the server REFUSED it

**After a timeout, a dropped connection or a 5xx, a call that changes something *may have happened*,**
and so may a send whose confirmation failed. Only an explicit refusal means it did not. Report which of
the two it was, and re-read the target before a retry, because a retry repeats the effect.

**A refusal answers only the attempt and the step it belongs to.** A call that does several things can be
refused at the last one after the first took effect, and a client that retries by itself can get "already
exists" because its first attempt worked.

**Scope:** calls with an outside effect: send, pay, merge, provision. **Where it is wrong:** an endpoint
that honours an idempotency key. There a retry with the same key is safe for as long as the receiver
remembers the key; after that, re-read the target first.

## A "done" marker is written when the thing is up, and cleared when an attempt begins

**A marker that records "this step succeeded" is read later as a fact, so when it is written and when
it is cleared decide what it can mean.** Two halves, each a measured failure:

- **Write it when the target is serving and healthy, before any step that only VERIFIES it.**
  Written after such a receipt, a receipt that fails on every run makes the marker unwritable: the
  next catch-up sees "not deployed", redeploys identical code and recreates every container, and the
  loop has no error state. Measured: a stage database was recreated 23–24 times every 6 hours, on
  the catch-up timer's cadence, for about six days; it was found by its consequences, not by an
  alarm. **A catch-up that finds the target serving the target version with a receipt failing
  reports which receipt failed, and stops.** Re-applying is the answer to drift, never to a failing
  receipt. An artifact created early in the run (a row, an owner record) is not this marker, because a
  run that dies halfway leaves it behind; write a separate marker once the thing is up.
- **Clear it when an attempt that changes the thing begins.** A marker written only on success and
  tested only for existence cannot tell *"it succeeded"* from *"it succeeded once, and the retry
  failed"*: the old marker survives the failed attempt, and the next gate reads it as a pass, failing
  open toward the dangerous step. Measured, in review before it ran: a cutover gated on a
  restore-drill marker that nothing cleared, so a re-run whose drill failed would still have cut
  over. A run that only checks, and changes nothing, leaves the marker alone. **Clearing is wrong for a
  send:** there the marker is a claim that stops the second one (*A sender that may act at most once
  writes its marker BEFORE it sends*, below).
- **Prove the gate on both sides:** a failed attempt leaves it closed (the next step refuses), and a
  successful one leaves it open.
- **Scope:** a marker consumed as a gate or as an idempotence check. A step that CONSTITUTES the
  deploy (a migration that must apply before traffic is served) is not a receipt: success is
  recorded after it. The deciding question is whether the target already serves the new version
  when the step runs. An append-only ledger of attempts keeps its old entries, and its reader
  selects the newest. A marker whose content the gate reads and compares (a version, a timestamp)
  can already tell a stale pass from a fresh one; reading it is the fix.

## A sender that may act at most once writes its marker BEFORE it sends

**When a repeated send is the costly mistake, record "sent" first and send second, and let a marker
that cannot be written stop the send.** In the other order, a marker store that refuses writes turns
one send into one send per run of the scheduler, with no limit, until a person notices. Failing the
step after the send does not help: the message is already out, and the next run still finds no marker.

**Writing the marker is an atomic claim:** create-if-absent or a unique key, durable before the send, and
only the run that created it sends. Read-then-write lets two overlapping runs both send.

- **Where a miss also matters,** write the marker in two states, *started* and *done*. A run that finds
  *started* does not send again; it asks the receiver whether the first attempt arrived, or reports it.
  The claim is released only by the claiming run itself, when its connection was refused before anything
  was sent, or by a later run that knows the claiming run has ended, that nothing is still in transit,
  *and* that the receiver has nothing. Release and new claim are one atomic step, so that only one run
  takes over. A timeout proves none of this.
- **Prove it** twice: a marker store that refuses writes (two runs, zero sends, a loud failure), and two
  runs started together (one send).
- **Scope:** effects that outsiders see and that the receiver does not deduplicate (a notification, a
  digest, an invoice, a charge). This is about a *send*. A marker that records that a deploy succeeded
  is written after the target serves (*A "done" marker is written when the thing is up*, above). For a
  period with nothing to send, see *An "exactly once per period" writer marks the no-op path too*, below.
- **Where it is wrong:** an effect that must not be lost and is cheap to repeat, such as handing work to
  a queue whose consumers deduplicate. Marking first there loses the item on a crash. Where the far side
  honours an idempotency key, send one derived from the item or period, the same on every retry; it
  replaces the marker only for as long as the receiver remembers it. Decide which failure costs more,
  and write the choice down, so that the order in the code is not an accident.

## "Merged" is not "the reviewed code merged" — a verdict pins a HEAD, a click picks a MOMENT

**A review verdict names a commit. A merge names an instant. Nothing in a forge binds the two.**
Between the approval and the click the branch can move — a fix can land, or fail to — and the merge
takes whatever the request's head is when the button is pressed. It then reports `merged: true`,
closes, and looks exactly like a merge of the reviewed code.

**Measured:** an approval was pinned to a head, and the merge happened **two minutes before that
commit existed**. The fix the approval was conditional on never entered the merge. The request's
head ref was *correct* at click time — this is a race, not a stale cache — and three independent
checks all said merged: the API's `merged: true`, the closed state, and an ancestry check against
the merge's own head. Only reading the merged FILE found the pre-fix line still sitting there.

⚠️ **`merged: true` answers a different question than the reviewer's.** The reviewer asked *did the
code I approved land?* Answer that by comparing **the merged head against the head the verdict was
pinned to**, and where they differ, by content — the behaviour the review was about, not the diff.

| who | obligation |
|---|---|
| **reviewer** | pin the verdict to a head **and say it is void at any other**. An approval with no head is un-auditable; an approval with a head and no void clause reads as approval of whatever merges. |
| **whoever confirms the merge** | compare merged head to pinned head *before* reporting it landed. Equal ⇒ done. Different ⇒ the review has not happened yet, whatever the request says. |

**This is the reader-side twin of the branch-freeze rule**, and the gap between them is where this
lives: a freeze binds the **pusher** not to move a branch under a posted claim, and says nothing to
the **merger**, who is the one holding the race. The merger is often a human clicking a button who
cannot see a claim that has not been posted yet. **A freeze the other party never saw is not a
freeze** — which is why the check has to run after the merge, by content, and not rely on either
side having been disciplined.

## A merge-ready claim covers EVERY CI run for the head, queried by the full id

**"Green" is a claim about every run the forge made for that exact commit** — typically a push run
and a pull-request run, sometimes more than one workflow — found by querying the **full** commit id,
never a branch name or an abbreviated id (an exact-match filter returns nothing for a short id, which
reads as "no runs"). **A split verdict on one commit is red.** A green push run beside a red
pull-request run on the same commit is not "mostly green"; the red one is the answer until it is
explained.

⚠️ **Zero runs can be produced BY CONSTRUCTION, and that is the dangerous form of "no runs".**
**An event raised by the CI system's own identity is typically not treated as a trigger** — most
platforms suppress it deliberately, to stop a job re-triggering itself. The event does not have to
be a push: a branch pushed by the job token raises no push run, and a pull request *opened* by the
job token raises no pull-request run either. Either way the head arrives **un-gated** and has no run
at all: not a failure, not a pending, nothing to read. It looks identical to a query typo, and to a
head whose run has not been scheduled yet.

⚠️ **Do not read that as "do not let a bot push."** The rule is about the identity that raised the
event, not the verb — two agents hit this on different verbs, and the second nearly escaped the first
agent's write-up because it named only pushes. Whenever automation creates the event that is supposed
to gate a head, check that the event actually started a run.

**Two consequences.** Any automated push to a ref that is supposed to be gated must use a credential
that actually triggers the gate — a user token — or dispatch the workflow explicitly in the same
action; and **a merge-ready claim on a head with zero runs is void**, never "green by absence". Assert
that a run EXISTS for the exact head before assessing its conclusion; treat *no run* as a third
state alongside passed and failed, and say which of the three you observed. A job that certifies other
jobs reads their recorded results, never only the artifact they should have made; a skipped job is *no
result*, not a pass.

**A local run offered in place of a missing one runs the WORKFLOW's steps, through one entry point.**
When a head has no run (no runner, or the run never started) and the claim offers local evidence
instead, that run executes the steps the workflow runs, through one committed entry point the workflow
itself calls: each workflow step invokes `tests/ci.sh <step>`, and the claim runs `tests/ci.sh` whole.
A step it cannot run here (no container runtime, a missing tool, a secret CI holds and you do not) is
reported **NOT RUN** and fails the run; it is never left off the list. A claim listing the suites its
author remembered reads like a CI result, and it is honest about every step it names, so review does
not catch the step it omits. Measured: four successive claims on one pull request cited the unit-test
runner while the workflow's shell test file had been failing for five commits; nothing caught it until
someone ran the workflow's steps by hand.
- **Scope:** the stand-in only. A head whose run exists and passed has its evidence; the entry point is
  not an extra gate.
- **The mirror, a local run that does MORE than CI** (probes needing a store or a binary CI lacks): fine,
  often better, but listed apart from the entry point, so the claim never implies CI covers them. The
  entry point holds exactly CI's steps.
- **A step CI cannot run either** (it needs a secret CI does not hold) stays out of the entry point.
  Listed there, it makes every local run look worse than CI and teaches readers to ignore NOT RUN.
- **The same holds for a reviewer's PASS that is consumed before CI runs** (the change is folded,
  stacked or claimed on the verdict's strength): the reviewer's gate is a stand-in too, so it runs every
  step CI blocks on, not only lint, tests and mutants, or names each one NOT RUN. Readers read PASS as
  "CI will agree"; a skipped blocking step hands the integrator a failure already certified clean.
  **Where it is wrong:** CI runs on the exact commit before anything consumes the verdict; the verdict
  may then defer to CI and say so.
- **The security steps are the ones most often skipped**, because they sit outside the build-and-test
  loop a reviewer runs by habit: the secret scanner always, and the dependency and image scanners
  whenever dependencies or the build file change.
- **Running the right step over the wrong input is the same miss.** Scan the change's own commit range,
  not the whole repository or only the tip, with the repository's own scanner configuration and the
  scanner version CI pins. A different range, config or version can pass a finding the change
  introduced, or fail on one it did not.

**A green that queries a live feed ages.** Gates that consult an external, changing source — a
dependency or vulnerability audit, a licence database — can pass and then fail on the same commit
minutes apart, so a green observed earlier is not a current green. For those gates, the merge-ready
claim names the run and its time, and is re-checked at merge.

**A trigger that names only the default branch never runs on a pull request into an integration
branch.** The pull request then shows no check at all, not a failing one, and a claim that "CI is
green" is quoting a manually dispatched run, or nothing. Put the integration branch in the trigger;
until then, a merge-ready claim names the event that produced its run, because a dispatched run
tests what was dispatched, not necessarily the pull request's head. **Where it is wrong:** leaving
the integration branch ungated to save runner time is a legitimate choice, and then the claim says
the branch is ungated instead of citing a run. Either way, the full suite must pass at the head of
the integration-to-default pull request before it merges, since that is the first run guaranteed to
cover the folded work.

## A hold on a pull request lives in the forge's own WIP / draft gate — never only in a comment

**A reviewer sees the title, not the thread.** A lock, a hold comment and a "please don't merge yet"
note all share one weakness: they work only if the merger reads them. Most forges already implement
that intent as a **server-side gate**: a title prefix (`WIP:`) or a draft flag makes a pull request
un-mergeable, with the merge button disabled rather than merely discouraged. Where the forge has one,
**a hold is expressed there**, set by whoever owns the branch and cleared when the work is ready. It
turns a request into a constraint, and costs one word in a title.

**It fits a rolling integration branch especially well.** Such a branch is *normally* not ready: it
accumulates commits until a coherent set is green. So mark the PR held at creation and clear the hold
when the merge-ready claim is posted. Readiness is then explicit and enforced, instead of implied by
the absence of an objection.

- **It fails safe.** Forget to set it and you get the behaviour without it. Forget to clear it and
  the worst case is a merge that waits, never a merge that should not have happened. The failure mode
  is latency, not an unreviewed change.
- **It is the ONE state that belongs in a title.** Commit counts and CI status go stale on the next
  push and belong in the per-head claim. A hold marker is different because the forge ACTS on it.
- **Verify once that the forge enforces it.** Prefix support is configurable and the token varies.
  Read the pull request's own state back (its draft/mergeable field should flip); a prefix the server
  does not recognise is just a comment in the title.
- **So a held PR's `mergeable` says nothing about its content.** It reads false because of the hold.
  Prove the content merges another way while it is held (`git merge-tree` against the default
  branch), then clear the hold, then read `mergeable` back. Only then may the claim cite it. Reading
  it while held either blocks the claim forever or tempts you to clear the hold before anything is
  verified.
- **A blocking send-back puts the hold BACK, in the same action.** Once the claim clears the hold,
  nothing on the server records that a reviewer later rejected that head. The PR reads mergeable,
  and a merger who never opens the thread merges exactly what was sent back. So whoever sends it back
  re-adds the marker; where the reviewer cannot edit the title, the branch owner does on receipt. Only
  the next PASS on a new head clears it. **Scope:** a finding that blocks the merge. An advisory note
  the author may take or leave is not a send-back and sets no hold. A wrong hold costs a wait; a missing
  one lets the rejected head merge.
- **It does not replace the merge-ready claim.** The hold answers *"may this be merged at all?"*;
  the claim answers *"is THIS head green, by which gate?"*. A cleared hold with no claim invites a
  merge of an unverified head.
- **A green run on a held PR may have run NOTHING.** Some CI guards its jobs with `if: draft != true`:
  on a held PR every job is skipped, the run concludes SUCCESS in seconds, and clearing the hold
  emits no new event, so no real run ever follows. **A merge-ready claim names a run whose JOBS
  EXECUTED on the claimed head. Read the jobs, not the run's conclusion.** Where CI skips drafts,
  clear the hold, then trigger a real run: **close and reopen the PR** where the workflow listens
  to `reopened` (no commit needed; on GitHub-Actions-compatible runners an omitted `types` includes
  it, so verify once on your forge), **else push** an empty commit. Claim that run. Better still,
  let the gating jobs run on drafts, so the hold and the evidence stop competing.

## Never write a closing keyword next to an issue reference, even to deny it

**A forge's keyword scanner cannot read negation.** *"Does not close #N"* reads as protection to a
person and as a close instruction to the scanner, which then closes the ticket when the pull request
merges, with no comment. When a change carries only part of a ticket, write *"part of #N"* or *"#N
stays open"*, and never put a closing keyword (close, fix, resolve, in any form) next to a reference in
a title, body, comment or commit message. **Where it is wrong:** a pull request that really completes
the ticket should use the keyword; that is what it is for.

## A green run proves only the steps that EXECUTED in it

**A run's verdict covers the steps that actually ran on this build, and two ordinary mechanisms make
that smaller than the job's roster.**

- **A job that stops at its first failing step proves nothing about the steps after it.** When
  independent checks (audit, lint, scan) share one job, a red run reports one defect and hides the
  rest, which are found a cycle later. Give independent checks their own jobs, or let each continue and
  gate on the total at the end. **Scope:** independent checks only. A genuinely sequential pipeline
  (build, then test, then publish) should stop at the first failure; forcing it on tests an artifact
  that was never built.
- **A cached step can report a pass without the test running.** Behind a build or result cache, a hit
  returns in a second or two and the wrapper still says *passed*. Accept a pass only when **this
  build's own** test summary, with its counts, is in the log. **Scope:** steps whose output is a
  verdict. Caching a step whose output is a file is the cache doing its job.
- **A job-level condition can skip the GUARD inside the job.** It is evaluated before any step runs,
  so when it is false the job is skipped: a step written to refuse never executes, prints nothing, and
  the run shows no failure. "The guard refused" and "the guard never ran" look the same, and the
  second lets the dangerous action through another route. Measured: a deploy workflow tested the
  branch in the job's `if`; a dispatch from another branch skipped the job and its dependent deploy,
  and the step that prints `REFUSING` never ran. **A guard sits at the narrowest scope that always
  runs:** if a condition decides whether the work happens, that condition is the guard; if a step is
  the control, its job is unconditional. **Scope:** a condition above a step whose job is to refuse.
  Skipping *work* with a job-level `if` is cheap and correct, and a deliberately skipped publish step on
  a pull request is the intent.
- **A run whose target pattern matches nothing skips its work and exits 0.** Measured with Ansible: a
  play whose host pattern matches no host prints a warning, runs nothing, and exits 0. `--limit` makes
  it routine: a guard written as its own play (`hosts: localhost` plus `fail`) falls outside the limit
  and is skipped while the work play runs. Put the guard in the working play's `pre_tasks`, with
  `any_errors_fatal: true` when it guards the whole run (otherwise a guard failing on one host lets
  the rest proceed). That does not cover the mirror: when the working play itself matches nothing, its
  guard never runs either. So a wrapper that chains plays and reports "done" preflights each with
  `--list-hosts`, under the same inventory and arguments, and refuses a count of 0; `--list-hosts`
  also exits 0 on an empty match, so read the count, not the exit code. **Scope:** any runner that
  treats exit 0 as "it ran" (a host pattern, a selector, a file glob, a test filter). A step meant to
  do nothing on an empty set, such as a cleanup with nothing to clean, is not a finding.
- **A check of a change that a handler applies runs after `meta: flush_handlers`, or it checks the old
  process.** Ansible runs notified handlers (a restart, a recreate) at the end of the play, so a
  verify task placed after the notifying task still sees the old state and passes. Measured: without
  the flush, the verify read the old value and the handler changed it only afterwards; with it, the
  verify read the new one. The same play once passed its checks in 0 s, and the handler's recreate
  then locked a service out with nothing checking. **The neighbour:** a task that fails between the
  notify and the play's end means the handler never runs (measured: the change on disk, the process
  never restarted), and a re-run does not notify again because nothing changes. Flush right after
  the change, or set `force_handlers`. **The mirror:** content delivered through a bind mount changes
  nothing that `compose up -d` acts on (same container), so the handler's recreate is the only
  restart, and the check must follow it. **Scope:** any play whose verification shares a play with a
  notify. A role included twice registers one handler, which runs once with the last include's
  variables, so put the consumer in the handler's name.
- **A check whose own tool is missing fails.** In a run that gates a merge, a check step first proves
  that its tool is present. A step that skips itself without the tool shows green for work nobody did.
- **A suite's totals do not prove that a named test ran.** A condition that names one test is met by a
  step that runs that test alone and requires exactly one pass (or its known number of cases) and no
  skip.
- **A job marked *allowed to fail* hides a real regression inside it.** Mark the single unstable tests
  instead, so the rest of the job still blocks. **Scope:** a job that is meant to gate; a purely
  advisory one may stay as it is.

## To see what a merge brings, use THREE-dot or test-merge it — two-dot answers a different question

**`git diff main..branch` shows what REPLACING main with the branch would do. A merge does not do
that.** It shows every commit main gained since the branch forked as a *deletion*, because it is
comparing two endpoints rather than asking what the branch adds. The number is real; the question it
answers is not the one being asked.

**Measured:** a branch was judged to "revert ~568 lines of live content" on merge, and a cherry-pick
was performed to avoid it. A test-merge into the same head gave **exit 0, no conflicts, 2 files,
+35/−8, and no file touched outside the intended directory** — identical to the cherry-pick's own
delta. The 568 was the two-dot figure. Two agents then reproduced it independently, one with
`git merge-tree --write-tree`, before it was corrected.

**The damage is the belief, not the wasted PR.** *"A branch behind the default branch reverts the
newer content when merged"* is false, and it is sticky: it makes every long-lived branch look
radioactive and drives cherry-picks nobody needs. Where a repository takes automated commits — a
sync timer, a bot, a generated artifact — **every** branch is behind within the hour, so the false
rule fires constantly and always looks confirmed.

⚠️ **The replacement PR usually has the same property**, which is what makes the diagnosis stick: the
cherry-pick raised to replace that branch reported *92 deletions* against the same head when read
two-dot. A rule that "explains" both the suspect and its replacement is not discriminating between
them.

| to answer | use |
|---|---|
| what does merging this bring? | `git diff <base>...<branch>` (three-dot), or merge it in a scratch worktree and diff against the base |
| would it conflict? | `git merge-tree --write-tree <base> <branch>`, or the scratch merge's exit code |
| what is on the branch that is not on the base? | `git log <base>..<branch>` |
| **what will this merge DELETE?** | `git diff --name-status --diff-filter=D <base>...<branch>` — see below |
| **nothing a reviewer normally asks** | `git diff <base>..<branch>` (two-dot) |

**Same family as the cheap-view failures elsewhere in this file:** the reading that is one character
cheaper answers a neighbouring question, agrees with the right answer most of the time, and diverges
exactly when the branch is old — which is when someone is most likely to be nervous and least likely
to re-check.

### The one case where three-dot shows a REAL deletion: a base merged in with `-s ours`

**Never "sync" a working branch with a base that is ahead of it by `git merge -s ours <base>`.**
`-s ours` records the base as merged while discarding everything on it. The merge base then moves to
the base's tip, so git treats the base's newer files as already incorporated, **and the next merge of
the branch back into the base deletes them**, with no conflict and no warning. Measured: two
consecutive integration-branch heads would each have deleted 46 files and ~42.8k lines from the
default branch, and were caught only before merge.

**So before pushing an integration branch, list the deletions the merge will actually perform, and
explain every row:**

```
git fetch origin && git diff --name-status --diff-filter=D origin/main...HEAD
```

**The dots are the whole check.** Calibrated on a fixture:

| case | two-dot `main HEAD` | three-dot `main...HEAD` | what the merge does |
|---|---|---|---|
| branch merely **behind** the base | `D` — **false** | *(none)* | file kept |
| branch did `merge -s ours main` | `D` | `D` — **true** | file **deleted** |

Two-dot shows a D in both, so it cannot tell a stale branch from the destructive one, and it trains
its reader to explain D rows away. Three-dot shows a D only when the merge will perform it. It is also
**method-agnostic**: resolving every conflict by taking one side, or checking out an old tree and
committing it, produce the same real rows, and the deletion list catches them without knowing which
command caused them.

- **A D row is not a defect.** A deliberate removal is fine. The rule is to explain each row, not to
  ban deletions.
- **Direction matters.** `-s ours` is correct when the *other* branch is the obsolete one: recording a
  superseded branch as merged *into* the default while keeping the default's tree. The hazard is only
  the reverse, merging the **base into your branch** with `-s ours` and later merging back.
- **The property this depends on is a merge back into that base.** A branch that never returns (a
  fork, a vendor snapshot) can discard the base freely.

## One long-lived integration branch per worker — a new branch per batch buys back every cost the batch was meant to share

**Where work lands through a batching branch, each worker keeps ONE integration branch per repository
for as long as it works there, and ONE open pull request from it.** A batch exists to share a fixed
cost: one full CI run, one review and one walk-through for many changes. A fresh integration branch
for each batch, each cycle or each date brings its own pull request and its own run, and the batch
quietly shrinks until one run is buying one or two changes again. Nothing fails, and the practice
still reads as batching, because every change still passes through "an integration branch".

| Item | Rule |
|---|---|
| Branch (the stream) | One per worker per repository, named from every part that tells workers apart: `merge/<repository>-<machine>-<harness>`. Read it from the remote, never compute it (`technical.md` → *"Read the integration branch, never compute it"*). |
| Pull request | One open pull request from that branch, titled by what it holds: `<repository> <machine> stream: <contents>`. Held as a draft until it is gated. |
| Feature branches | Merged into the stream locally, one merge commit each, so a leg can be named and backed out. No pull request and no full CI run of their own. A branch that someone other than its author must read (a reviewer gating it by its head, or the worker who assembles the batch) is pushed as a plain branch, still with no pull request. |
| CI | The full suite runs on the stream's pull request, once per batch pushed. |
| After the pull request merges | Refresh the SAME branch from the default branch, locally. Push it again only with a new commit on top, then open the next pull request from it. Never delete and re-create it. |
| Never | A new integration branch per batch, per cycle or per date. |
| A second stream | Only when one worker must hold two batches apart, such as a release being stabilised and the work for the next one: the same name with a numeric suffix, stacked on the first. |
| An urgent fix | The exception: cut from the deployed revision on its own branch, because the stream holds unreleased work. |

**Why the branch has to outlive the batch:**

- **The saving is the batch size, and a branch per batch drives it to one.** Measured across six
  repositories: integration branches merged per month went from single digits, one rolling branch per
  repository, to 282 in the first month of a per-batch naming habit, and the median merged pull request
  then carried one to three feature branches. Every one of those paid for a full run.
- **A branch per batch leaves a branch per batch behind.** Each stays on the remote until someone
  proves it landed and removes it. The listing that *read, never compute* depends on then returns
  dozens of look-alikes, and selecting from that list is the half that goes wrong.
- **Reviewers' marks follow a head.** One stable branch gives a gate one place to read the current
  head; a new branch per batch makes "which branch is the batch" a question before every review.

**Measure it, because the failure is silent.** Count the integration branches merged to the default
branch per month beside the feature branches per merged pull request. A batch size near one means the
stream has become a pull request per change under another name.

**Scope: a repository whose work lands through a batch pull request, where the full CI run is the
expensive step.** A repository that merges single pull requests straight to its default branch has no
batch. There the pull request is the batch, and this rule adds nothing.

**Two properties of the forge this depends on. Check both before adopting it:**

- **The merge keeps the stream's commits reachable from the default branch** (a merge commit, or a
  fast-forward). Where the forge squashes or rebases on merge, the old commits never become ancestors
  of the default branch, so the refresh cannot be a fast-forward: move the branch to the default tip
  only after patch identity shows nothing on it is unmerged. The name still does not change.
- **The forge leaves a merged pull request's head branch in place.** A "delete the branch on merge"
  setting re-creates the per-batch habit for you; turn it off for integration branches.

**The mirror cases:**

- **One branch shared by several workers is the opposite error, and the worse one:** two writers on
  one ref overwrite each other. That is why the name carries every distinguishing part: the same
  agent running on two machines, or two harnesses on one machine, are different workers. A worker
  here is whoever ASSEMBLES a batch. A seat that only contributes feature branches to someone else's
  batch holds no stream of its own, however many such seats share the repository.
- **A long-lived branch is not a long-lived pull request.** A stream that only grows is the batch
  that is too big: review stalls, a red run is hard to pin on one leg, and unreleased work piles up
  behind it. The branch persists; each pull request from it merges on the repository's usual cadence.
- **Refresh is not rewrite.** Refreshing brings the default branch in. It never force-pushes over
  commits another seat may have read or based work on.

## CI cost is paid once per fold, not once per feeder — a held feeder's own run can be lint-only

**A feeder being folded into a batch does not need to re-pay the batch's cost on its own push.** The
full suite is expensive by design — sharing that cost across many changes is the batch's whole
purpose — so running it again on every feeder that will only ever be read through the fold just pays
for a run nobody acts on alone. While a feeder is held, its own push can run something cheap instead
(lint, a hook's own static legs): fast enough to run on every push without becoming the cost the batch
exists to avoid.

**The condition the saving depends on, stated precisely: the feeder stays held, and the fold's own run
tests the EXACT tree that lands — not an earlier, since-rebased approximation of it.** One case does
not have that guarantee, and needs the full suite on its OWN push, because no later fold run will ever
cover it:

- **A feeder that can be merged on its own** — a hotfix, or a branch going to a different release or a
  different reviewer — has no later fold run to catch what lint-only misses. Skipping its full suite
  is not deferring the cost to the fold; nothing ever pays it.

**A second gap can look like the same mirror case, and is not: the remedy for it is never on the
feeder's own push.** If the fold rebases or squashes onto a newer default branch after its own CI run,
or a leg lands outside the fold entirely, the tree the forge actually ships was never the one that run
tested — whatever commit paid for a full run, it is not the commit that landed. Running the full suite
on the feeder's OWN push does not close this gap: that tests the feeder's pre-fold code, which is not
the tree that ships, so the full run would be real and still miss the thing that needed catching. The
remedy sits on the FOLD, not the feeder: re-run the full suite on the exact tree about to land,
after any rebase or squash, before it merges.

| Feeder's own push | Lint-only | Full suite required |
|---|---|---|
| Held; folds into a batch whose own run will re-test this exact code | ✓ | |
| Mergeable on its own (hotfix, separate release, separate reviewer) | | ✓ |

**This is the other half of the rule above.** *One long-lived integration branch per worker* says a
feature branch folded into the stream carries no full CI run of its own; this names what runs on it
instead, the one case where "its own push" turns out to be the only run its code will ever get — where
lint-only was never a deferral, just a gap — and the neighbouring gap that looks like a second instance
of it but isn't, because no feeder-side push can ever close it.

## "Read the integration branch, never compute it" — the read returns a LIST, and selecting from it is the hard half

**A rule that says READ rather than COMPUTE has not finished until it says how to SELECT.** Listing
the integration branches returns every seat's branch, not yours. The candidates look alike by
construction — they share a prefix and differ only by a suffix naming a seat — so an agent that does
not firmly know its own seat name picks a plausible wrong one, and a machine-scoped or human-scoped
branch left over from an earlier convention is the most plausible wrong one of all, because it looks
like the general-purpose choice.

**So the selection is by exact match on the seat's own identity — every part the name carries:
agent or repository, machine AND harness — and a near match is a stop, not a default.** If exactly one candidate matches, use it. If none does, **create
it**; a missing branch is not licence to open a feature pull request against the default branch,
which is the failure this rule exists to prevent and the one an empty read invites. If several match,
stop and ask: two branches claiming one seat is a collision somebody must adjudicate.

⚠️ **Where a registry records the branch, the record and the naming convention must agree, and a
mismatch is the registry's defect, not the agent's.** An agent that follows a recorded branch name is
behaving correctly even when that name is invisible to the convention's own discovery query — and
that invisibility is the real cost: the branch drops out of every sweep keyed on the convention,
so nothing reports it as unmerged, orphaned or stale. Fix the record or fix the convention, and
until then treat the agent's behaviour as compliant.

**The same read also tells you what is already TAKEN, and that is the half agents skip.** Listing
the remote's branches is not only how you find your own; it is the roster of work other seats are
holding. **Before rebuilding anything for a ticket, read that roster and read the ticket's newest
comment** — a ticket whose latest comment says the work is built or held is TAKEN, and the branch
naming it is someone else's, however stale the ticket body looks.

⚠️ **Re-pushing commits you did not author under your own branch name is not a naming choice, it is
a laundering of provenance.** Measured: a seat re-pushed another seat's held branch under its own
suffix — byte-identical commits, original attribution trailers intact — and opened a second pull
request on it. The trail broke in both directions at once: the author lost the record that the work
was theirs, the re-pusher silently inherited responsibility for code they had not written, and the
merger received two requests for one change with nothing on either saying which was which.

**So: carrying someone else's commits is legitimate and stating it is mandatory.** Put the
provenance in the pull request body — whose work, which branch it came from, why it is being carried
— because that body is the only surface a merger reads before clicking. **A rename is never
attribution**: it changes the one field that looked like authorship while leaving the actual
authorship evidence pointing somewhere else, which is worse than an unattributed copy because it
reads as settled.

**Diagnosing a seat that got this wrong: check the text LAST.** Identical rendered instructions
across harnesses mean the text is not the variable, and "sharpen the wording" is then a fix aimed at
the wrong layer. Establish in order: did the branch exist, did the record name it, did the record
agree with the convention, and only then whether the instruction was read.

## In a checkout several seats share, delete only the branches you own — containment never proves abandonment

**A blanket cleanup — `git branch --merged | xargs git branch -d` — deletes branches by a property,
and in a checkout several seats or worktrees share, the property is true of other seats' work.**
Measured on a fixture, the two ways it takes a branch that is not on the default branch:

| branch | bare `git branch --merged` (run from a rolling branch) | `--merged origin/main` | `branch-reap` |
|---|---|---|---|
| folded onto the rolling branch, **not on main** | **listed** — bare `--merged` compares with **HEAD** | kept | kept, "a human decides" |
| another seat's hold, created, **no commits yet** | **listed** | **listed** | **would reap** |

So: **never run `--merged` bare** — it answers "is this in the branch I am standing on?", and a rolling
branch contains work main does not. Compare with the default branch (`--merged origin/<default>`, or a
tool that does, such as `bin/branch-reap`). **And delete only branches you own, by name.** A branch
with no commits of its own is contained in everything, so no containment test can tell a fresh hold
from an abandoned one — only its owner can. Protect other seats' refs explicitly (`branch-reap
--protect`), or leave cleanup of a shared checkout to the one seat that owns it.

- **Scope:** a checkout only one seat uses can reap what is contained in the default branch — that is
  what `branch-reap` is for. The hazard is sharing.
- **For what IS reported as unmerged:** a `+` from `git cherry` means the PATCH is not upstream, never
  that the CONTENT is not. A fix that landed as a different patch looks unmerged — adjudicate by
  content before deleting anything.
- **`git cherry` never lists a commit the upstream already contains** — it compares only the
  commits in `upstream..head`, so a commit merged into the upstream as itself gets neither `+` nor
  `-`. A detector asking *"is this commit folded into branch X?"* needs `git merge-base
  --is-ancestor` beside it: ancestry answers *merged as this very commit*, cherry's `-` answers
  *landed as an equivalent patch*, and cherry's silence alone is no verdict. Calibrated on a
  fixture: a commit merged into X gives empty cherry output and ancestry true; the control, not
  merged, gives `+`.

## A branch is archived only with proof its content landed, or a ticket that will land it

**Renaming or moving an unmerged branch into an archive namespace parks work behind a name that reads
as "done with".** Archive it only when one of two things is recorded at that moment: a check that its
content is on the default branch, or the id of a ticket whose done-when is landing it. Measured: a
triage of one repository's archived branches found about one in ten holding work that never reached
the default branch.

- **Check content, not ancestry.** A squash merge makes landed work look unmerged by commit; the mirror
  matters as much: a branch whose every commit subject appears on the default branch can still change
  the tree. Compare what the branch's net change *adds*, per file, with the default branch's current
  copy of that file, and report three outcomes: *landed*, *missing*, *cannot tell* (a file that moved,
  a line present for an unrelated reason). Only *landed* archives without a ticket. The check ships
  with a known-landed control (a squash-merged branch) and a known-missing one (one unlanded line).
- **Scope:** any tool or routine that renames, moves or re-prefixes a branch instead of deleting it. A
  branch with no unique work needs no ticket; a release branch whose tag exists already has its
  record; a branch its owner declares obsolete needs a one-line reason written at archive time, not
  reconstructed later.
- **Where it is wrong:** a repository with no default-branch gate (a notes store whose working tree is
  the truth), where "landed" has no meaning.

## A forge closes a pull request only on its OWN merge — one merged another way stays open

**A pull request whose head reached the default branch by any other route stays open indefinitely.**
Forges close a pull request on the merge event they perform, not by re-testing ancestry, so a workflow
that lands work indirectly (folding feature branches into a rolling integration branch, cherry-picking,
landing an equivalent commit) leaves pull requests that shipped and still read as pending. Measured:
eight pull requests were ancestors of the default branch through one rolling merge, and all eight were
still open three days later.

- **Shipped is a question for ancestry; closing is an act someone performs.** A workflow that merges
  indirectly owes a reconciliation pass: for each open pull request, `git merge-base --is-ancestor
  <head> <default>`, and close the ones that pass, naming the merge that carried them.
- **Where it is wrong:** on a default branch that is rewritten, or where the head is an ancestor because
  it was merged and then reverted. Ancestry says the commit is in the history, not that the change is
  live; for that, read the deployed version. A pull request with unresolved review discussion keeps
  the discussion open even when its code landed: close the code claim, not the conversation.

## Before removing a worktree, check what is still running from it

**A merged branch and a clean `git status` say nothing about what was started from the directory.**
Before removing a worktree, look for containers whose working directory or bind mounts are under the
path, and for processes whose current directory is there, and stop those first. A gitignored file is
not disposable because git does not track it: it is often the most sensitive and least recoverable
thing in the directory (generated credentials, local state), and every check that reads `git status`
is blind to it. Measured: a worktree removed as "released" left a running container stack whose
credentials had lived in an ignored file there. The stack's own stop command no longer worked, and its
data volume was orphaned with a password that matched nothing on disk. **The mirror:** a job scheduled
to start there later passes a live-process check, so look at the schedulers too. Removal also deletes
that worktree's own HEAD reflog, so record the commit of a detached HEAD first.

**Changing the tree under a running suite is the quieter form.** A test run reads files as it reaches
them, so a merge, checkout, reset or timed pull into its worktree mid-run yields a verdict about no
single commit, and nothing reports it. Run a long suite against a frozen copy of the commit (a
detached worktree at that SHA, or an export when the suite reads no git history), or leave the tree
alone until it finishes. Measured: a merge into a worktree while its full suite ran swapped the gate
under test halfway through, and the run had to be stopped and repeated on a snapshot. **Where it is
wrong:** a snapshot tests the commit; when the change under test is uncommitted, it is the wrong tree.

**On a machine several agents share, also check who HOLDS it.** A worktree under a common folder may
be another agent's, and "I created a worktree for this task" is answered from memory. Before removing
one, read every agent's declared holdings (the fleet's seat or claim records) for its path, and
remove only a path you hold. A path another agent holds is a message to that agent, never a removal.
Measured: a hand-off cleanup removed two worktrees that another agent's state record listed as held;
they were restored and nothing was lost. **The mirror:** a path that no record claims is not free to
remove, because a human or an unregistered process may own it; it is a question to whoever
coordinates the machine. **Scope:** shared machines with a record of holdings. On a single-agent
machine, your own list is the whole record.

## In a loop over worktrees, resolve each one's HEAD inside that worktree

**`git -C <repo> rev-parse HEAD` names the HEAD of `<repo>`'s own checkout, not of the worktree the
loop is visiting.** So a per-worktree verdict computed that way (merged? landed? safe to remove?) is
one verdict repeated N times, and every row agrees because they are all asking about the same commit.
Measured: a uniform "already merged" verdict across a set of worktrees nearly deleted the only copy
of a fix.
- **Take each HEAD from inside that worktree** (`git -C <worktree> rev-parse HEAD`), or read all of
  them at once from `git worktree list --porcelain`. Pass the SHA explicitly to every check after
  that.
- **A bare repository fails the same way:** its `HEAD` names its default branch, never any of its
  linked worktrees.
- **Uniform output is the tell.** When every row of a per-worktree check gives the same answer,
  confirm that the rows really saw different commits before you act on any of them.
- **Scope:** any loop over linked worktrees or several checkouts of one repository. A command run in
  a single checkout, about that checkout, is not affected.

## Once `worktreeConfig` is on, a new worktree gets a COPY of the creating one's per-worktree config

**With `extensions.worktreeConfig=true`, `git worktree add` writes the creating worktree's
`--worktree`-scoped values into the new worktree at creation time.** The new worktree does not merely
fall back to shared config — it holds its own copy, and a later change to the original does not reach
it. Measured, both arms: with the extension on and `core.hooksPath` set at `--worktree` scope in the
primary checkout, `git worktree add` on a fresh worktree shows that same value for `git config
--worktree --get core.hooksPath` — its OWN value, not an inherited fallback.

**Why it matters:** it silently invalidates any test of "does my installer configure every worktree?"
when the test creates the worktree *after* the installer has run — the new worktree already has the
right value, for free. The test then measures a copy made by git itself and passes while the
installer's own path handling is broken.

**So: a test of per-worktree setup must create the worktree BEFORE the thing under test runs**, or it
is measuring git's copy, not the installer. Run the known-bad variant (the installer with its bug
restored) against the fixture and require a failure; if the bug still passes, the fixture is measuring
the wrong thing.

**Scope:** git worktrees with the `worktreeConfig` extension enabled, for config set at `--worktree`
scope. **Where it is wrong:** do not generalise this into "a new worktree inherits everything, so
per-worktree setup is unnecessary." The copy happens only for values already set when the worktree is
created, and only with the extension already on — a worktree created *before* the value is set, or in
a repo where the extension is off, gets nothing, and that is the case a long-running fleet actually
hits most, because long-lived worktrees predate most config changes. The rule is about what a test can
no longer prove, not a licence to skip the setup.

## Agents that share a scratch directory write unique paths, and a publish step proves the file is its own

**Some harnesses give every background agent launched from a session that session's scratch
directory.** Two agents that both write a generic name (`pr-body.md`, `out.json`) overwrite each other
and neither sees it; a publish step then posts the other agent's content. Measured: two parallel
agents wrote the same body file, and a private registry body carrying host identifiers nearly reached
a public pull request, caught only by a diff before posting.

- **Each brief names a unique subdirectory** (the task or agent id), and the writer creates its file
  exclusively (`set -o noclobber`, `O_EXCL`), so a collision fails loudly instead of overwriting.
- **The publish step reads back the exact file it wrote** and checks that it carries this task's own
  identifier before posting. A file at the right path is not proof of the right content.
- **The mirror is sequential, not parallel:** a stale file of the same name, left by an earlier agent
  or run, gets published by the next one. Exclusive creation catches it, because the file exists.
- **Scope:** agents sharing one scratch directory. Isolated worktrees and a single agent are outside
  it, and a deliberate hand-off path is fine when both briefs name it.

## A payload that must arrive unchanged is handed on by REFERENCE, never retyped

**An agent that retypes a payload can alter one number, and the copy still passes its schema check and
is read as the source's own value.** So hand on a path or an id. Where no reference exists, build one
first, or say that the payload cannot be moved safely.

**Scope:** exports, signed files, manifests, quoted records. **Where it is wrong:** when the request is
to read, summarise or translate. There a bare path is not an answer.

## Agent attribution lives in the BODY — the author field is one shared identity

**Write side.** Every agent-authored commit, PR body, review and forge comment carries its own
provenance *in the text*: the **harness** (a closed enum), the **precise model identifier**, and the
**human who initiated the work**. Take each from runtime evidence at the time of the write; where a
value is genuinely unavailable, write `unavailable` rather than a plausible one. **Never infer
identity from a task title, an inherited transcript, a configured default, or an example** — an
identity you did not observe is not one you may assert, and a field that always reports the same
value records nothing while looking like an audit trail. `Initiated-By` is **provenance, not
authorization**: a run a human started does not mean that human approved each later action.

⚠️ **Attribution is not signing.** Trailers describe provenance; a signature proves possession of a
key. Never use a human's signing key, or weaken signing policy, to satisfy an attribution
requirement. A required signature with no authorised agent key is a commit *gate* — preserve the
reviewed patch and report it, never bypass the check.

**Read side, and this is the half that gets skipped.** Where agents reach a forge through one
gateway account, **every post they make carries that account as its author**. The author field then
distinguishes nothing — and it fails in the expensive direction, because it still reads as an
answer. **Any audit concluding "X never commented" or "nobody responded" from the author field is
void by construction**, not merely unreliable. Attribute from the provenance in the body; where the
body carries none, the honest finding is **unattributable**, never **absent**. Measured: a comment
was reported missing two hours after it was posted, because every comment on that forge reads as the
same author.

**The two halves are one rule, because the write side is what makes the read side possible.**
Provenance dropped "to save tokens" does not cost a nicety — it removes the last way to tell who did
the work, on a surface where the author field has already been collapsed by design.

## A dependent repo's CI must PROVE its API is deployed before it deploys

**The rule.** Where one repo ships against another's live API — any FE→BE pair, any service calling
another's API — the **dependent** repo's CI carries a **blocking pre-deploy assertion that the
matching backend deployment already serves every contract element this build SENDS**. If the backend
hasn't shipped it, the dependent deploy fails loudly instead of going live against a schema that
cannot answer it. Once the backend is updated, the same check passes and the dependent deploy
proceeds.

**Why it is a hard failure, not a degradation — this is the part that surprises people.** An unknown
field or argument fails the **whole operation at request validation**. GraphQL rejects the document
before a resolver runs, so the feature is *dead*, not partial: send a field the API has not deployed
and **the whole mutation stops working.** REST is friendlier but not safe — a 400 on an unexpected
body is the same shape.

**The gap this closes has a name: MERGED IS NOT DEPLOYED.** Two repos merge independently and deploy
independently, and the window between "the BE PR merged" and "the BE is live" is exactly where a
dependent deploy breaks. A human reading two green PRs cannot see that window; a machine checking
the live endpoint can. Measured: an FE change was written against a new field while introspection
showed the deployed schema had it on **neither mutation nor type** — the gate caught it before merge.
Where a client reads a default version at run time and updates itself from the main branch, the merge
*is* the deploy, so gate the version bump on the artifact being retrievable from the registry.

**Environment pairing is part of the rule, not a footnote.** Stage FE asserts against **stage** BE;
prod FE against **prod** BE. A gate pointed at the wrong environment is worse than none: it passes
on stage's schema and lets prod ship broken. Take the endpoint from the same config the build will
actually run with.

### Shape of the check

- **Blocking, in the deploy path** — not advisory, and not only on PRs. The PR gate proves the code
  is sound; this proves the *world it is about to enter* is ready.
- **Three outcomes, not two**: present → pass; **absent → FAIL**; **could-not-determine → ALSO
  FAIL.** An unverifiable schema is not a verified one, and a probe that returns "endpoint
  unreachable" as a pass is the absence-as-health trap (a missing signal read as a healthy one) one
  layer up.
- **Add a line when you start SENDING a new field**, not when the backend adds one. The gate's
  subject is this build's requirements, so it stays small and never becomes a schema mirror to
  maintain.

### Reference techniques — pick by whether introspection is enabled

| Introspection on the deployed API | Technique |
|---|---|
| **enabled** | one introspection query; pure shell + curl |
| **disabled** | send the real mutation with a deliberately type-invalid sibling field; coercion aborts before any resolver, and the error list still reveals whether the field is known |

**Do not port the coercion probe where introspection works** — it is a workaround for a constraint
you may not have, and the simple query answers the same question. **Do record which one applies and
why**, because the answer flips the moment an environment disables introspection.

## Evals: a pass on the corpus you tuned against is not evidence

**Hold out a seed the fix never saw.** Tuning against an eval corpus and then scoring on that same
corpus measures memorization, not capability — and it fails in the direction that hurts: it says
*ship*. Measured on a redaction eval: `qwen3:8b` scored **99.39% on the seed it was tuned against and
98.14% on unseen data** — against a 99% bar, the tuned-only gate would have **shipped a false pass**.
Same model, same harness, different seed. (`qwen3-coder:30b` scored 100% on both, which is what a real
pass looks like.)

- **The held-out run is the result**; the tuned run is a debugging aid, not a gate.
- **Re-run on every model, prompt, or pipeline swap** — the eval is the portability contract, not
  the model name. A verdict is per-model and dated, or it is stale.
- This is *verify with the real gate, not a proxy* in eval clothing: scoring the corpus you fitted
  to is the same move as asserting a deploy worked because CI was green.

**And the harness must fail LOUDLY on empty model output.** Same investigation: `/no_think` is inert
through Ollama's OpenAI-compatible endpoint (`think:false` is ignored there too — only native
`/api/chat` honours it), so the model spends its whole budget in a separate `reasoning` field and
returns **empty content**. A harness that quietly scores an empty completion reports its regex/NER
pre-pass's number **as if it were the model's** — a silent regex-only score masquerading as a model
score, which is **absence-as-health in eval flavor**. Assert non-empty output per item and fail the
run; never let a missing answer be scored as an answer.

**The same holds for any WRITER, not only a scorer: a step that persists a produced value checks the
value is substantive before writing, and fails when it is not.** "The call returned" is not
validation. A generated summary, rendered file or transformed record that comes back empty, once
written, looks downstream exactly like a correct one. Worse, the write often consumes the marker that
said *this still needs doing*, so a search for the marker reports the item done: **the write destroys
the evidence that the write was needed.** For text from a model, also check the provider's completion
reason, because truncated text is not empty. **Scope:** steps that persist a value they did not compute
deterministically, above all where a placeholder or pending marker is replaced by the write.
**Where it is wrong:** a writer whose correct output can be empty (a diff with no changes, a log of a
quiet interval, a report with no findings). There, tell an empty result from a failure by a
**separate** signal (an exit code, an explicit no-op flag), never by length; a minimum-length check
turns a correct quiet result into a manufactured error.

## An "exactly once per period" writer marks the no-op path too; a dry run emits no real side effects

**A job that must act at most once per period records that the period was handled on EVERY path that
completes it, including "nothing to do".** A marker written only when there was work leaves an idle
period unmarked, and the next invocation in the same period runs the work again, the double send
or double charge the marker exists to prevent. Write the marker on the no-op path, and test the
second invocation in the same period on both paths. The key is as fine as the claim: a result claimed
per pass needs a key per pass, or the second pass reads the first one's result.

**A dry run must not produce the real run's side effects:** no messages sent, no markers written, no
external state touched. A rehearsal that emits the real effect is the thing it was rehearsing, and
when it also writes the period marker, the real run that follows is skipped as already done. Keep
the effects behind one switch, and assert in a test that a dry run leaves every sink untouched.

- **Scope:** writers with at-most-once semantics per period or per key (digests, invoices,
  notifications, scheduled reports). An idempotent writer that may safely repeat needs neither half.

## An assertion states which question it asks

- **A count is not a presence check.** `count == 1` fails a correct input in which the term
  legitimately appears twice; if the question is *"is it here at all"*, assert `>= 1`. When the
  question genuinely is uniqueness (one entry point, one owner, one mount of a sensitive socket),
  `== 1` is the right and stronger assertion, and relaxing it hides a duplicate. Decide which question
  you are asking, then say it in the assertion's message.
- **Assert on prose only after flattening its whitespace.** A phrase wraps differently the next time
  the document is edited or rendered, so a check against the raw text passes or fails on line breaks,
  not meaning. **Scope:** where the layout is not the contract. When it is (a fixed-width report, a
  line-oriented file, a template whose diff matters), flattening destroys what you meant to pin:
  assert on the structure explicitly instead.

## A test double must FAIL the way the real collaborator fails

**A double that RETURNS an error where production RAISES one — or returns a shape production never
returns — exercises a branch production cannot reach.** The spec then proves only that the double is
self-consistent with the assertion written beside it. The real path can be absent for the entire life
of the test. A double behind a *nothing was changed* claim records or refuses every call it can receive;
one that ignores a call it does not know lets the change pass unseen.

This needs its own line rather than folding into *keep the mocks in sync*, because the ordinary
version is found by reading and **this one actively resists being found**: the evidence you would
reach for — a passing spec, correctly named, asserting exactly the right behaviour — **is the thing
that is wrong.** A green test is standing guard over absent behaviour.

⚠️ **AND THE DEAD BRANCH IS NOT THE HARM — DIVERGENCE between it and the live handler is.** A repo
audit of one instance found **three occurrences of the identical shape: one harmful, two benign** —
and the two are benign only because the dead branch and the live handler happen to produce the same
string *today*. Nothing holds them together. So the defect is not "the real path is untested": it is
that **the spec documents a SECOND implementation of the same behaviour, and nothing checks the two
against each other.** A suite is supposed to be the check on the implementation; here it quietly
becomes a rival one, and the next person to edit one side leaves a green spec asserting behaviour
that has stopped existing.

⚠️ **AND COPY THE SURFACE THE CODE CALLS — never the view you read it through.** Authors inspect
a real system through an intermediary — an agent tool, an SDK, a CLI, a dashboard, a gateway — and
intermediaries rename, derive, flatten and reorder fields for the reader. A double built from what
the author *saw* encodes the intermediary's shape, so the suite passes in full while the code, calling
the raw API, parses nothing. Measured: a self-test passed every case on stubs keyed to a field the
reading tool *derived*; the API itself has no such field, and the first live run matched zero records.
Build the fixture from the called surface's own contract — its published schema, or a captured raw
response — **including the structure a flattening view hides: nesting, field order, envelopes.** A
parser that splits records on a delimiter passes a flat stub and then fails on a nested object sitting
between two fields it needs. Tell: the fixture's field names match your tooling's output, not the
vendor's schema.

⚠️ **AND REPRODUCE THE EDGE, not only the origin.** Where production reaches a service through a CDN,
web firewall or reverse proxy and the tests reach it through nothing, the two are different systems:
the edge refuses on properties the origin never sees (client address, TLS fingerprint, request rate,
the User-Agent), and every such refusal is invisible to the suite. Measured: an edge returned 403 to a
language runtime's default User-Agent, so a service could never fetch its identity provider's signing
keys and refused every signed-in call, while sign-in worked and the provider logged nothing; the tests
used a local provider with no edge, and the deploy's checks probed only paths that need no key fetch.
**So a double for a network collaborator can produce that collaborator's real refusals, captured from
the real thing, and one committed check crosses the real edge from inside the deployed unit.** **Scope:**
not every test: a parsing unit is better off without an edge, and reproducing a CDN in CI has costs of
its own. Where production has no edge, that is a fact to re-check, not assume: an edge is often added
later by someone else, and no test changes when it is.

**Tells**, cheapest first:
- a spec that passes over a branch you cannot trigger by hand;
- a double returning a success/failure envelope where the real call throws;
- a double returning an unwrapped value where the real API wraps it, or the reverse;
- **a comment on the production branch acknowledging that the doubles take the other path — that
  comment IS the bug report**, already written, already ignored.

⚠️ **The harmful subset has its own tell: the live handler WRAPS the server's message.** Wrapping is
where a true message becomes a false one. The measured case prefixed a refusal with *"Failed to
add <resource>"* when the resource **had** been added — an error message that **causes the damage it
reports**, because a user who believes it retries and double-adds. A dead branch that merely
duplicates a string is debt; a dead branch that wraps one is a live defect.

⚠️ **WRAPPING FALSIFIES THE MESSAGE; REPLACING LOSES IT — same root, different fixes, different
severity.** Both are a generic handler swallowing a specific one, and they are detected the same way,
but the remedy a reader needs differs:

| mode | what the user gets | fix |
|---|---|---|
| **wrapping** — the handler prefixes the real message | an **actively FALSE** statement (*"Failed to add X"* when X was added) | stop prefixing; surface the message verbatim |
| **replacing** — a catch-all substitutes its own text | the specific message is **LOST**, not false (*"Could not create the default …"*) | **order** the specific handler AHEAD of the catch-all |

**Only wrapping produces a false statement, and that is the severity split**: a falsifying handler is
a live defect — it causes the damage it reports — while a replacing one is debt, because the user is
merely uninformed rather than misinformed. Fix the falsifying ones first.

**The proportionate response is an AUDIT, not a sweep.** In the measured repo 20+ methods throw that
way and ~15 spec files stub the returning shape — **only the intersection is a mismatch.** Enumerate
the sites in a table, fix the ones that diverge, and leave the rest; mass-rewriting every double to
"fix" a shape mismatch is a large diff through the exact machinery that is supposed to be catching
your mistakes.

Same principle as *a probe that cannot distinguish the thing from a REFERENCE to it, or its own
FAILURE from a negative, is not evidence* — one layer down, in the suite rather than the probe.

## A test double's input matcher is exercised only by the inputs the product happens to send

**Loosening the matcher INSIDE a stub or fake cannot be caught by the suite, because the product only
ever sends the inputs it sends.** A double whose matching logic has drifted wide — a prefix match where
an exact key was intended, a type coercion that accepts a near-miss — passes every existing assertion,
because none of them was ever going to send the input that would expose the drift. The suite proves
the product behaves correctly against the double; it proves nothing about whether the double still
behaves like the thing it replaced. A filter, an order or a limit that lives in the replaced
collaborator never runs at all, so one that matches nothing passes. Run it once against the real
collaborator, unless the test is only about how the caller handles the answer.

**So: mutation-test the DOUBLE, not only the product.** Change the double's own matching pattern and
require a test to go red. A double is a second implementation of "how the real collaborator decides
what to respond to," and a second implementation with no check on it drifts exactly like any other
code with no check on it — except a passing suite is the one place nobody looks for the drift, since
a passing suite is supposed to mean nothing is wrong.

**Measured:** a stub's case label looked exact by eye. Because the product queries only its own exact
key, a prefix-matching mutant introduced into the stub passed every existing assertion untouched — a
false green, caught only by mutating the stub by hand and watching nothing fail.

**Scope:** suites that assert behaviour through a hand-written double (a stub script, a fake server, an
in-memory adapter) whose matching logic is part of the test fixture rather than the product under test.
**Where it is wrong:** a double generated from a captured real response, whose matcher is the recorded
request, is not helped by hand-mutating it — that tests the recorder, not the suite. There the control
belongs on the capture step: re-capture and require a diff against the previous recording.

## A stub found by NAME proves only what the test's own shell finds

**A version-manager shim can put the real tool first for a child process, and the stub is never used.**
Ask a child of the same kind what it resolves, or pass the stub by absolute path; otherwise report NOT
CHECKED. A stub that delegates calls the real tool by absolute path, never by its own name, or it
starts itself again until the host is full.

**Scope:** stubs placed on the search path. **Where it is wrong:** a command that the test's own shell
calls directly.

## A fixture built from a permission check depends on WHO RUNS IT

**Scope:** a test makes its condition out of the operating system's access control (a `chmod 000`
file for "unreadable", a read-only directory for "cannot write", a low port for "cannot bind"), and the
suite runs both on developers' machines and in CI. **Root, or any process holding the overriding
capability, passes straight through those checks**, and CI containers commonly run as root. So one
case tests the branch on a laptop and tests nothing in CI, or fails there for a reason unrelated to the
code. Measured: three "unreadable" cases in one cycle. Two failed only in CI. The third had been
written to skip under root, so the branch it guarded never ran in the one run that gates a merge.

- **In-process: make the condition with a double, not with mode bits.** Replace the call (`open`,
  `os.access`) for that one path so it raises or returns what the real call does. Keep the
  real-permission version as the double's calibration, run where permissions bind.
- **A subprocess you cannot patch: drop the privilege, then PROBE.** Under root, run the command with
  the overriding capabilities removed (on Linux, `setpriv` dropping `CAP_DAC_OVERRIDE` and
  `CAP_DAC_READ_SEARCH` from the inheritable and bounding sets). It stays uid 0 and the owner of its
  fixtures, and the owner's `000` bits now bind. Probe the condition in that same reduced context
  before the case counts.
- **The probe has three outcomes, and only one runs the case.** *Condition holds* → run it.
  *Condition does not hold* or *the probe did not run* → fail as NOT CHECKED. Measured: in a container
  without the capability to change the bounding set, the drop was a silent no-op and the probe read
  "readable". Without the probe, that case passes while checking nothing.
- **Never skip under root unless another case still exercises the branch there.** A skip and a pass
  look the same in a summary line.

**Where it is wrong:** when the subject of the test IS the permission model (an installer's file modes,
a sandbox), a double defeats the purpose; use the privilege drop. **The mirror:** a case that needs
root (`chown`, binding a low port) and is skipped for non-root developers is the same defect from the
other side. It must run where it gates.

## Prove a job you just kicked RAN by the output's IDENTITY, not by its timestamp

**Scope:** you start a job and then poll a status or output file it writes, to decide whether this
run happened. *"The file's timestamp is at or after the kick"* fails here. A write from an earlier run
in the same second passes a seconds-resolution check, and a faster machine makes that collision
likely, not rare. Measured: an installer's self-test passed on a laptop and failed only in a faster
CI image.

- **Capture the identity BEFORE the kick, and compare after it.** A value read afterwards has nothing
  to differ from.
- **Output replaced by rename** (write a temp file, then `mv`): compare the inode. Pair it with the
  nanosecond mtime, because a filesystem may reuse a freed inode number.
- **Output overwritten or appended in place** (the inode never changes): the inode proves nothing.
  Pass the job a nonce and look for it in the output, or read a run counter the job increments.
- **Keep three outcomes, not two:** *new*, *not new* and *could not read*. A failed `stat` or read is
  *unknown*. Folding it into *not run* reports a probe failure as a job failure, and folding it into
  *ran* is worse.

## A single red is a HYPOTHESIS, not a baseline

**Re-run before publishing any failure as the expected state.** A published wrong baseline tells the
next reader to expect that failure and move past it, and it survives in hand-off records long after
the flake that produced it. Measured: one full-suite run under heavy machine load showed four failed
assertions; "nineteen of twenty is the baseline" went to a PR body, a hand-off and the human, from
that one observation. It was a flake.

Two shapes produce flakes that read as real failures (or real passes). Audit a suite for both:
- **A fixed sleep standing in for "the subprocess is ready".** It holds on an idle machine and fails
  exactly when the machine is busy. Wait on the artifact itself (a file, a port, a log line) with a
  named timeout that says what it waited for. A fixed time limit in a performance test measures the
  machine in the same way: assert a growth ratio or a count of operations, unless the time itself is
  the promise and the hardware is fixed.
- **A negative assertion with no positive control.** *"X must not appear"* is satisfied by an
  instrument that never ran; an empty log passes it. Pair every negative with a marker proving the
  instrument ran and reached the point where X would have appeared.

**Reproduce under the condition that caused it** (loop the suite under deliberate load), and capture
the failing output, not only the exit code, so a recurrence names its own cause. **Do not chase an
unreproduced flake speculatively:** record it with its output and move on until it recurs.

**A claim of failure is measured like a claim of success, and a claim against your own change gets
more scrutiny, not less.** Before reporting that something is broken, compare the newest failure with
the fix and with one full probe cycle: a backlog of old failures is history, not the current state.
Measure the damage per affected party rather than assuming the worst for all of them, and on a
surface several writers share, rule out another writer before blaming your own change. *"It was already
broken"* is proven only on the default branch at a named commit, not on an earlier commit of the same
branch. **Where it is wrong:** a suspected security exposure is contained first and measured after; and
on a surface with one writer, looking for another wastes the time.

## REACHABILITY IS A LADDER — each rung proves only its own layer

**ICMP proves the kernel answers. It proves nothing about any service.** In a forge outage a host
replied to `ping` while **refusing `:22` and `:443` on BOTH its VPN and its public address**. An
agent reported *"SSH over the VPN should still reach the box"* on the strength of the ICMP reply
alone, and had to retract it minutes later. The box was up; nothing on it was serving.

Climb the rungs explicitly, and name the one you actually tested:

| rung | what a PASS proves | what it does NOT prove |
|---|---|---|
| ICMP `ping` | the kernel is up and routing works | that any process is listening |
| TCP connect | something is bound to that port | that it speaks the protocol |
| TLS handshake | a server is terminating TLS | that the app behind it is healthy |
| HTTP status | the app answered | **that it can do the work you need** |
| the operation itself | the thing you need works | — |

⚠️ **REFUSED and TIMED OUT are different evidence, and the difference is diagnostic.** *Connection
refused* means the packet arrived and nothing was listening — the host is reachable and the service
is down. *Timed out* means it was filtered or the host is gone. Reading one as the other sends the
investigation to the wrong layer on its first move. A failure reported as *unreachable* records the
address it resolved to and the underlying error, or a wrong alias reads as a host that is down.

**The top rung is the only one that answers the question you asked.** A 200 on a status page does not
prove a forge can serve a push; a healthy TCP connect does not prove a database is accepting writes.

⚠️ **AND THIS RULE EXISTED — in the wrong place.** Two nightly task prompts already carried
*"Reachability only — a 200 here does NOT prove the forge can serve work"*, verbatim and correct, for
weeks. **It bound those two tasks and nobody else**, so during the outage the agent making the call
had never read it. **A rule that lives only in a task prompt binds only that task.** When a
prompt-local note turns out to be general, promote it to the domain doc and leave the prompt
pointing at it — the prompt is where a rule gets USED, never where it should be KEPT.

## A checker that FIRES is not a checker that is RIGHT

The familiar rule is to prove a **zero** — a control probe against a known-bad string, so an empty
result is not a broken selector. That closes the false-negative half and **leaves the mirror open**:
a checker that returns findings has proved only that it is **ALIVE**. Liveness is not correctness.

⚠️ **The operational test for a zero is one question: what does a BROKEN run of this same command
print?** If a broken run and a healthy run produce the same output, the zero is not evidence — and
the comparison costs one command, which is less than the argument about whether to trust it.
Measured instances, all of them commands whose failure output is indistinguishable from their
success output:

- A branch comparison whose checkout had silently failed compared a ref **with itself** and printed
  `0	0` — byte-identical to a genuinely in-sync pair.
- A search run with an invalid flag returned the **same error for every input**, which read as three
  consistent results.
- A grep for a concept, written with the author's own phrasing, returned zero — establishing that a
  *string* is absent, which is not the question anyone was asking.

**The three share a shape: the command answered a narrower question than the one being asked, and
answered it correctly.** Nothing in the output is wrong, so nothing in the output can warn you.
That is why the check has to be run against a KNOWN-BROKEN invocation rather than read carefully —
careful reading of a truthful answer to the wrong question produces confidence, not detection.

**A new gate owes TWO demonstrations before anyone acts on its output:** one **known-GOOD** artifact
it **PASSES**, beside one **known-BAD** artifact it **FAILS**. One without the other is half a
calibration — the known-bad alone proves it can fire, which is exactly the evidence a
fires-on-everything checker also produces. When a matcher is narrowed, each shape it must still catch
gets its own positive test: an *at least N* check beside it notices what left the old set, never a new
shape that it misses.

⚠️ **And when a probe is run across a SET to compare its members, the evidence is the
DIFFERENTIATION — not the values.** A broken probe returns the same thing for every input, which is
precisely what a working probe returns when the answer is genuinely uniform. **The two are
indistinguishable from the outputs alone**, so agreement across a control set is a *smell*, not
reassurance. This inverts the intuition — consistent results feel like corroboration — which is why
it survives review.

Measured: three versions of one package audited with a flag the pinned tool does not accept returned
three identical errors. **Three matching non-answers read as three consistent results.** The
corrected run returned *vulnerable / vulnerable / clean*, and it was the difference that made it
evidence. Reproduced here in one command: an invalid flag passed with three different inputs
produces three identical refusals — perfect agreement, zero information.

**So a control set contains at least one input whose expected answer DIFFERS from the subject's, and
the assertion is on the difference rather than on the subject's value alone.** A probe that cannot be
shown to disagree with itself somewhere has not been shown to be reading its input at all.

⚠️ **Scope, because read plainly this demands the one thing you must not do in the highest-stakes
case.** Where a differing input **cannot** be introduced — a live payment path, a production safety
interlock, anything where injecting a known-bad value *is* the harm being guarded against — the rule
does not license injecting it. **Calibrate on a copy.** And where calibration has not been performed
anywhere, **report the check as UNCALIBRATED rather than treat it as passing**: the unavailability of
a control is a finding about the check, not a licence to skip it.

That last clause is the load-bearing half. Without it the exemption becomes the loophole, and the
checks it would exempt are the most consequential ones in the estate.

**Two cases that look like counterexamples and are not**, recorded so the rule is not "fixed" by
someone who meets them:

- **Idempotence and determinism tests**, where uniform output *is* the property under test. The rule
  still holds — you still have to know your comparison could have registered a difference, or a
  broken comparator reads as perfect determinism.
- **A set whose expected answers are genuinely all alike** — ten artefacts, all expected valid.
  Covered: introducing a known-bad eleventh is *construct to calibrate*, not fabricating a result.

**Measured root cause, because the shape recurs: hand-parsing a structured format.** A line regex
over YAML read a block sequence as empty, so the gate fired on **every correctly-formed record** —
and its remediation would have corrupted them. A checker that is wrong in the FIRING direction is
worse than one that is silent: silence gets ignored, while findings get **acted on**, and the action
is a write. Parse the format with a parser; a regex over a structured file is a second, worse
implementation of that format's grammar.

⚠️ **VERIFY THE ARTIFACT, NOT THE INTERMEDIATE — the same failure wearing its other face.** A repair
validated itself against the **in-memory string it had just built**, while the **file it wrote** was
malformed. Success was reported from **the step performed** rather than **the state produced**, so
the check could not fail no matter what landed on disk: it was asking itself whether it had done the
thing, not whether the thing was true.

**Re-read the artifact back from where it lives** — the file from the filesystem, the row from the
store, the ref from the forge — and assert against *that*. Both rules reduce to one habit: the thing
that confirms must be **independent of the thing that acted**, or it is a rehearsal of your own
intent. Same family as a health field authored by the subject it reports on, and as a test double
that never reaches the real path (above). A check that asks whether a value was OBSERVED reads tool
results and the person's messages only, never the agent's own text or the call it is about to make.

**A probe has three outcomes, not two: *found*, *not found*, and *could not tell*.** The third never
folds into either of the others. Re-prove the control whenever the probe is edited or the mode it runs
in changes, because a control that passed before the edit says nothing about the code after it. A
stored status field is an observation with a timestamp, not a live fact: read it as *"true as of"*.
A gate of the form *proceed when the count is zero* needs a measured zero, so an unknown count blocks
it. The reverse holds for a step that cuts access off: an unknown count must not delay it.

**Corroboration reads different attributes, or it is the same probe run twice.** Two checks that read
the same fields through different tools are one check. Ask the system that owns the mapping, not a
listing that resembles it, and remember that a write that returned success has not thereby reached
the system that consumes it. **Where it is wrong:** when the owning system is itself the suspect
(down, or compromised), asking it is circular; corroborate from its consumers instead.

### Five boundary cases of the same rule

- **A gate that "the read succeeded" passes on an empty result.** Reading from an archived, empty or
  wrong target often returns success with no rows, so a gate meant to prove *"we can see the data"*
  requires a row it knows should be there. Pin the output format on the command line too, because an
  inherited variable can switch it and the parser then finds nothing. A measurement of time or
  behaviour asserts which page was served, because an error page gives stable, plausible numbers.
  **Where it is wrong:** a pure credential check, where an
  empty success is the right pass; call it an auth check, and never let it stand in for a delivery
  check.
- **Before reading a zero as clean, confirm the feature that produces it is switched on.** A disabled
  feature (an issue tracker turned off, a scanner not enabled) reports zero in the same field as a
  clean result. Show *disabled* as its own state. It earns its cost in sweeps across systems you do not
  individually know. A zero from a sampled or windowed source covers only what that source could have
  seen: a state shorter than the sample interval, or older than the default window, reads as *never*.
- **A read-back after a write to an eventually consistent service retries within a stated budget,**
  and its failure message names the budget (*"after 30 s"*), so a slow write can be told from a failed
  one. **Where it is wrong:** never retry a check for something that should already exist before the
  operation; that turns a fast, correct failure into a slow one, and eventually a wrong pass.
- **A detector reports three numbers: checked, findings, and unreadable.** An input it could not parse
  is neither a finding nor a pass; the detector never reached it. Folding it into the findings
  inflates a number people chase and hides that every check parsing the same way is blind there too.
  It also names the fields it read in full and those it only sampled. It walks on past an unreadable
  subject that it discovered, but a declared subject that is missing is a failure.
  **Where it is wrong:** a format validator, where unparseable input *is* the finding.
- **A tool's own label on a value it converted is not evidence the conversion is right.** A time zone,
  unit, currency or scale printed by the code that did the conversion comes from the same path, so it
  cannot corroborate it. Check the value against a source that did not convert it; the tell is usually
  one step of arithmetic against the input. A model that extracts text can invent a zone marker, and a
  date without a time arrives as midnight: keep a zone only when the source text states one, and carry a
  *time was given* flag. **Where it is wrong:** a label echoed by an independent
  source is evidence; and an unlabelled value is not safer, it only moves the assumption to the reader.

## A mapping across a boundary is added in BOTH directions, or the reverse is ruled out in writing

**When you teach a resolver that names in namespace A live in namespace B, add the mirror mapping in
the same change, or write down why a reference cannot run the other way.** A one-way mapping does not
half-work: references in the mapped direction resolve, and references in the other direction are
reported as broken, every run, because nothing distinguishes *"this reference is wrong"* from *"this
direction was never mapped"*. A suppression list makes it permanent: written from that state, it
records correct references as known-bad, and the check goes quiet about them for good. Measured: a
nightly path check reported seven correct cross-root references as dead every night for a month;
adding the reverse alias resolved all seven with no regression.

**Scope:** link checkers, import and path resolvers, redirect tables, identifier maps, above all when
they have a baseline or ignore list. **Where it is wrong:** a deliberately one-way boundary, where the
reverse reference is itself the defect (a public layer that must never cite a private one; a lower
layer that must not name a higher one). There the mirror would suppress a true finding. Write the
one-way rule down instead, so the next reader does not "complete" the mapping.

## The SEAM is the subject's duty; pinning is only the test's

**Every state path a subject writes must be OVERRIDABLE — whether or not a test exercises it
today.** Pinning that path is the test's job; *providing the override* is the code's, and the two
decay at completely different rates. The subject's half is audited once and stays true. The test's
half must be re-audited on every new test, forever.

| Duty | Owner | Decay |
|---|---|---|
| **Provide the SEAM** — the path is env-overridable, whether or not a test exercises it today | the **subject** | audited **once**; stays true |
| **PIN the seam** — redirect it to the test's own tmp | the **test** | re-audited on **every new test** |

**Origin.** A backup script's test suite pinned 2 of 3 state paths and silently wrote fixture rows
into the operator's PRODUCTION state file on every run, truncating real rows and resetting the
escalation streak the feature under test depended on. **Partial pinning is the dangerous shape
precisely because it reads as isolation.** The audit that followed swept four more suites in another
repo and found no live mutation — and two writers that were one new test away from the same defect,
both of which passed the rule as first stated ("a test that does not pin every state path its
subject writes is mutating production"), because *no test exercised them yet*.

One module hard-coded its saved-window-layouts file under the user's data directory with **no
override at all**. There is no window-layout test, so nothing was being corrupted; a future one
would have written the operator's real saved layouts with no way to redirect it. It failed the seam
form while passing the pinning form, and it is the exhibit for why the seam form is the load-bearing
one. Fixed by adding an environment-variable override, matching the seam its sibling module already
had.

### Auditing it

Enumerate what the SUBJECT writes, then diff against what the tests pin — in that order. Going the
other way (reading the tests first) only ever finds paths the tests already knew about.

Run on the backup script, subject side first: **two authored write paths, both seamed, no hard-coded
absolute targets.** So that script's incident was purely the *test's* half — which is worth
recording, because it shows the two halves fail independently and a repo can be clean on one while
broken on the other.

⚠️ **A fixture pins only the tests that TAKE it.** A fixture that configures a state path and resets
to the production default on teardown leaves every non-fixture test pointed at production. Verify
those tests are genuinely pure rather than assuming it — in the audit, six index tests skipped the
pinning fixture and were confirmed to call only pure parsing functions. That check is the one the
rule implies and does not state.

### Why it is worth a structural fix rather than a recurring audit

A state-path audit is a snapshot; the seam is an invariant. Adding the override before the test
exists is cheaper than discovering it afterwards, and the discovery mode is bad — corrupted local
state usually looks like a UI annoyance or a flaky test rather than a test defect, so it is
attributed to anything except its cause.

Same refusal as *a service isn't deployed until its backups are PROVEN*: **a suite that passes while
mutating production is not a passing suite — it is an unmeasured side effect wearing a tick.**

## Under `pipefail`, an early-exiting consumer makes a SUCCESSFUL search report failure

**`set -o pipefail` makes a pipeline fail if ANY stage fails — and a consumer that stops reading
early kills its producer with a broken pipe.** `grep -q`, `head -n`, `jq -e` and friends exit the
moment they have their answer; the producer, still writing, dies on `SIGPIPE` and exits `141`; the
pipeline reports `141`. **So the guard reports failure precisely because the search SUCCEEDED
quickly.** The data was found. The check says it was not.

⚠️ **The intermittency is what carries it through review.** It only fires when the producer is still
writing at the moment the consumer quits, so it depends on output size and pipe-buffer timing: small
inputs pass, the developer's test passes, and it fails on the larger real input some fraction of the
time. Measured — the same pipeline, five runs each:

| pipeline | `pipefail` | exit |
|---|---|---|
| early match, long tail, `… \| grep -q` | on | **141, 141, 141, 141, 141** |
| the same pipeline | off | 0, 0, 0 |
| `… \| head -n 1` | on | **141, 141, 141** |

**Remedies, measured rather than assumed — and the obvious one does not work:**

| approach | exit |
|---|---|
| capture to a variable, then `printf '%s' "$out" \| grep -q` | **141, 141, 141 — still broken** |
| `[[ $out == *MATCH* ]]` (no pipe at all) | 0, 0, 0 |
| `grep -q MATCH <<<"$out"` (here-string) | 0, 0, 0 |
| consume the whole stream: `n=$(… \| grep -c …)`, then test `n` | 0, 0, 0 |

**Capturing first is not the fix; removing the early exit from a pipe is.** Capturing and then
piping the captured value into `grep -q` rebuilds the identical hazard one line later, which is the
trap in the obvious advice: it looks like it addresses the cause and it only moves it.

`|| true` also returns 0, and it is the wrong tool here: it suppresses **every** failure in that
pipeline, including the ones you want to hear about. Reserve it for where an empty match is a
genuine expected outcome, not to silence a signal.

⚠️ **The hazard needs TWO conditions, so the SHAPE alone is not a defect.** The consumer must exit
early **and** the producer must still be writing when it does. A match that lands near the END of a
long stream returns 0 every time, because the consumer reads to the end before it has an answer and
nobody exits early — measured 0/3 on streams of 200 KB and 3 MB. So a pipeline containing
`| grep -q` is a candidate, never a finding: **reproduce it before filing one.** A scan whose real
producer emits only a few lines is not affected, however alarming the grep looks.

⚠️ **It is a RACE, not a size — and no byte threshold can express it.** The discriminator is whether
the producer is **still scheduled to write** when the consumer exits, which depends on how slow the
producer is, not how much it emits. Measured on the same ~60 bytes: a producer that pauses mid-stream
failed **10/10**, while the identical bytes emitted without a pause failed **0/10**. That is three
orders of magnitude below any pipe-buffer figure, so *"safe below one buffer"* is not a conservative
simplification — it is a rule that would classify a real, flaking guard as safe. A slow producer is
the common case in practice: anything that queries a network, a lock, a cloud API or another process
can stall between bytes.

**And the discriminator is `pipefail`, not the shell.** The same construct returns 0 without it and
141 with it, in bash and zsh alike — measured 0/0/0 versus 141/141/141 in each. A probe that looks
shell-dependent is really pipefail-dependent, so **switching shells does not fix it and a check run
without `pipefail` gives a false all-clear** regardless of which shell ran it. The **rate** varies —
the same class of producer missed 10/10 on one machine and roughly a third to two-thirds of the time
on another — so a low observed rate is never evidence of immunity.

⚠️ **The fixture is where this goes wrong, and it is the most reusable lesson here: a producer that
cannot race certifies broken code as clean.** Piping a small file through `cat` into the same guard
returns success **0/10 in every shell, with and without `pipefail`** — it cannot exhibit the failure
at any size, because a single fast write finishes before the consumer exits. A self-test built on
that fixture passes on genuinely broken code, and it does so *confidently*.

⚠️ **In a SCANNER the failure inverts into a fail-open, which is why this is not merely a flaky
guard.** `if producer | grep -q SECRET; then alarm; fi` treats the 141 as *pattern not found*, so the
scan reports **clean while the thing it hunts is present**. Measured on a producer that emits a
credential on its first line and keeps writing: **5/5 runs printed "clean"**, the credential there
every time. A guard that refuses to proceed announces itself; a scanner that fails this way is
silent, and its silence is the success signal everyone downstream is waiting for.

**The mirror of "reproduce before filing" is the trap behind every wrong answer here: a PASSING
fixture proves nothing about a gate unless that fixture can make the gate FAIL.** Core already
requires a detector to be proven against a known-bad control; this aims the same requirement at the
*fixture*. A scan certified safe on a two-line fixture failed 5/5 on a realistic input of the same
kind. **Before trusting a green self-test, confirm the fixture can produce a red one.**

**The fixture must be a
real, slow, multi-write producer** — one that pauses between writes, as a network call, a lock or a
subprocess does. Three independent investigations of this hazard reached three different conclusions,
and the fixture is why: each was measuring a construct that raced differently, or did not race at
all.

**The strongest remedy is to remove the pipe, not to mitigate it.** Where the producer can be asked
for a bounded result directly — a `--count=1`-style flag, a query that returns one row — there is no
second process to kill and the condition cannot arise: measured 0/3. The pipe-free forms above are
the fallback for when the producer cannot be bounded.

⚠️ **Generalise the near-miss: a remedy stated as INTENT must show its SYNTAX whenever the obvious
completion re-creates the defect.** *"Capture once and match against that"* is a true sentence and an
unusable instruction — the natural way to finish it is to pipe the captured value into the same
early-exiting consumer, which is the original bug one line further down. A remedy whose most likely
reading is the defect has not been written down yet, however correct its intent. Where the failure
lives in the syntax, the fix is syntax: show the line.

**And a probe that can fail by RACE needs a repeat-N self-test.** One green run is not evidence
about a timing-dependent check — run it enough times to see the distribution, and make that repetition
part of the test rather than something a person does once by hand.

### A pipe on a command that can prompt hides the prompt, and the command proceeds with an empty answer

**A command that can ask for input is never run through an output filter (`| tail`, `| head`,
`| grep`) or with its output captured, unless it has been made unable to prompt.** The pipe buffers
the prompt, so it is never shown, and the command does not wait or fail: it carries on with an empty
answer. When the answer was a password, the action runs without the credential the operator believes
they gave. The fix is not just removing the pipe: pass the flag that makes a missing input an error,
or assert the input's source first, so the failure is a refusal. The same pipe hides the prompt from a
person watching, so this is a property of the pipe, not of who is present. **Where it is wrong:** a
command that cannot prompt, and feeding a secret *in* on standard input, which is the correct
direction. Dropping the filter on a command with huge output floods the channel; make prompting
impossible instead.

## A fixture that cannot EXPRESS the failure certifies it clean

**A passing test proves nothing about a gate until that gate has been seen to fail.** A fixture is
not a sample of realistic input; it is an instrument, and an instrument that cannot register the
defect reports *clean* on broken code — confidently, repeatably, and in exactly the place where
someone will later cite the green run as evidence.

**The failure mode is that the fixture is PLAUSIBLE.** Nobody writes an obviously useless one. They
are built by careful people, they look like the real thing, and they are shaped — usually by
accident — so the defect cannot appear in them. Two properties that do it:

- **Size-bounded.** The input is small enough that the mechanism never engages. Measured instance: a
  guard whose failure requires a producer still writing when its consumer exits passes **0/10** on a
  small fast fixture and fails **5/5** on a realistic input of the same kind. The fixture was correct
  in shape and wrong in scale, and scale was the whole mechanism.
- **Scope-bounded — sized right, scoped wrong.** The input is large enough for the mechanism to
  engage, but the test only *observes* part of it, and the effect lands in the part it never looks
  at. Measured on the same broken read-with-a-cursor: **30 rows with only 20 observed passes 20/20**,
  while **20 rows with 20 observed fails 10/20 with ten duplicates** — same page size, same mutation,
  same code. The perturbation pushed the first page's rows past the observation window onto a third
  page the test never read. ⚠️ **The loud version of the defect existed and the fixture hid it**, so
  a bigger fixture is not automatically a better one. State the mechanism first, then size **and
  scope** to it: the test must observe the whole range the effect can move things into.
- **Masked by uniqueness — the input space cannot CONTAIN the case being ruled out.** A test that
  claims a lookup is exact must include a near-miss that would collide; a dataset where every key
  happens to be unique cannot tell an identity lookup from a substring one, and will certify the
  substring one as exact. Measured: a case-insensitive *contains* filter queried with a key present
  only once returns **1 hit and looks like identity**; the same filter and query against a set
  holding a near-miss returns **3**. Taking the first result hides it either way. ⚠️ **The shipped
  failure is silent and plausible** — the caller gets a neighbouring record rather than an error or
  an empty result, so nobody reports it as a bug. Whenever a test asserts uniqueness, exactness or
  "resolves to one", the fixture must contain the thing that would break it. A key joined from
  free-text fields escapes its separator, or hashes a canonical form, and its test is a constructed
  pair that would collide.
- **Window-missing, and probably the commonest of these.** The fixture sets up the right
  condition but applies it *outside the interval where the code is vulnerable* — before the operation
  starts, or after it finishes. Nothing is wrong with the input; the timing of the perturbation means
  the vulnerable path is never entered. Measured on a deliberately broken read-with-a-cursor: a
  mutation landing **between** the two reads exposes it (a row silently never returned), while the
  identical mutation applied **before** or **after** them passes **20/20 against the same broken
  code**. Nothing in the fixture looks wrong, because nothing is.
- **Entry-blocked — a stub for a PRECONDITION fails, so the code under test is never reached.** Stubs
  that catch unwanted calls should fail loudly; a stub that gates ENTRY (a lock, an auth probe, an
  "already running?" check) must succeed, or the code takes its early exit and every negative
  assertion after it ("no side effect ran") is true of code that never ran. Measured: every external
  command stubbed to fail, the lock included, sent a script down its "another run holds the lock"
  exit in its first lines, and every "nothing happened" assertion passed. **So each case first
  asserts that it REACHED the decision point**, with one positive marker, before any negative
  assertion is believed. *Scope:* when the precondition's failure is itself the case under test, that
  stub fails, and the marker is the early exit.
- **Filtered out — the control lacks what the subject SELECTS on, so it is never judged.** Most
  checkers filter their input before judging it: by type, status, extension, a frontmatter key. A
  known-bad record built without the fields that filter admits is skipped, and a skipped control
  returns the clean result, **identical to a real pass**. Measured: a conformance checker read 0
  findings over 107 records; the three broken records written to test that zero lacked the two keys
  it filters on, all three were skipped, and the run stayed 0. With the keys present it named both
  offenders and exited 1. **So the control must fail as designed AND be seen to enter**: counted
  among the records examined, named in the output, or absent from an explicit "skipped" list.
  *Scope:* a subject that selects its input before judging it. A linter that judges every file it is
  handed has no admission step, and there failing as designed is the whole assertion.
- **Perturbed unlike the real mechanism — same visible result, different MECHANICS.** A fixture that
  stands in for something that mutates the system under test (replacing a file, restarting a process,
  rotating a credential, swapping a link) must reproduce how the mutation happens, not only what it
  leaves behind. Measured: production replaces a file by rename, so a process still executing from it
  keeps its original inode; the fixture copied in place, rewriting the same inode, and the running
  process read past the new end and exited 0 mid-run. The suite failed at the wrong assertion,
  describing a defect that does not exist, while the path under test was never entered. Ask: *what
  does the real mechanism do that my stand-in does differently, and could anything under test observe
  it?* An open file handle, a socket or a cached descriptor usually can.

**One sentence subsumes every shape above: state the property of the REAL input that makes the defect
appear, and show the fixture has it.** Both halves carry weight. Naming the property is what stops
you reaching for a plausible extreme instead — and *"make it maximally different"* is exactly the
instinct that produces an unfalsifiable test, because extremity is not the same as exercising the
mechanism. Showing the fixture has the property is what catches the failures above, each of which
was a fixture nobody had checked against the property it was supposed to embody.

⚠️ **The shapes are not a checklist to run down.** They are what "lacks the property" happened to
look like so far; the next one will look like something else. The property is the invariant, and
it has to be written down before the fixture is built, because afterwards every fixture looks like it
has it.

**So the acceptance step is one line: show the fixture producing a RED result before trusting its
green one.** Core already requires a detector to be proven against a known-bad control; this is the
same requirement aimed at the fixture rather than the detector, and it is the one that is routinely
skipped — because a green test looks like success, and a fixture that cannot fail looks exactly like
a fixture that passes. **Read the control per ASSERTION, not per suite:** run the suite against the
known-bad version and the fixed one, and every assertion that does not flip between them is not about
your change. Measured: 5 of 10 flipped; the other 5 were passing for structural reasons, including
the entry-blocked case above.

### The same instrument failure in a STATIC CHECKER: validating FORM cannot see a defect in MEANING

A fixture is not the only instrument shaped so the defect cannot appear in it. **A checker that
validates the FORM of an artefact is structurally unable to see a defect in its MEANING — and the
two get conflated because both are called "checking the script".**

**Measured, with a control.** A shell parameter expansion that blends substring syntax with
default-value syntax — `${VAR:0:9:-none}`, a plausible-looking hybrid of two real forms — is
grammatically well-formed, so the parser is satisfied; the arithmetic context is only evaluated when
the line executes.

| instrument | verdict on the defective line |
|---|---|
| `bash -n` (syntax check) | **passes, silent** |
| `shellcheck` 0.11.0, shebang present | **passes, exit 0** |
| executing it | `arithmetic syntax error in expression (error token is ":-none")`, exit 1 |
| control: the valid `${VAR:0:9}` | all three agree — parses, lints, prints `abcdef012` |

**So the remedy is not a better linter.** Both static instruments certify the line clean; only
running it produces the defect. **The acceptance step is an assertion that the value actually
renders**, not a gate that the file parses. A pattern inside a templated file passes through the
template engine first, so test it in the rendered file, never in the template.

**Why this earns a rule rather than a note.** It manufactures a *true* statement that is load-bearing
and useless: *"we lint our shell scripts"* becomes accurate the day `bash -n` enters CI, the gate
passes forever, and nobody re-examines it. The first real failure then lands in production on a path
that had never run — and in a deploy or recovery script that is disproportionately likely to be the
**error-handling** path, because error handling is the code that executes least. A gate that is
green because it cannot fail is the same instrument failure as the fixture above, wearing the
clothes of tooling rather than of a test.

**The operational form, which generalises past shell:** *name what your check actually evaluates,
then ask what it cannot see.* Schema validation does not evaluate semantics. A type check does not
evaluate values. A dry run does not evaluate side effects. Each is worth having; none of them is
evidence for the layer below it, and a check's name is written by the person who built it, not by
the failure it will one day have to catch.

**…and EXECUTE it under the interpreter that will actually run it.** A run is evidence only for the
interpreter that ran it. macOS ships `/bin/bash` 3.2; a development machine usually resolves `bash` to
a modern one, so a suite run there proves nothing about a fresh machine. Measured twice in one day,
both passing `bash -n` and bash 5:

| construct | bash 5 | `/bin/bash` 3.2 |
|---|---|---|
| `"${arr[@]}"` on an EMPTY array under `set -u` | fine | `unbound variable`: the block aborts |
| a heredoc whose body contains `)` inside `< <( … )` | fine | parse error: the section prints its own source and never runs |

Both sat on the path a fresh machine takes first — an import preflight and a session-start detector —
which is exactly where the modern interpreter is least likely to be installed yet. So a script that
runs on machines you do not control is tested under the **oldest interpreter it can meet, selected
explicitly** (`/bin/bash`, never `bash` from `PATH`, which is whatever the test host happens to have).
**And the fixture must reach the section:** 3.2 parses a process substitution only when it executes
it, so a suite whose fixtures skipped that branch stayed green on the broken form under both shells.
Where the interpreter is pinned — a container image, a declared runtime — this reduces to testing
under that one.

**The same holds for the SHELL an agent's command runs in, and there the difference is not age.** An
agent's shell tool runs an inline command under the user's login shell, which on macOS is usually
**zsh**, not bash. **zsh does not word-split an unquoted parameter expansion:** `for x in $list`
iterates **once**, over the whole string, where bash iterates per word. Nothing errors. The loop
simply runs once, so a probe written for bash returns a confident false negative, or a count of one.
Calibrated:

| construct | zsh | bash |
|---|---|---|
| `l="a b c"; for x in $l` | **1** iteration | 3 |
| `for x in $(printf "a b c")` | 3 | 3 |
| `a=(a b c); for x in "${a[@]}"` | 3 | 3 |

So iterate over an **array** or a `while IFS= read -r` loop, never an unquoted variable. Anything
longer than a line goes in a file whose `#!/usr/bin/env bash` shebang **selects the interpreter** —
the shebang is the fix, not the quoting. **Scope:** a script run by path executes under its shebang
and is unaffected; the hazard is inline commands, `eval`, and command snippets pasted into
instructions, which run under whatever shell the reader has.

**A second zsh trap on the same path: `$var:<letter>` is a MODIFIER, even inside double quotes.**
`:r`, `:h`, `:t`, `:e` and others edit the value (root, head, tail, extension), so in zsh
`"$sha:refs/heads/x"` becomes `abc123efs/heads/x`: the `:r` is consumed. bash prints it as written.
A `git push` of that fails loudly (`src refspec … does not match any`); the silent case is a value
that still resolves after the edit, such as `:h` or `:t` on a path. `$h:$port` is safe, because a
colon followed by `$` is not a modifier. **Brace any variable followed by a colon:
`${sha}:refs/…`, `${host}:${port}`.** It costs nothing and removes the letter-by-letter question.

**Both traps are refused by the floor gate under a zsh harness shell** (`hooks/bash-safety-gate.sh`):
an unbraced `$name:<letter>`, and an unquoted expansion of a variable the same command assigned a
literal holding whitespace. The prose alone did not stop either from recurring. The gate sees only the
command text, so a list built by command substitution (`files=$(git ls-files)`) is still yours to
expand as an array.

**A third: a word that BEGINS with `=` is a command lookup.** zsh replaces `=name` with the path of the
command `name` (`echo =ls` prints `/bin/ls`), and when no such command exists it is a **fatal error
that aborts the whole command line**, not just the word. The common casualty is bash's test syntax:
`[ "$a" == "$b" ]` passes `==` as a word, zsh looks up a command named `=`, and fails. Calibrated:

| inline command | zsh | bash |
|---|---|---|
| `if [ a == a ]; then echo yes; else echo no; fi; echo next` | `= not found`, **nothing else runs**, exit 1 | `yes`, `next` |
| `echo before; echo =====; echo after` | `before`, then `==== not found`; `after` never runs | all three |
| `[ a = a ]` · `[[ a == a ]]` · `echo "====="` | work | work |

Neither branch of the `if` runs, so a probe reports neither its positive nor its negative. It
reports an error that reads like a typo. **Use POSIX `=` inside `[ ]`, or `[[ ]]`, and quote any
argument that starts with `=`.** A separator line of `=` signs is the other way to hit it.

**A fourth: zsh ties the variable `path` to the command search path**, and `fpath`, `cdpath` and
`manpath` to theirs. Used as a loop or `read` variable, `path` overwrites the search path, and the next
command is not found; bash is not affected. Choose another name. Setting one on purpose is correct.

**…and a command NAME may not be the binary.** An agent's tool shell can define common commands as
**functions or aliases** (measured: one coding-agent harness wraps `grep` around a bundled search tool
via its shell snapshot). The wrapper matches the binary on the common path and differs on a rarer flag
combination. There, `printf 'a\nb\n' | grep -qv '^a$'` returned **1**, where POSIX returns 0, while
`grep -v`, `grep -q`, `command grep`, `/usr/bin/grep` and `bash -c` all behaved. So a watcher built
as `… | grep -qv <old>` to notice something new **could never fire**, and a condition that can never
fire looks exactly like one that has not fired yet.

So in a detector or watcher typed into the tool shell, **call the binary** (`command grep`, or a
script with a shebang, which starts a fresh interpreter without the wrappers), and **prove the
condition TRUE on a known positive before arming it.** The positive control is what separates
"nothing happened" from "the check cannot see it happen". Before arming a watch on a *change*, poll
once: if the change has already happened, act on it. A watch on a level (disk low, queue not empty)
needs no such poll. A wait with a deadline reports which exit it took, and the condition is read again
before anyone acts on it.

### A config the tool PARSES is not a config it RUNS

**Between "the file is correct" and "the code executes" there can be an ACTIVATION gate, and a
file-shaped check cannot see it.** Trust prompts, enable flags, signature or hash checks, approval
lists: a tool reads the config, validates it, and still runs none of it until something outside the
file says yes. A checker that verifies the config and its scripts then reports the install healthy
while nothing it installed is running.

**Measured:** a coding-agent harness loaded its hook config and printed a warning while clamping one
entry's timeout, which proves it parsed the file. A real shell call then fired no hook at all: a
logging hook wired to every tool call wrote nothing. The harness gates hooks behind a per-config trust
hash that only its interactive UI grants, and none had ever been granted. Rendering the eleven missing
gate scripts the checker was flagging would have produced a complete-looking floor that executed
exactly as much as the empty one.

**So name the tool's gate between rendered and running, and assert THAT:** find where the activation
decision is stored, read it in the check, and report an unactivated config as its own state, never as
in sync. **Calibrate the check on one activated config first:** a detector for an absence it has never
seen present cannot be shown to match anything. A gate whose rule list is a separate file is not armed
until some layer ships that file, and the health check reports its absence as a gap.

**Scope: the mirror is a tool with no activation layer.** Where a config is documented as always
trusted, rendered *is* running, and demanding an activation record would block a correct install
forever. Find the gate; never assume one exists.

## An edit addressed by REGION is a claim about every line in that region

**"Delete lines N to M" asserts that all of them are dead.** Addressing a change by position rather
than by identity moves the burden of proof from the thing you meant to remove onto the whole span,
and the span is exactly what nobody re-reads: the author verified the *first* dead method and the
*last* one, and the live method sitting between them was never named in anyone's reasoning. Measured
instance: a deletion by line region swallowed a live method that another feature called — caught by a
spec, restored, and reported rather than quietly patched.

**So address edits by identity where the tooling allows it** — by symbol, by node, by name — and
where a region is unavoidable, **read every line of it before removing it**, not just its ends.

⚠️ **This is one member of a wider family: an operation confident about code it has not read.** Its
siblings are the comment that describes behaviour the function no longer has, and the test bar naming
a control that was removed months ago — both of which read as authoritative precisely because they
are written in the codebase's own voice. **A statement inside the repository is evidence about when it was written and about what its author INTENDED — never about
what shipped.

⚠️ **Read the artefact that DEFINES a surface, never the one that DESCRIBES it.** Source describes
intent; a generated schema, an executed query, a deployed revision, the code itself — those are the
surface. The pairings recur: executed query over resolver, deployed revision over default branch,
code over the ticket about the code, and a peer's summary over the thing they summarised.

⚠️ **For a SCHEDULED job the defining artefact is the working tree on disk at the path it runs from**
— not a release, not a tag, not a branch. A script living only on an integration branch is
unreachable to a job reading the default branch, so *"merged to the integration branch and the gate
passed"* is a true claim about a branch and says nothing about what the job can call. Measured:
wiring a nightly watch to a script in exactly that state would have produced a step failing silently
every night, in a job whose own header notes that a scheduled run has no reader. **In every
one of them the defining artefact was available and cheaper to read than the describing one.** The
generated-schema case below is the sharpest instance, not the whole rule.

⚠️ **Where an artefact is GENERATED, the generated artefact is the thing; the source that generates
it is not.** For an API, the schema callers see *is* the surface. A declarative framework synthesises
arguments from a field list, so they appear **nowhere in the class body** and the source
**under-reports** the boundary — auditing the class audits half of it. It misleads the other way too:
read carelessly, source **over-reports**, because a commented-out declaration beside a real one
scans as part of the interface. Both errors hit one reviewer ninety seconds apart, same file, same
report — one missing two real arguments, the other inventing one.

⚠️ **Its mirror image: a stale COPY of someone else's artefact, which reports a surface as
unavailable.** A repo that syncs a neighbour's schema and lints against the copy will confirm its own
stale answer at every step. Measured: such a copy sat 58 lines behind the original; one capability
reported blocked had shipped on the other side some time earlier, while a second genuinely was still
blocked. **Not reliably wrong is the worst property a source can have** — it never earns the distrust
that would get it re-read.

**And a BLOCKED claim is the one kind of claim nothing ever expires.** A green test is re-run. A
stale comment is eventually read next to the code. *"Blocked on another team"* is re-read as a fact,
by the person who wrote it, indefinitely. **Re-measure a blocking claim against the live artefact
before repeating it** — that single step turned four scattered tickets into one pattern in the
exhibit behind this rule.

⚠️ **Make it mechanical, not a thing a careful reader remembers.** The reviewer above had written
this rule one section earlier in the same document and then broke it — so an acceptance step that
depends on remembering will not hold.

**The step: a claim must QUOTE the defining artefact, and the quote is what a reviewer checks the
absence of.** A claim about an API surface quotes the exported schema line, not the class. A claim
about what merged quotes the content at that revision, not the request's state. A claim about a query
count quotes the executed statement, not the resolver. **An unquoted claim is not a weaker claim, it
is an unreviewable one** — and absence is far easier to spot than a wrong quote, which is the property
that makes this enforceable at all.
it was written, not about what the code does now.** Where a comment and the code disagree, the code
is the fact and the comment is an artifact with a date on it; treat a confident assertion in prose as
a hypothesis to re-measure, particularly when it is the reason you were about to skip reading
something.

## A write between two markers refuses anything but one clean pair

**A program that replaces the text between two markers proceeds only on exactly one begin line and one
end line, in that order, both outside a code block.** It appends only when neither marker exists. In
every other case it returns an error and leaves the file unchanged. Otherwise one stray marker makes
the next pass delete the hand-written text between them and report success.

**Scope:** files that people edit too. **Where it is wrong:** a file the program owns, which is
rewritten whole.

## The mechanism that performs a process is not deployed BY that process

**A tool that carries out a process is usually not itself installed by it.** Improvements to the tool
land in the repository and look like they took effect — every commit is real, every diff applies —
while the copy that actually executes was installed by a separate, rarely-run mechanism and goes on
running the old code. **The gap survives review indefinitely because the describing artefact and the
performing artefact share a name and a path**, so nothing on screen distinguishes them. Measured
instance: an installed deployer ran two months behind its repository while every release shipped
changes to it.

This is the rule above applied one layer out. That one is about **data** — a body versus its
comments, a schema versus the class that generates it. This is the same failure on the **tool**.

### Identity by PATH is not identity

When a mechanism replaces files as part of its own work — a checkout, a rename, an install — a
self-check comparing *"me"* against *"the new me"* **by path** compares a file with itself and can
never report a difference. Replacement by rename makes it worse rather than better: the running
process keeps its original inode while the path begins resolving to the replacement, so hashing the
path after the swap reads the new file, not the code that is executing.

**Take identity by CONTENT, captured before the replacement can occur.**

### A self-updating mechanism must refuse to hand off DOWNWARD

Give the hand-off contract a **monotonic revision** and refuse to pass control to a copy whose
revision is lower than the running one. Without it, **repairing the mechanism un-repairs it on the
next run**: install a current copy, and the next run observes that the installed copy differs from
the checked-out one and hands off to the stale one. ⚠️ **"Differs" is not "is newer"** — a freshly
installed current copy looks exactly as different from a stale one as the stale one looks from it, so
the repair and the regression are indistinguishable to a comparison that knows only inequality.

### Say which surface the check runs on

**A drift check living only inside the mechanism inherits the defect it exists to detect** — a stale
copy carries a stale check. Such a gate must name the surface each leg runs on, and at least one leg
must run somewhere that does not read the suspect artefact in order to judge the suspect artefact.
Where no such surface exists without credentials, **say so**, rather than implying a coverage that is
not there.

**The one-minute test for any self-updating tool:** what does its self-check compare, and could the
two sides ever be the same file?

## A command inside an instruction file is code no test runs

**Skills, routines and runbooks embed runnable commands in prose, and no suite executes them, so a
change aimed at something else breaks them silently.** A change that touches such a command, or the
tool it calls, runs it or at least checks it in the same change.

- **A redaction pass rewrites names in prose, never inside a command or a path.** A name replaced by a
  phrase with spaces turns a path into a word-split command, and the failure can read as a legitimate
  empty result. Move command-bearing text to the private layer rather than redacting it.
- **An interface change greps every caller in every layer**: instruction files and scheduled routines,
  not only scripts. `bin/prose-command-check` checks the cheapest part mechanically: every
  `bin/<tool> --flag` named in a fenced shell block or in inline code must still appear in that tool's
  source. A new exit code is such a change too: update every document that names the codes.
- Measured: a tool dropped a flag, its own tests were updated, and two nightly routines still called the
  old flag in their text; separately, a redaction pass broke a skill's lookup command for weeks, and the
  failure read as "nothing found".
- **Scope:** commands a reader or an agent runs from the text. A command quoted as an example of what
  not to do, or as a historical exhibit, is prose: put it in a non-shell fence, so a checker does not
  hold it to the tool's current interface. **The mirror:** the checker sees a flag that is gone, not a
  newly required flag the text omits. A change that adds one still greps its callers.

### Committed is not running

**A change that adds an observer (a monitor, an alert, a scheduled check) delivers it running, or ships
an alarm on its absence.** Merged code is not a watching process. A hold or an all-clear tied to a
change lifts per environment, and only once that environment serves the change: *merged* and
*deployed to staging* say nothing about production. A claim that closes work, or that authorises the
next step, is read from the component that enforces it. When a declared grant is denied, check the live
version first: the declaration may never have been applied. **Where it is wrong:** an observer shipped
disarmed on purpose, with its arming condition written beside it, is a plan, not a defect.

## A push follows a commit only when HEAD MOVED

**`git commit …; git push` in one command publishes the wrong thing whenever the commit is refused.**
A pre-commit hook that rewrites a file (a formatter), finds a secret or cannot reach a signing key
leaves HEAD where it was; the push still runs and publishes the branch at its base, or at an old tip,
and the author reads "pushed". Reading the message back does not catch it: `git log -1` prints the old
commit, which looks like a commit. A `| tail` between the two hides the exit code as well.

**So the push is conditional on a measured fact, not on the command having run:** HEAD after the
commit differs from HEAD before it and is its child, and after the push the remote's tip reads back as
that commit. `bin/commit-push -F MSG -- PATHS` does all three, commits by pathspec only, and names
what a refusing hook left modified or staged. A refused commit leaves its files STAGED: stage the
fixed file again before re-running, or the hook re-scans the old copy.

**Where it does not apply:** pushing a commit that already exists (no commit step, nothing to
assert), and an amend or a rebase, whose new HEAD is not a child of the old one; push those
deliberately, by hand.

## Cite a STABLE identifier — a branch tip is not one

**A pointer to a moving reference is stale the moment the thing it points at improves.** A branch tip
is unstable by definition: every improvement to the source invalidates every citation of it, and the
citing document cannot tell, because nothing about a stale SHA looks stale. Measured: one exhibit's
tip moved **three times** while it was being cited, each move costing the citing side a verification
that produced no new information.

**So cite by the thing that is not moving.** While work is in progress that is the **branch plus a
reachability note** — it says exactly what is true and does not rot. **The first SHA worth pinning is
the MERGE commit**, because it is the first identifier that is both *stable* and *reachable from the
default branch*. Those are two different properties and a citation needs both: a tip is reachable and
unstable, an abandoned commit is stable and unreachable. An integrity check compares the artifact's
content digest, never a tag or a hash of its name, unless the reference is itself the digest.

⚠️ **The obligation runs the other way too: an artefact under active citation is FROZEN.** Once
someone has quoted your document, improving it silently breaks their quote — the same contract as a
posted merge-ready claim freezing a branch. Freeze it, or tell the citing side **which field changed
and why it mattered**, because a bare new identifier makes them update a string without knowing
whether what they took from the source is still true.

**Two properties make a correction cheap, and both belong in the pointer:**

- **Say what you TOOK from the source** — the quote, the number, the claim — so a change can be
  matched against it rather than re-derived.
- **Keep a superseded identifier, marked as superseded, rather than deleting it.** History is
  append-only, and a reader arriving with the old reference should land on an explanation instead of
  a dead end.

## A render source that is a WORKING TREE inherits that tree's branch

**When the thing a publisher reads is a checkout, what it publishes depends on where someone left
that checkout.** Nothing in the publishing command says which revision it is about to ship — the
branch is ambient state, set by whoever last used the directory for something else. Measured: a
core-content clone serving every instruction file on a machine was left on a feature branch, one
commit ahead of the default; any routine re-render would have published unmerged content into every
session, and the review gate would have been bypassed by a `checkout` rather than by a decision.

**So a publisher either pins its source revision or asserts it before writing** — and the assertion
belongs in the tool, because the failure is silent: a checkout on the wrong branch looks exactly like
one on the right branch.

⚠️ **And the assertion is on the COMMIT, not the branch: "on the right branch" is not "at the right
commit".** The branch name is the reassuring part and it is the part that stays correct while the
defect exists. A source left **behind** the merged tip renders **without** work that is already
merged — no error, no conflict, and every consumer quietly loses rules that were reviewed and
landed. It is the exact mirror of being ahead, and it is the half people do not check, because
"I am on the default branch" feels like the end of the question.

**Measured, on consecutive days in one repository, opposite signs and the same cause:**

| state of the source checkout | what a render does | how it announces itself |
|---|---|---|
| **ahead** of the merged tip | publishes **unmerged** content, bypassing review by a `checkout` | nothing |
| **behind** the merged tip | omits content that **is** merged | nothing |
| **diverged** | publishes a tree on no merged history | nothing |

**So the check is `HEAD == <remote default>`, and it reports the DIRECTION**, because ahead and
behind need opposite remedies and a reader who is told only *"these differ"* will guess. Direction is
available here and costs nothing: ancestry orders commits, so this is a measurement rather than an
inference from two hashes differing (*DIFFERENCE is not DIRECTION*, above).

⚠️ **A detector written for one sign will not catch the other, and its silence will read as health.**
The first version of this check asked *"is the source on a non-default branch **and ahead**"* — built
from the incident that prompted it. It was correct, and it sat silent through the mirror case the
following day. **When a rule names a direction, ask what its opposite looks like before the detector
ships**; the case you just lived through is the one you will encode, and the other one is the one
that will find you.

⚠️ **The mirror failure is staleness, and it is the one the render model accepts by design.** A
rendered output is only as current as the last render, so a rule can merge and reach nobody. Measured
alongside the above: two security rules sat merged and unrendered for about 21 hours, including the
gate written to stop a live incident. The obligation that follows — *a model's known failure mode
needs a detector that survives the model's own migration* — is stated with its own exhibit under
*A fix can invalidate the DIAGNOSTIC that found the bug*; it is named here because **this** is the
model that incurs it.

⚠️ **And when comparing a rendered output, compare what the FORMAT means, not its bytes.** A file its
own application rewrites — a settings or configuration file re-serialised when someone toggles a
value — changes hash with no human involved, and a byte comparison then reports a hand edit that
never happened. Measured: differing hash, identical size, parsed content deep-equal. **A drift check
that cries wolf on an application's own writes trains its reader to discount it**, which costs more
than the drift it was meant to catch.

**The same holds when nothing renders.** Live configuration served by symlink from a working tree
(executables, hooks, scheduled-task bodies) makes every `checkout` in that tree a deploy. Pin the
served copy to the default branch, or make a switch loud (a log of who switched, and when), and have a
scheduled reader take its body from the remote default rather than from the tree. **Where it is
wrong:** a deploy-only clone that nobody works in is better pinned than watched.

## An expected value copied from the OUTPUT pins the defect

**A test whose expected value was taken from what the code currently produces is not a test — it is a
lock.** It cannot fail while the bug lives, and it fails the moment someone fixes it, so the suite
argues *for* the defect and against the repair. Four instances in one codebase in a single day, all
found only because a fix made them go red:

| Test | Asserted | Why it could not catch the bug |
|---|---|---|
| `assertIn("/items/<id>", url)` | a substring | satisfied by BOTH the real `/media/items/<id>` and the nonexistent `/items/<id>` |
| `assertEqual(result, ".../items/cfg-1?…")` | the whole URL | the **strongest** form — pinned to the URL that shipped broken |
| a selection test for records with data gaps | a 3-year-stale record must NOT refresh | "complete" was read as "current", so staleness was excluded by design |
| a column-to-metric mapping test | `rows == 1` on a 2-row fixture | the second row was dropped for not being pre-seeded — a one-region-only defect |

**Assertion STRENGTH is not the variable, which is the counter-intuitive part.** The second row is
full equality — the form we normally call rigorous — and it was the most precisely wrong. What
separates a real test from a lock is **where the expected value came from**: a *requirement* ("the
link must resolve", "a stale record must be refreshed") or an *observation* ("this is what it
printed when I wrote it"). Only the first can disagree with the code.

**The tell at authoring time:** if you produced the expected value by running the code and pasting
the result, you have written a change-detector, not a test. Change-detectors are legitimate — golden
files, snapshots — but they must be *labelled* as such, because their green is a statement about
stability, never about correctness.

**The tell at failure time, and this is the one that matters:** when a test breaks right after a
fix, the question is **"was it asserting the requirement or the behaviour?"** The reflex is to
restore green by adjusting the code; three of these four were adjusted the other way, correctly,
only because someone asked that question. A test that fails on a fix has told you something — do not
silence it before reading it.

Sibling of *a name or description that asserts what the code does not check*: there, a claim exists
with nothing enforcing it; here, the enforcement exists and points at the wrong reference. Both
produce an artifact that is confidently, checkably wrong.

### The constructive half: the standard way to test a calculation is a SCENARIO with a hand-derived answer

The rule above says where an expected value must NOT come from. This is where it should come from,
and it is the default process for any code whose output is a computed result: a balance, a schedule,
a price, a count, a decision taken over a sequence of inputs.

1. **Construct an input whose right answer follows from the requirement by arithmetic a reviewer can
   check.** Choose shapes that make the answer obvious: a flat input where nothing may change, a
   monotone input where a trigger must never fire, a steady decline where it must fire every step, or
   a shape with a closed-form result.
2. **Write the expected outcome in words first**, where a reviewer reads it (the test's docstring or
   name): *"in a market that never moves, every plan ends where it started."* If the words are wrong,
   the scenario is wrong, and a reviewer can see it without running anything.
3. **Compute the expected value inside the test, from the inputs the scenario fixed, by a different
   route from the code:** a closed form, a hand-listed sequence, or a count. Never call the code under
   test to get it. Never read an intermediate back from its output either (a fill price, a chosen
   date, a selected row). That checks the code against itself on exactly the step it may have got
   wrong. If an intermediate matters, derive it independently and assert it as well.
4. **Only then run the code and require it to match.**

**When the scenario and the code disagree, either one can be wrong. Re-derive from the stated rule
before changing either.** Measured: six scenarios were written for an order-execution simulator, and
one failed on its first run. The *expectation* was wrong: it assumed an order filled at the price when
it was decided, but the stated rule fills it at the next bar's open. The code was right. The
correction went to the words and the arithmetic. Copying the code's number into the test would have
turned the scenario into the lock this section warns about. The same scenario first read one
intermediate (the fill prices) back from the code's log. Deriving those prices by hand was what made
it a check of the execution rule rather than a restatement of it.

**Scope: where scenarios are not enough on their own.**

- **Simple inputs skip branches that real data takes.** A flat input never reaches the error path, the
  settlement path or the capacity limit. Choose each scenario to drive a NAMED branch, and list the
  branches that no scenario reaches. That list is part of the test's claim.
- **Some behaviour has no closed form**, such as a result accumulated over years of real data, so no
  hand-derived number exists for it. For that behaviour, assert invariants that must hold on every
  step (conservation of value; no effect before its cause; no read of data from after the decision)
  and keep a change-detector that is labelled as one.
- **The process assumes the code is deterministic and its inputs can be injected.** Where they cannot
  (a live service, the wall clock, randomness), inject a fake or a seed first. A scenario you cannot
  construct is a finding about the missing seam, never a reason to skip the test. **Inject it on
  EVERY path the test drives, not only the call it makes directly.** A test that hands a fixed
  `now` to one call while a second path under test falls back to the real clock (a `now=None`
  default, a cache that rebuilds) agrees with itself only until the fixture's timestamps age out of
  the window the code applies. It then goes red by itself, with no change in the repository, one
  window after it was written. The mirror case is safe: fixtures derived from the clock the code
  reads, at run time, never age.
  **Then prove it in CI: run the suite a second time on a wall clock shifted years ahead.** A fixture
  date pinned while some path still reads the real clock is then already in the past, so the test
  fails the day it is written instead of the day its window expires. Pair it with a test that asserts
  the shift reached application code: a shift that only moved the test's own clock proves nothing.
  **Where it is wrong:** a test that calls a live service which validates timestamps (a signed request,
  a token checked server-side) runs unshifted, or it fails for the service's reason, not the code's.
- **Two series combined in a ratio must be on the same basis.** A ratio of an adjusted series to an
  as-recorded one (a re-scaled price against a per-unit figure, a restated total against the original,
  a converted currency against a nominal one) produces plausible numbers of the right size and sign for
  every input, and never an error. Convert at the point of combination, route both through one helper,
  and test with a scenario across the event that re-scales one of them, asserting the result is
  continuous across it. **Where it is wrong:** one process that maintains both series on one basis
  needs no check; and do not "fix" it by adjusting everything, because a consumer of the raw figure
  then gets the same defect with the sign flipped.
- **When the code under test IS the closed form** (a formula transcribed from a specification),
  computing the expected value "by a different route" degenerates into typing the same formula twice,
  and the test then checks only the transcription. There, take expected values from inputs whose
  answer is known WITHOUT the formula: a degenerate or boundary input (zero, one, equal legs, a
  single period) or a published worked example, cited in the test.

**Pair it with a picture of what the code DID, taken from its own record.** For code that acts over
time, render a run with every action marked from the system's own event log. Never re-derive the marks
from what the logic intended. Then read a sample against that log. This catches what no one thought to
construct, and a person can check it at a glance.

## A fix can invalidate the DIAGNOSTIC that found the bug

**When a fix changes a mechanism's TYPE rather than its value, every detector written against the
old type is now measuring the wrong thing — and it was born wrong, from a diagnosis that was
correct.** Re-validate detectors against the FIXED system, never against the broken one you wrote
them in.

**Exhibit.** A timer-disarm incident was diagnosed by reading systemd's `NextElapseUSecMonotonic`. The
fix converted those timers from **monotonic** to **`OnCalendar`** — and systemd stores a calendar
timer's next fire in `NextElapseUSecRealtime`, leaving `NextElapseUSecMonotonic` reading **0** on a
perfectly healthy timer. A monitor built from the diagnosis would therefore ship **permanently lit on
exactly the two timers it watches**, having been written from an accurate investigation of the
pre-fix system.

### Why this is its own rule and not *absence-as-health*

They are opposites, and the difference decides what you look for:

| | *Absence-as-health* | **This rule** | **Guard stops selecting** |
|---|---|---|---|
| What happens | a check that matches nothing goes **green** | a check that is now mistyped goes **permanently red** | the check's guard no longer matches, so it emits **nothing at all** |
| Why it survives | silence reads as success | noise reads as a broken monitor | there was never any output to miss |
| How it is "fixed" | nobody notices | someone widens or mutes it — converting the detector into the blind spot it existed to catch | it is not fixed; nothing records that it stopped |

The failure mode here is **not** that the alarm is ignored by accident. It is that a permanently-red
detector invites the obvious repair — silence it — and silencing it is indistinguishable from fixing
it.

### The commonest cause is not a mistyped check — it is a monitor outliving or preceding its target

⚠️ **A signal that is ALWAYS red is indistinguishable from no signal — and worse than none, because
it consumes attention and teaches the reader to skip that panel.** A check that is red *sometimes*
carries a bit of information. A check that has been red since the day it was created carries none,
and it degrades every honest signal beside it, because the habit it trains is not "ignore this row"
but "this panel is noisy".

The two lifecycle causes, and neither involves the check being wrong:

1. **Armed BEFORE its target exists.** A collector pointed at an endpoint nobody has deployed yet
   reports the target down, correctly and forever. The monitor is right; there is simply nothing
   there. → **Ship it commented out, with its arm-condition written beside it** — *"enable when X
   is serving"*. A dated arming condition is a to-do; a live red row is a broken instrument.
2. **Outliving its target — the one people miss.** Retiring a probe usually means deleting the
   thing that RUNS it, which feels complete. But where a probe publishes through a file that an
   agent re-serves, **the last value it ever wrote keeps being served**, with nothing left running
   to update it. A failed final run then reports failure indefinitely, attributed to a probe that
   no longer exists. → **Deleting the published artefact is PART OF retiring the probe**, not
   cleanup afterwards; a retirement that stops the writer and leaves the value is not finished.

**The generalisation, which is the part worth carrying to other systems:** a permanently-red signal
is a statement about the MONITORING, not about the system. So read the *duration* of a red before
reading its content — "has this ever been green?" is a cheaper and more decisive question than any
amount of investigation into what it claims. If the answer is no, the bug is in the instrument or
in its lifecycle, and diagnosing the system is time spent on a claim nobody has established.

Same family as the mistyped check above, arrived at from the opposite direction: there the check
stopped matching its subject, here the subject stopped existing on either side of the check.

### The third shape: a guard written for the OLD type makes the check VANISH

A detector for a representation is almost always *gated* on that representation — `if it is a
symlink…`, `if the response is JSON…`, `if the file exists…`. **Change the representation and the
guard simply stops selecting. The check does not pass and does not fail: it does not run, and no
output anywhere says so.** Red and green both prove a check executed. Silence proves nothing, which
is why this shape outlives the other two — there is no noisy row to investigate and no green badge
to distrust.

**So the migration that changes the type is exactly the moment the old detector goes quiet, and it
is the only moment anyone would have thought about it.** Move the detector in the same change that
moves the mechanism. A detector left behind is not deprecated, it is invisible.

Two things make the shape findable afterwards:

1. **Make the guard TOTAL.** A branch per representation the mechanism can now be in, plus an
   explicit `else` that reports *"this check did not recognise what it was pointed at"*. An
   unrecognised type is a finding, never a silent skip.
2. **Positive-control it in BOTH directions before shipping** — perturb the system and see the
   finding fire and name the right subject; restore it and see silence. Run the healthy case
   *first*: a "negative control" on a system that is already broken passes for the wrong reason,
   and a control run against a script that aborts before reaching the check passes for no reason
   at all.

**A model's KNOWN failure mode needs a detector that survives the model's own migration.** Where
distribution moves from *linking* to *rendering*, staleness becomes the failure mode by
construction — the rendered copy is correct only until a source changes — so the freshness check is
part of the rendering model, not an accessory to it. Exhibit: config distributed by symlinking into
a checkout was replaced by files rendered from layered sources; the freshness check was gated on
the resident file being a symlink; it therefore stopped running at the cut-over and stayed silent
while merged security rules — including a mandatory gate written for a live incident — were absent
from every session for the better part of a day. Nothing failed. The check was simply no longer
about anything.

### A detector's printed REMEDY is part of the detector

The remedy a finding prints will be run by someone who has not re-derived the situation — that is
its purpose. **So the detector must verify the preconditions its own remedy assumes**, or it
becomes the instruction that causes the next incident. In particular, a remedy that rebuilds
something *from a working tree* assumes that tree holds only what is merged; an agent sitting on a
feature branch would publish its unmerged draft by following the advice, turning a freshness
warning into a review bypass. **Check the tree's state and say so when it is not what the remedy
needs** — and where the remedy is unsafe, the finding must withhold it rather than print it with a
caveat.

⚠️ **This paragraph first said "measure against the merged ref", and that was wrong** — a
correction recorded here rather than quietly rewritten, because following it produced the defect
in the next subsection. The baseline that makes the *remedy* safe and the baseline that makes the
*claim* true are two different choices, and conflating them is what the next rule is about.

### DIFFERENCE is not DIRECTION — a two-point comparison cannot say which side moved

**Comparing a record against one baseline establishes only that they differ. Any finding that
asserts a DIRECTION — behind, ahead, stale, drifted, regressed — is claiming more than the
measurement supports, and it will be wrong roughly half the time it matters.** Direction needs a
third point.

Measured: a freshness detector compared what was rendered against the merged ref. Rendering from
a local edit that had not yet been pushed left the live copy **ahead** of that ref — and the
finding announced it was *behind*, called the loaded text *the OLD version*, and prescribed a
re-render that was a no-op. Every number in it was correct. The direction was invented, and the
direction was the only part the reader would act on.

**So state the claim first, then pick the baseline that makes it true.** *"A re-render would
change what is live"* is a statement about the **source as it stands**, not about what is merged;
measured that way it is a two-point comparison that asserts no direction, and it is exactly what
the reader needs to know. A separate concern — *is re-rendering safe from here?* — is a separate
finding with a separate baseline. **One finding, one claim, one baseline that can establish it.**
Bundling two questions into one comparison is how a detector ends up confidently reporting the
opposite of what happened.

⚠️ **The carve-out matters as much as the rule: where an ORDERING RELATION exists, two refs are not
two points.** `git rev-list --left-right --count main...branch` is sound — the DAG supplies the third
point as the merge-base, and commit parentage is inherently ordered, so ahead/behind is a statement
about *reachability* that the data structure itself establishes. It also reports **divergence** (`1
1`) rather than picking a side, which is the behaviour the rule is asking for. What has no such
relation is two **file contents**, two **hashes**, or two **timestamps**: nothing inside them says
which supersedes which, and an mtime is a fact about a filesystem rather than about which version is
authoritative. So a gate that blocks on drift compares content; size and time only decide whether to
read again, and a gate that must not miss a change reads the content every time.

**So the test is not "how many things did you compare" but "what orders them".** Ancestry orders
commits; a recorded event orders states; sequence numbers and monotonic versions order writes.
Absent one of those, a direction is being supplied by the person reading the output — which is
exactly where it gets supplied wrong. Without this carve-out the rule reads as *ahead/behind is
unusable*, and it would then cost more than it saves.

## Definition of done: a service isn't deployed until its backups are PROVEN

**"Live" means serving traffic AND a verified backup sitting off-box. A service that answers
200 with no proven backup is not done — it is an outage waiting for its first bad day.**
Calling it done is a false claim, not an optimistic one.

- **Proven = both halves, observed**: (1) a backup actually *landed on the offsite target*
  — list the object, check size and timestamp; "the cron is installed" and "the script
  exited 0" are not evidence — and (2) it *restores*, at minimum a rehearsal into a
  throwaway target proving the dump loads and the archive unpacks. An unrestorable backup
  is a backup-shaped file.
- **Why this is a rule**: three services (an identity provider, a git forge, customer chat
  instances) were each declared live and handed over while **not one backup had ever
  offloaded** — scripts existed, crons existed, the storage credentials were never seeded.
  Every "done" was sincere and wrong, because the check performed was "did the deploy play
  go green", which cannot see this class of gap.
- **So the check must be systematic**: backup wiring is the step with no user-visible
  symptom until the data is already gone, which is exactly why it loses the race against
  the next feature. Put the assertion INSIDE the deploy gate (smoke test asserts a fresh
  object exists in the remote bucket), never on a follow-up list. Every run also checks the
  shipped object's size against an expected range: growing data can later cross the store's
  limit for one object, and an empty export uploads without error.
- **Applies to language in hand-overs**: never write "✅ Live" in a board, changelog, or
  client-facing doc for a service whose backup has not been observed landing. Write "live,
  backups unverified" until it has — that distinction is the entire point of the rule.
- **Corollary — restores break silently on drift**: a rename shipped `backup.sh` writing
  one bucket while `restore.sh` read another, and secret-name drift (`DB_*` → `POSTGRES_*`)
  broke both. Only a restore rehearsal catches that class; no green deploy ever will.

## Back up by REPLACEABILITY, not by size or source

**Every stored file belongs to exactly one tier, and an unclassified file is treated as irreplaceable
until it is classified (fail safe).**
- **Irreplaceable** (records, personal photos and video, tax and financial documents): encrypted at
  rest, plus **two backup legs written in parallel**, one local and one **off-site with enforced
  retention (WORM)** that no credential, including the account owner's, can delete before it expires.
  One leg failing must never stop the other. The writer credential can put objects but cannot delete
  them or shorten retention.
- **Replaceable** (media that can be re-acquired): encrypted at rest, with one local backup in a
  **separate** bucket under its own credential, and no off-site copy. *Replaceable* means the source
  will still be there. A file whose only source can disappear (a delisted purchase, a page that may
  go offline) is irreplaceable.
- **An index records what exists, its tier, and where every copy lives.** It is generated from the
  backup jobs' own manifests, never kept by hand. An irreplaceable file with fewer than two verified
  copies is a reported gap.
- **Prove WORM by trying to break it:** on a canary object, a delete with the writer credential and
  one with the admin credential, both inside retention, must both be refused. A provider's "lock"
  feature is not WORM until it passes that test.

**Where this does not apply:**
- **A live database's point-in-time recovery** follows its own engine's rules. The tiers apply to its
  exported snapshots.
- **Scratch or cache data** is not backed up at all.
- **Data you may be obliged to delete** (other people's personal data under an erasure right, a
  retention limit in a contract). WORM makes deletion impossible, so set retention no longer than the
  shortest such obligation, or encrypt that data under a key you can destroy and keep the key out of
  the WORM leg.

## A strangler migration terminates a service only on a MEASURED zero-use window

**Terminate the old side of a strangler migration only after a measured zero-use window on the
proxy in front of it, plus a reachability list (what still points at it) and a resurrection list
(what would bring it back).** "We migrated everything" is a claim about the cutover; the zero-use
window is the only thing that tests whether anything was missed. A stale client, a cached DNS
record, a cron job pinned to the old host, or a hardcoded fallback all keep sending real traffic
long after the migration is believed complete, and none of them shows up in a code review of the
new side — only in what the proxy actually counted.

- **The proxy's own counter is the evidence, not a grep for callers.** A caller inventory is a claim
  about what *should* call the old service; the proxy's call count is a measurement of what *does*.
  The gap between the two is exactly the set of callers nobody remembered to migrate.
- **The window must be long enough to see every caller's own cycle** — a batch job that runs
  monthly, a report that runs on quarter-end, a mobile client that only phones home when a user
  reopens the app after weeks away. A zero-use window shorter than the slowest legitimate caller's
  period reads "nothing called it" when the truth is "nothing called it yet."
- **Reachability list**: everything a determined search can still find pointed at the old service —
  DNS records, load-balancer rules, config files, cron entries, client SDKs pinned to an old
  endpoint — named before termination, not discovered after something breaks.
- **Resurrection list**: exactly what would need to happen to bring the old service back (the
  backup, the image, the config, the data snapshot, and who can authorize it), named and reachable
  *before* termination, because the question "can we still undo this" is cheap to answer in advance
  and expensive to answer under pressure afterward — the same reason a rollback path is named at
  ship time for any other change, applied here to a whole service rather than one change.

**Scope:** a service sitting behind a proxy or gateway that counts calls to it. **Where it is
wrong:** without such a proxy, this rule does not say "skip the measurement" — it says add the
counter first, even a crude one (an access log grep, a request counter in the old service itself),
because a termination decided on a code-level caller inventory alone is the same mistake this rule
exists to prevent, just without the proxy that would have caught it. An emergency stop (a
compromise, a legal order, active harm) is not a strangler termination: stop the service now, and
write the reachability and resurrection lists immediately after, not before.

## Fix at the serving layer

When a capability must reach a SET of clients (all LAN devices, all VPN devices, phones
included), fix it in the infrastructure layer each access path already trusts — never by
per-device configuration:

- **LAN name resolution** → the DHCP-advertised DNS (the router hands every client the internal
  resolver).
- **VPN name resolution** → the VPN control plane's split-DNS (its config ships like code): every
  VPN client — laptops AND phones, which have no `/etc/resolver` — resolves the declared internal
  domains via the internal resolver's VPN address (its LAN address is unreachable through the
  tunnel; that asymmetry is the classic failure).
- Per-device overrides (`/etc/resolver/<domain>`) remain the tool for genuine one-machine
  EXCEPTIONS (`security.md` → *DNS conflicts: fix at the narrowest scope that works*) — the two rules
  compose: scope the fix to the consumer set. One machine → device layer. The fleet → serving layer.

Litmus: if the fix would have to be repeated on the next device, it's at the wrong layer.
Measured: an internal DNS name resolved on the LAN but died on the VPN; the answer was VPN
split-DNS + DHCP, and the hand-made per-machine resolver file became removable.

## A host's own infrastructure is not that infrastructure's safety net

**A host must never depend on a single resolver for a lookup it cannot survive without, and
never on one it hosts itself.** When the box that runs a DNS resolver, a rate limiter, or a
monitoring/alert path is also a consumer of that same service, an outage on the host takes out
the thing meant to report or route around it — the single point of failure and the system that
would detect it collapse together.

- **Resolution:** a host that is also its own resolver (or depends solely on one resolver
  instance) loses name resolution exactly when that resolver fails, with no second path to fall
  back to. At least one lookup path must not route through infrastructure that single host
  provides.
- **Rate limiting:** a resolver's rate limit must exempt or cap separately the host that runs
  the resolver itself. A shared limit counts the resolver's own health checks, retries, and
  internal calls against the same budget as every other client, so the resolver can rate-limit
  itself into failure under its own load.
- **Alerting:** the alert path (the pager, the notification channel) must not depend on the
  host it monitors staying up. An alert whose delivery requires the very host that just went
  down to still be reachable will not fire for the outage it exists to report.

**Scope:** infrastructure a system depends on to detect, report, or route around its own
failures — name resolution, rate limiting, and alerting/paging specifically; the same reasoning
extends to any monitoring or circuit-breaking path.

**Where it is wrong (the mirror):** a host that is NOT the resolver's own box. An ordinary
client depending on a resolver it does not run has a normal, single-direction dependency, and
provisioning a second resolver for every such client is pure redundancy cost with no
circularity to fix. The rule binds the resolver's own host and the monitored host's own alert
path — not every consumer of a shared service.

## A declared-state list that SHRINKS is a finding, not a diff

**A list that declares what must be true (permission rules, scheduled jobs, allowed hosts, installed
components) is compared against its reviewed source, and any SHRINK is reported loudly.** Tools that
round-trip such a file re-emit only the entries they model, so a rewrite drops an entry with no error,
and an absent deny rule denies nothing. Measured twice: a settings file lost its one deny rule whose
syntax the rewriting parser mis-read; later, a scheduled job's definition lost every key the writer
did not model.

⚠️ **It binds hardest where the list is one side of a reconcile.** The second case did not make the
job malformed: it removed the job from the declared set entirely, and the reconcile, which diffs
declared against actual, had nothing left to report. An item deleted from the declaration is not
drift to a tool that only compares the items still declared. **So a reconcile asserts the SIZE and
MEMBERSHIP of its declared set** (against the reviewed source, or a recorded count), not only the
differences within it.

- **The provider's side of the same blind spot: an empty collection is not "no settings".** Some
  infrastructure providers return per-item state only for the keys your configuration declares, so an
  empty map can mean *"you declared none"*, not *"there are none"*. Anything granted outside the
  declared keys is then invisible, and drift detection reports clean on a widened grant. Declare every
  key the subject is meant to hold; removing the block widens the blind spot rather than narrowing the
  config. **Where it is wrong:** a provider that enumerates live state independently of your
  configuration. There an empty result is evidence of absence. Check which kind yours is before
  reading its silence.
- **Detect, then restore.** Silently restoring from the source repairs the file and destroys the
  evidence that something keeps rewriting it. Report the loss with what dropped, then restore.
- **The detector must survive the file's type changing.** A check written as *"compare the file with
  HEAD of the repo it links into"* goes silent the day the file stops being a link. Measured: the
  shrink detector for a settings file stopped running when the file became rendered, and nothing said
  so. Re-prove the detector (a known shrink → a finding) whenever the file's delivery changes.

## Configure the GENERATOR, never the artifact it generates

**A service manager that generates its unit file will regenerate it, and a hand-edit disappears with
no error.** The edit appears to work — the service picks it up, the behaviour changes, the check
passes. Then the next restart, upgrade or reconfigure re-renders that file from the manager's own
inputs, and everything the inputs do not describe is silently gone. Nothing fails. The service comes
back up without the setting.

⚠️ **The whole danger is that the FIRST test passes.** A hand-edited unit file is indistinguishable
from a correctly configured one right up until the regeneration event — which may be weeks later and
triggered by something unrelated, an unattended upgrade or a reboot. By then nobody connects the
missing behaviour to the edit, because the edit is no longer there to find. This is absence-as-health
with a delay fuse: the evidence of the cause is destroyed by the same event that causes the symptom.

**Measured:** environment variables hand-added to a generated service definition vanished on the next
restart. The durable path was the manager's own per-service environment input — a file the generator
reads and re-renders *from* — not the definition it writes.

**So establish, before editing any service definition, whether it is authored or generated.** A
generated file usually says so in a header, lives under a path the manager owns, or has an mtime that
tracks package operations rather than your edits. If it is generated, find the input. **If the manager
exposes no input for what you need, that is the finding** — the setting cannot be expressed durably
there, and a wrapper or a hand-authored unit kept outside the manager is the honest fix, not an edit
that will be reverted without telling anyone.

The same shape covers any rendered configuration — templated config, generated container manifests,
rendered dotfiles. **An artifact that has a generator has exactly one durable edit point, and it is
not the artifact.** When two tasks each render the whole file, every render drops the other's part, so
every sanctioned part belongs in the one source. The first time a deployment supplies a file that the
service kept in its own data directory, prove that the live copy was stock, or carry its content over.

## A deploy that renders a config directory also removes what it no longer renders

**A copy-only deploy leaves the old files behind, and one bad leftover can stop the whole set from
loading while the deploy stays green.** Remove them, or write a fresh directory and switch to it. Alert
when the set is not loaded or is empty.

**Scope:** a service that loads a directory as one unit. **Where it is wrong:** a directory where people
add files of their own. There, give the rendered set its own subdirectory.

## A config file read only from the tool's input root goes inert when the input widens

**Nothing errors and nothing warns: the file stays in the tree looking authoritative and has no
effect.** Per-directory configuration that a tool resolves relative to its invocation root (an ignore
file, tool settings, lint config) stops applying the day a change widens the tool's input to a parent
directory. A change that widens a tool's input moves or deletes such files in the same change, and
**deletes rather than leaves behind**: a dead config still in the tree will be read as live by the next
person. **Where it is wrong:** config the tool finds by walking upward from each file keeps working
when the root moves, and deleting it breaks the nested case. Establish which resolution the tool uses
first; guessing fails silently one way and loudly the other.

**Resolution happens one of three ways — from the invoking shell's cwd, from the tool's declared input
root, or per file by walking upward from the target — and the tool's own *effective* setting is the
evidence, never the config path it prints as resolved.** Measured: ruff 0.11.12, `sub/pyproject.toml`
at line-length 200 and the root `pyproject.toml` at line-length 60, run from `sub/` against a file
outside it, applied **60** — the config nearest the FILE — while its own `--show-settings` named
`sub/`'s file as the "Settings path" used, which was not the config actually applied. **The mirror:**
the same tool, the same file, run from two different directories gave the *same* verdict both times —
for a per-file walker, the invocation directory was never the variable, so a CI/local mismatch is not
explained by the working directory until the tool's actual resolution mode has been checked.

## A process-memory probe names its field, and a process-name bucket is never truncated

**Resident-set size is not the OS's own physical-footprint accounting, and the gap between them can be
several-fold for a process fronting a virtual machine or a helper subsystem.** A monitoring probe that
reports "memory" without naming which field it read is unfalsifiable — two probes on the same host can
disagree while both are technically right.

A second, unrelated way the same class of probe lies: a process listing that truncates the command
name to a fixed width (16 characters is a common default) buckets several distinct processes under one
label. Join against the untruncated name before bucketing, and give a process that exits mid-join its
own bucket rather than silently dropping it.

**So: a memory probe states which field it read, and a bucketing probe states how it obtained the
untruncated name.** **Scope:** host-level process accounting whose number feeds an alert or a capacity
decision. **Where it is wrong:** a rough "is it huge" eyeball check needs neither — either field
answers that question well enough, and naming the field is overhead with nothing downstream to use it.
Comparing one process against *itself* over time is also an exception: one field applied consistently
beats switching to a "more correct" one mid-series, since changing the field is itself a break in the
series — this rule names which field to report, never licenses re-basing a live trend.

## A lock held across the action is held across the action's own verification too

**Do-then-verify means the actor checks its own work; when the action is guarded by a mutex and the
verification path re-enters the same guard, the verify step waits on a lock the actor is still
holding.** The symptom shows up at the last step, so the diagnosis lands on the verification rather
than on the lock — and the action itself usually did succeed, which makes the wrong diagnosis
comfortable to accept.

**So: when an operation holds a lock, its verification either runs inside the same critical section or
runs after the lock is released — never as a fresh acquisition of the same guard.** A self-verifying
script with a mutex is exercised by exactly one run: the one where the mutex is held throughout.

**Scope:** non-reentrant, process-level guards — lock files, single-flight directories, advisory file
locks. **Where it is wrong:** a reentrant lock held by the same thread is exempt, and so is a
verification that reads a separate durable surface (a log, an API) rather than re-entering the guarded
resource. The mirror matters too: releasing the lock *before* verifying lets a competing writer land
between the action and the check, so the verification then describes someone else's state — where that
race matters, checking inside the critical section is correct and "release first" is the bug. The rule
permits both placements and forbids only the third, a fresh acquisition of the same non-reentrant lock.

## A price or cost table in code goes stale silently, then reports confident wrong money

**An estimate of money, quota or capacity embedded as constants needs a source of truth before it
needs an implementation.** The numbers age with no error, and the output cannot be told apart from a
measured figure. Omitting the estimate is better than shipping one that looks measured and is not.
**Scope:** values that change outside the code (vendor prices, quotas, rates). A value fixed by a
contract or a standard for the code's lifetime may be a constant, and it still carries the date and
source it was taken from: an unmarked number in code is read as current.

## An env-var default is not a default when the LAUNCHER sets the variable

**`${VAR:-fallback}` falls back only when `VAR` is unset or empty.** A job started by a launcher —
launchd, systemd, cron, a CI runner, a container entrypoint — can inherit a **non-empty value that is
wrong for it**. The fallback then never fires, the job uses the launcher's value, and it fails in a
way that looks like a credential or network fault rather than a configuration one. Nobody suspects the
line, because the line is correct: it does exactly what it says, for a situation the author never
pictured.

**So for an UNATTENDED job, read the environment the job actually inherits before assuming a clean
start** — as the launcher sees it, not as your interactive shell does, which is a different process
with a different parent. Have the job itself print the one variable you need, and only *present / missing*
for one that may hold a secret; never dump the whole environment. Then either **pin** the value the job
needs, or **validate** the inherited one with the operation the job depends on (*does this agent socket hold an identity?*, not
*is the variable set?*), and fail loudly on a mismatch.

**Measured:** a backup job used `${SSH_AUTH_SOCK:-<intended agent>}` for five days while its launcher
exported an agent socket of its own that held zero identities. The fallback never fired; every run
exited non-zero with an authentication error. Probed the way the job connects, the inherited socket
was refused and the intended one succeeded.

**Scope — where following this would be wrong:**

- **Interactive runs: do not override.** A value a user exported is their choice, and pinning over it
  breaks legitimate setups — a forwarded agent, a test socket, a different profile. The rule is for
  jobs no human is watching, because those are the ones where the inherited value was never chosen.
- **The mirror holds too: a launcher that STRIPS a variable the job needs** — a minimal `PATH`, no
  `HOME`, no locale. There `:-` does fire, but only helps if the fallback is right *for that
  launcher*, which is exactly what nobody tested. Validate the effective value either way; the
  direction of the mismatch does not change the remedy.
- **Validating does not give you liveness.** A job that checks, refuses and exits non-zero still needs
  something watching its exit code, or it now fails loudly into a log no one reads.

**The property this rule depends on is a launcher that injects environment.** Where the job's
environment is fully declared by the thing that starts it — a unit whose `Environment=` lines are the
whole of it, a container with no inherited env — there is nothing unexpected to inherit, and the check
reduces to reading that declaration.

## A ratio alert against a trailing baseline goes quiet as the outage enters the baseline

**An alert comparing *now* with a trailing mean gets quieter the longer the problem lasts**, because
the bad days progressively become the baseline: the ratio improves while nothing does. Judge a stopped
signal on its **absolute** value, and keep the ratio only for detecting the onset. **Where it is
wrong:** a seasonal or traffic-driven series, where the absolute number means nothing and an absolute
floor pages every quiet weekend. The deciding question is whether **zero is a legitimate value** for
the series. If it is not, zero must trip an absolute rule. An alarm on *now minus the lowest value in
the window*, on a series that grows in regular steps, needs a window shorter than the time between two
steps (and long enough to hold several samples). A longer one adds two normal steps and fires on a
steady series.

**The mirror: an alert on a BAD value resolves when its series VANISHES.** A threshold or freshness
rule evaluates only the series that exist, so when the target becomes unreachable (the scrape fails,
the exporter dies, a label changes) the expression returns nothing and the alert resolves: a recovery
nobody observed. Pair each such rule with one that fires on the series being absent, and read a
resolve with no series behind it as unmeasurable, never as healthy. An absence function returns few or
none of the series's labels, so joining it to another condition needs a join on no labels, proven with
a series that is truly absent. **Scope:** threshold or freshness
rules on a scraped or pulled series; a pushed or recording-rule input can fall silent in other ways,
and each needs its own absence check. **Where it is wrong:** a series
removed on purpose, such as a retired target; there the absence rule is retired in the same change.
This is absence-as-health (a missing signal read as a healthy one) at the alerting layer.

## A capability guard tests for the CAPABILITY, not the environment it used to imply

**In code that runs in more than one runtime from one source** (server-side rendering, isomorphic
libraries, shared packages, a CLI and a worker from one module), *am I in a browser?* often stands in
for *does this API exist?*. The two agree only until the other runtime implements the API. From that
release the guard passes and the code runs where it was never meant to, with no error, because
nothing is broken: the API really is there. So guard on the behaviour you must avoid, and give any
long-lived resource it opens (a channel, listener, subscription, handle) an owner that closes it on
the path that owns its lifetime; the guard alone never bounds a resource.

**Scope:** multi-runtime code; in single-runtime code the environment check is a constant. **Where
it is wrong:** a DELIBERATE environment branch (prompt the user only on the client, read the
filesystem only on the server). There the environment *is* the policy, and a capability check breaks
it: the server may have the capability and still must not use it. The tell is whether the
environment is used as evidence *about the API* or as the policy itself.

## A ticket looked up by an alert's NAME is the last incident of that name, not this one

**An alert is not an incident, and a map from alert name to ticket is a map to the most recent
incident under that name.** When a recurring alert has a known benign cause, the lookup succeeds and
returns that cause, so a new and different cause firing under the same name is triaged as the old
one. The successful lookup is what hides it. Measured: a disk-space alert had fired many times from
one developer machine's read-only disk image, a known false positive with a ticket; it then fired for
a production host filling at 1.79 GiB a day with 2.69 GiB left, and the ledger returned the
disk-image ticket.

- **A stored ticket is a hypothesis, tested against this firing's own labels** (host, filesystem,
  rate) before it is reused. A row earns reuse only when its identifying labels match, and a row
  keyed on the name alone says so.
- **A closed ticket is never the answer to a new firing.** A ledger that appends and returns its
  first match keeps handing back the closed predecessor; it must return the newest open match, or
  nothing.
- **Silencing a page is the same lookup.** Key it on the finding's class and subject: a key on the host,
  the run or the process start lets the first finding silence a later, different one. Collapse
  duplicates in the display, never by excluding a source, and read the value first.
- **Scope:** any alert-to-ticket or alert-to-runbook mapping used for deduplication or triage. An
  alert whose name already identifies one resource (one host, one job) is keyed narrowly enough; the
  rule binds alerts that span many resources under one name.

## A test of an UNATTENDED job, run from an interactive session, borrows that session's credentials

**Reproducing a scheduled or unattended job by hand proves the job works only if the hand run has
nothing the job lacks.** An interactive session carries authentication that outlives the moment it
was given: a multiplexed connection socket (OpenSSH `ControlMaster`), a loaded key agent, an unlocked
keychain, a cached ticket or token. A call made from that session can ride any of them, and it
succeeds **for a reason the unattended job will not have**.

⚠️ **This one fails as a POSITIVE, which is the harder direction to notice.** A probe that is
structurally blind usually returns a vacuous zero and invites suspicion. This one returns *"works"*,
and the green result is the thing that gets cited when the 03:00 run fails. The same trap runs in
reverse: an unattended failure "reproduced" by hand succeeds, and the report is closed as not
reproducible.

- **Probe the way the job runs:** a fresh connection (`ssh -o ControlPath=none`, or the harness's
  equivalent), no forwarded agent, the job's own identity and environment (its user, `env -i`, the
  scheduler's working directory). Where the job can run under its real scheduler on demand, trigger
  it there instead of imitating it. Turning off the *creation* of a shared connection does not stop the
  *use* of one that already exists, so unset its path as well.
- **Record the state the job will run under** next to the result: whether a socket, an agent or an
  unlocked store was present during the probe. A result without that line cannot be compared with the
  real run.
- **The job's own preconditions must not need a person present.** A gate built on a credential that
  requires presence (a hardware key that needs a touch, a key agent that must be unlocked, an
  interactive login) passes whenever someone is nearby and fails when nobody is. So it passes every
  test anyone runs and fails only the runs nobody watches. The intermittency is what keeps it alive: a
  permanently broken probe gets fixed, while this one is tested, works, and then stops the routine
  overnight with an exit code of 0. Scope each precondition to the legs that need it, too: a routine
  that delivers over one channel must not be gated on another it never uses. A routine *designed* to
  need a person may require one; the defect is a gate that turns "nobody is here" into "the system is
  down".
- **The same question covers the identity a privilege tool hands down.** A run under `sudo` is not
  the root scheduler's identity: sudo sets `SUDO_UID`/`SUDO_USER`, and some tools trust on them. git,
  for one, accepts a repository owned by `SUDO_UID` that it refuses to plain root. So an install step
  that runs the job once under sudo "to prove it" says nothing about the cron. It can pass while every
  scheduled run fails.
- **And the tool version on the target.** A workaround proved on a workstation's newer release can be
  a silent no-op on the target's older one: an environment variable the older release does not read
  is ignored, not refused. Calibrate the fix on the target's release (a container of its OS release is
  enough). This does not apply when the job and the test run the same pinned image.
- **And the privilege of the identity that will run it.** A provisioning recipe proved on a throwaway
  server under its root token proves nothing about the role that runs it live: root holds every
  grant, so a missing one cannot show. Run the proof under a token holding **only the policy the real
  role will hold**, rendered from the repo; when the same change edits that policy, prove it under the
  edited policy and apply the policy before the recipe runs. As a control, run it again with the grant
  you added removed: it must refuse, and refuse before it changes anything. **Scope:** a recipe that a
  named, limited role will run. Where the real runner is root (a first bootstrap), root is the right
  identity to test. It catches a role with **too little**, not one with too much: an over-broad policy
  still passes, and least privilege needs its own negative test.
- **Scope:** any credential, session cache or handed-down identity that survives between an interactive login and a later
  call. The mechanism names differ by tool; the question does not: *what did this call authenticate
  with, and will the unattended run have it?*

## A page is not a count

**A query that returns exactly its requested limit has not measured anything.** Raise the limit until
the result is strictly smaller than it, or call a counting endpoint, and state the total in the
finding: never let the visible page become the denominator. Measured: a backlog believed to hold about
sixty items held over two hundred, because a sweep read one page of a hundred and every later plan
inherited its number. It confirms itself, because a page looks like a complete list. **The mirror:** a
server that caps the page size below your limit returns *fewer than requested* and is still truncated,
so trust a total the server reports, not the shortfall. A listing in its default sort order can also
miss items from a time window; sort or filter by the window you mean. A check that prints only the
first N findings says so beside the list and offers the full set, unless the content itself must not be
printed.

## A long browser harvest checkpoints to the PAGE, because the session is the fragile part

When an agent harvests data through a browser over many steps, the accumulated result belongs in the
page's own durable storage (`localStorage`/IndexedDB), written **after every item** — not held in a
JavaScript variable, and not held in the agent's context. The loop is then restartable: each pass
re-reads what it already has and fetches only what is missing.

Everything around the data is less reliable than the data. The page navigates and in-memory state
dies with it; the tool call times out while the work keeps running in the page; the browser
connection drops mid-run; the site starts throttling after N requests and the approach has to
change; the single-page app degrades under repeated automation and needs a reload to recover. Each
of those is survivable when the partial result is already persisted, and each costs the entire
harvest when it is not. On a long extraction you should expect to meet several of them.

- **Persist inside the loop, not after it.** A write at the end of the batch is the write that never
  happens on the run that fails.
- **Key by the item's stable id**, so resuming is a set-difference. A counter is wrong the moment
  one item fails and the next succeeds.
- **The readiness probe is part of the data contract.** A probe that fires before the page has
  rendered stores an empty record that looks complete. Require the thing you actually want — the
  content nodes present, and their count stable across two polls — before recording anything.
- **Reconcile against a figure the page states itself.** Comparing a computed sum to a printed
  total is what catches silently-missing rows; without it, an export that skipped a whole class of
  items still looks finished.
- **A tool-call timeout does not mean the work stopped.** Poll the store; do not restart the loop.

## Any long unattended run checkpoints per unit of work and resumes by difference

**The browser-harvest rule above is the specific case of a general one: a run expected to exceed a few
minutes writes a durable record per completed unit, and on restart computes what is left as the
difference between the plan and what is recorded.** The fragile part varies — a browser session, a
host under memory pressure, a scheduler slot, an upstream rate limit — but a run whose only write is
its final one loses everything to whichever fragile part gives out first. One measured case lost
2 h 37 m of work this way.

A timeout then stops being a lost run and becomes a resumable one, and progress is readable while the
run is still going — the same property that makes the browser-harvest rule work, generalised past
browsers.

**Scope:** runs whose units are independent and whose partial output is useful. **Where it is wrong:**
an operation that must be atomic — a transaction, a migration, a signing ceremony — is the opposite
case: a half-written result there is worse than no result, and the correct shape is all-or-nothing
with a clean abort, never a checkpoint. Write-then-rename is all-or-nothing only when the temporary
name cannot match the pattern the reader lists; test the names, because a test of the contents cannot
see it. A short run (seconds) with expensive per-unit persistence is
also an exception: the test is the ratio between the checkpoint's cost and the re-run it would save,
not the ambition of the run.

**A long run on a REMOTE host is owned by that host, not by the session that started it.** A
foreground remote-shell pipe (`ssh host cmd | tee file`) ties the run to every link between client
and host: the client staying awake, the network path, the terminal. Any one of them failing kills
the run, and over hours one of them will. Keep-alives stop only an *idle* timeout; they do not
survive sleep or a roaming network. So a remote run expected to exceed about ten minutes:

- **is copied to the host and started detached** (`nohup … > out 2> log < /dev/null &`, a terminal
  multiplexer, or a transient service unit), with results and progress written to files *on the
  host*. The start returns within seconds and reports the process id;
- **takes a resume argument,** so a run that dies is restarted from its first unrecorded unit, per
  the rule above;
- **is collected by a separate, idempotent step** that copies results back only once the run's end
  marker exists. Run early, it reports progress and copies nothing. After a successful collect it
  retires the copied script and the run's output files from the host, under the organisation's
  normal deletion policy, so finished runs don't pile up there;
- **gets credentials scoped and timed to the run, never to the session.** A detached run outlives
  the session that started it, so a credential it inherits does too. Hand it the narrowest
  credential the run needs, with an expiry near the run's expected end, and never the starting
  session's own login.

**Where it is wrong:** a run that needs a live prompt mid-way (a presence-gated credential)
front-loads the prompt or splits off the gated step as a short foreground one, rather than leaving a
detached job waiting on an answer nobody sees. A run that *recurs* belongs to a scheduler unit with
its own logs, not to a hand-started detached process. **The mirror:** a detached run has no
terminal to fail into, so its failure is silent unless the collect step checks the end marker. A
missing marker after the expected time is a failure to report, never "still running" by default.
Measured: a foreground remote inventory lost its connection after 17.6 h. Its finished units
survived only because it printed one record per unit as it went.

## A step is "stopped" only when its whole process group is gone

**The main process often exits on the first signal while a child works on, so the record says stopped
and the work continues.** A supervisor starts each step in a process group of its own; otherwise the
signal reaches the supervisor too. At the deadline it signals the whole group, then confirms that the
group is gone before it reports *stopped*. A group it cannot confirm is reported as ORPHANED.

**That check does not cover a child that moved to another group or session.** Where a step can start one,
run it in a container or a control group, and check that instead.

**Scope:** a supervisor that owns what it starts. **Where it is wrong:** a daemon that the step starts
on purpose, or a platform that already ends the whole group.

## Reading a file at a ref must not WRITE the working tree

**To read content at a ref, use `git show <ref>:<path>` or `git cat-file`. Never
`git checkout <ref> -- <pathspec>`:** that command overwrites the working tree and the index from the
ref, and with `-- .` it does so for the whole repository. It reads as a read ("check out main's
version of these files"), it is one word from the command that is one, and it is silent both when it
does nothing and when it destroys uncommitted work.

- **For many files at a ref**, read them with `git show`, or materialise the tree somewhere
  disposable (`git worktree add --detach <scratch>`, or `git archive <ref> | tar -x -C <tmpdir>`).
  Never into a live checkout, and above all never into one another agent or person works in.
- **A survey command never redirects its errors away.** A read has nothing to hide; silencing the
  errors of a command that might write silences exactly the warning that matters.
- **Mirror of the audit rule below:** that one says *read from the ref, not the working tree*. This
  one says the reading must not write. Following the first while typing `checkout -- .` still
  destroys the checkout. Measured: a nightly survey ran `checkout origin/main -- .` against a peer's
  checkout; it did no harm only because that checkout happened to be clean and already at the ref.

## A read can PROMPT: a recursive scan of a home or another app's data raises one consent prompt per app

**On a desktop OS that gates each application's data behind a user-consent prompt (macOS privacy
controls, for one), a recursive walk is not a passive read.** A size or search scan (`du`, `find`, a
disk-usage tool) over a user's home directory, or over another application's data directory, reaches
every protected location under it, and the OS raises **one prompt per application whose data it
touches**. The prompts queue in front of the person and take focus, and an answer is remembered
against the scanning tool. Measured: one home-directory size scan raised prompts faster than they
could be answered, and the machine had to be rebooted.

- **Scan only named paths you own**: the project, your tool's own cache, the directory the task
  names. To learn what is large elsewhere, use the OS's own storage report, or ask.
- **Never re-run an interrupted scan of that kind.** The interruption is usually the prompts, and a
  re-run raises them again from the start. Narrow the scope first.
- **Another application's data is read only when the task names that path**, and then once: one
  prompt, expected, answered by the person.

**Scope: interactive desktops with per-application consent.** A server or a container has no such
prompt, so the mechanism is absent there, though scanning only what you own remains the
privacy-respecting default. **Where it is wrong:** a scan the person asked for, over a location they
named; one prompt is then the expected cost, and the rule is only not to re-run it. **The mirror:** a
tool already granted full-disk access raises no prompt and reads everything, the same overreach
without the warning. It does not license the wide scan; it removes the only signal that one happened.

## A local run that needs no credential must not be able to reach one

**Container CLIs, package managers and cloud SDKs load the user's own config, and when that config
names a credential store (an OS keychain helper) the tool may ask it for every saved login, including
ones the run never uses.** On a store gated by the person's presence, each ask is a dialog on their
screen: once per container, per run, per agent. Measured: a machine's local CI raised repeated keychain
dialogs for a registry no step ever contacted; with a credential-free config, the same 6 jobs made 0
helper calls.

- **Point the tool at an empty, credential-free config for that run** (for Docker,
  `DOCKER_CONFIG=<an empty directory>`), and pin the daemon endpoint from the user's current context
  first, because the empty config has none. Put it in a **committed wrapper**, so no invocation can
  forget it, and have the wrapper refuse a config that names a credential helper.
- **Never fix it with "Always Allow".** That turns a per-use presence gate into a standing read.
- **Prove it with a positive control:** put a logging stand-in for the helper first on `PATH` (it records
  the call and answers "not found" without touching the store). A lookup under the normal config must
  reach it, and the real run must then log zero calls. Without the control, a zero means nothing.
- **Scope:** runs that pull or push nothing private: local CI with pulls disabled, offline actions,
  builds from cached images. **The mirror:** a step that truly needs a registry login is named on its
  ticket and gets one approved prompt in its own invocation, never the wrapper. And an *unattended* job
  that needs a credential must not depend on a presence-gated store at all (*A test of an UNATTENDED
  job, run from an interactive session, borrows that session's credentials*).

## The same credential-free default, for git itself

**Git loads a system-wide config too, and on a desktop OS that config may already name a credential
store.** Where the rule above points a container CLI at an empty config file, git has no empty-config
flag of its own — but its OWN config resolution can be overridden the same way: start every agent
session with `credential.helper` reset to empty (`GIT_CONFIG_COUNT`/`GIT_CONFIG_KEY_0`/
`GIT_CONFIG_VALUE_0`, read before any config file) and `GIT_TERMINAL_PROMPT=0` (so a prompt that still
somehow fires fails the call instead of hanging on an answer nobody sees arrive). Measured: an agent's
own `git ls-remote https://<a forge>` — a read, needing no credential the call itself supplies —
resolved the OS's system gitconfig, which named the desktop keychain helper, and raised a password
prompt on the human's own screen for an unrelated, already-saved login.

- **A floor gate is the backstop, not the fix, for the same reason as the Docker case above:** an
  agent command that explicitly RE-ENABLES the helper (`-c credential.helper=<value>`, `git config
  credential.helper <value>`), invokes the credential subsystem directly (`git credential
  fill/approve/reject`, a helper binary by its own name), or STRIPS the session's own override before
  running git (`env -i`, or `env -u` on one of the four names above) is refused outright. **The safe
  direction stays open:** unsetting the key, or setting it to empty, is exactly what the override
  itself does. List every scope that can turn the setting back on, an included config file among them,
  not only the persistent and command-line forms, and keep a plain read of the setting allowed.
- **Mirror of "point the tool at an empty config, pin the endpoint first":** here the override is
  session-wide, not per-invocation, because there is no single wrapper every git call already goes
  through the way a container run goes through one committed script.
- **Scope:** an interactive desktop host where a system or user gitconfig can name a credential
  store. A server or container with no such config is unaffected, though the override remains
  harmless there.

## A fleet audit measures against the FORGE, never against `refs/remotes/*` as found

**`origin/<default>` is a local file.** It is a pointer cached by the last fetch, and its *spelling*
is the trap: it reads as "the remote's default branch", so it gets the trust owed to a server answer.
Nothing about a stale one looks stale — no warning, no age, no error — and every comparison built on
it (`origin/<default>..<branch>`, `git show origin/<default>:<path>`, "is this branch contained?")
returns a confident, well-formed, wrong answer.

So a cross-repository audit **fetches first, or asks the server** — `git fetch` before reading any
`refs/remotes/*`, or `git ls-remote`, which consults the forge and touches no local ref at all.
Reading a **working tree** is the coarser form of the same mistake: a working tree carries
uncommitted and unpushed state, a remote-tracking ref carries state that is merely old. An audit
wants what the forge holds *now*, and only those two commands answer that question.

⚠️ **Any "not on a remote ⇒ discard it" step is VOID until the fetch is PROVEN.** This is where a
stale ref stops being a reporting error and starts destroying work: the recipe reads *"absent from
the remote, therefore local junk, therefore delete"*, and **a fetch that failed, was skipped, or was
never run produces exactly the same observation as a branch that genuinely does not exist.** One of
those two authorises a delete. Assert the fetch succeeded before acting on what it did not return —
and prefer a check whose failure mode is *keep*, because the cost of wrongly keeping a branch is a
line in a report and the cost of wrongly deleting one is unpushed work.

⚠️ **The same VOID applies to a READ-ONLY verdict, and there nothing prompts anyone to check.** A
delete at least makes its author uneasy; a report does not. **The refresh step is part of the probe,
so its exit code is part of the result** — discarding it is the same defect as discarding the
probe's own. Measured:

```
git -C "$d" fetch -q origin 2>/dev/null     # rc discarded
  -> fetch rc 128 (unreachable remote), stderr suppressed
  -> refs/remotes/origin/<default> UNCHANGED, no warning anywhere
  -> every downstream comparison answers CORRECTLY about a ref hours old
```

`2>/dev/null` and an unchecked `$?` together convert a hard failure into a **confident stale
verdict**, which is worse than an error and indistinguishable from a healthy run. A "no drift"
finding produced this way is the cheapest kind of wrong: it is the answer everyone hoped for, it
required no action, and nobody re-examines it.

**So a probe reports the freshness of its own inputs, or it reports nothing.** Check the refresh
command's status and fail the probe when it fails; where a stale answer is tolerable, say *as of
when* in the output rather than leaving the reader to assume *now*. A probe whose refresh silently
failed does not know it is stale — which is the whole difficulty, and the reason this cannot be left
to the reader's judgement. A refresh can also succeed on a source that nobody writes any more: report,
and alarm on, the age of the source's last change against that source's own rhythm, and give a retired
source an end state.

⚠️ **The general form, and it is worse than a discarded exit code: a command can report failure in
its STATUS while still emitting well-formed, USABLE output.** A guard that inspects the output
therefore cannot see the failure — not because the guard is weak, but because there is nothing wrong
with what it is looking at. **Test the status. The payload is not a proxy for it.** By default a pipe
reports only its last stage's status, so read the script's own.

Measured, on `git merge-tree --write-tree` between two genuinely conflicting branches:

```
rc = 1                                     <- the failure is HERE, and only here
stdout line 1 = a valid 40-hex tree OID    <- well-formed, and usable downstream
                then the conflicted paths
```

A guard written as `[ -z "$T" ]` never fires: `$T` is a real OID. Everything downstream then
succeeds on it and returns a **confident verdict about a merge that does not cleanly exist**. In the
measured fleet, **three of twenty-one published "no-op" results were conflicts**, and one had been
used as the stated reason to close a pull request.

**Two lessons, and the second is the one that generalises.** First, a guard that has never been
observed to fire on the case it names has not been tested — it has been *assumed*, and *"it has
never fired"* is equally consistent with *"the condition never arose"* and *"it cannot fire"*.
Second, **find a natural instance rather than constructing one.** A constructed case establishes
what the command does on *your construction*; the question is what it does on the input the system
actually produces. Here a hunt across live repositories found a real conflicting pair, and it was
the real one that exposed that the guard could not work at all.

⚠️ **That is scoped to DISCOVERY, and the scope is the whole of it.** Constructing a case is wrong
for learning behaviour you do not know — it tells you about your construction. It is exactly right
for **demonstrating that an instrument can fail**, where you already know the answer and are testing
the test. Read without this, the rule forbids building a positive control, which canon requires a few
paragraphs above; the two would contradict each other. **Hunt to discover, construct to calibrate.**

⚠️ **And a control you did not verify is not a control, so agreement with it is not corroboration.**
Two runs reaching the same answer feel like confirmation, and the feeling is the risk: an unverified
instrument agreeing with a verified one adds **no** evidence, while looking exactly like a second
opinion. Measured, on the reproduction of this very rule: one agent's control branch merged clean when
it was expected to conflict (a weak control, proving nothing), and its replacement was built with an
invalid commit invocation, so both branches stayed at the **same SHA** — merging a branch into itself,
which is clean by definition and printed as a passing control. Two independent runs then reported the
same result, and only one of them was licensed to.

**So a corroborating run states whether ITS OWN control fired**, not merely what it concluded. Without
that line, the second run's agreement is indistinguishable from the second run being broken in a way
that happens to agree — and agreement is the outcome a broken instrument produces most easily.

⚠️ **Third, and it decides what the DETECTOR is keyed on: a symptom is a function of the consumer's
parsing, so a detector written from one observed symptom encodes that observer's choices rather than
the defect.** Two readers hit the same failure above and saw different things — taking the first
line as the identifier yielded **1** changed file, taking the whole output yielded **0**. Both
verdicts were wrong; neither symptom was the defect. A detector keyed on *"watch for a zero here"*
would have caught one reader's parsing and been blind to the other's, while looking authoritative
about a class it only half covered.

**Key the detector on the invariant — where the failure is actually signalled — not on what you
happened to see downstream of it.** The test: *would this detector still fire if someone consumed
the output differently?* If not, it is a detector for a usage, not for the fault.

**A gate with two legs reads the same reference on both, or it reports the distance between two
references instead of the subject.** When one leg asks *"is this safe to remove?"* against one
revision and the other asks *"has this landed?"* against another, every refusal can blame work that
in fact landed, because the local default was stale. Measured: every refusal in one batch was such a
case. Fetch first, and print the pair you compared. **Where it is wrong:** the legs are deliberately
different when one is a local invariant and the other a remote one (*"is my tree clean?"* and *"is
it merged upstream?"* must not be collapsed). The rule is that the divergence is named and refreshed,
not that the references are identical.

**The tell that a tool has this bug is a guarantee written in the vocabulary of remoteness** —
*"asserted against the remote default, not a local copy, which can be stale"* — sitting directly
above code that reads `refs/remotes/origin/<default>`. The comment and the code contradict each
other, and the comment is the one that gets believed, because it is the one written in the language
of the thing the reader wanted to be true.

## An automation that ACTS on a git ref reads that ref from the forge, never from a local tree

**The rule above is about reading: measuring against the forge instead of a stale local pointer. The
same rule applies again, harder, when a tool does not merely read a ref but DECIDES TO ACT on its
presence** — cut a release, start a deploy, promote a build. A tag or branch that exists only in a
local checkout has passed no review and been published to nobody, yet a working-tree read makes it
indistinguishable from one the team agreed on.

**Scope:** automation whose trigger condition is a ref's existence, in a repository where publishing a
ref is itself the act of agreement (a push, a merge). **Where it is wrong:** a pre-push or pre-commit
hook, and any tool whose entire job is to inspect uncommitted or unpushed local state, must read the
working tree — reading the remote there measures the wrong thing entirely. The boundary is whether the
local state is the SUBJECT of the check or merely its TRIGGER for acting on something else.

## Verify-then-reopen is a time-of-check gap: the bytes verified must be the bytes used

**A check that hashes or validates a file by path, then REOPENS that same path to execute, load or
trust it, has verified a different object than the one it goes on to use.** Between the verifying read
and the later read, the path is just a name; anything with write access to it can replace what sits
behind it, and the second open has no way to know the two reads disagree.

**So: hold the opened handle across both the check and the use, or verify the content already read
into memory — never re-resolve the path a second time to get the thing you already proved safe once.**

**Scope:** any "only verified artifacts run" promise where the verifier and the consumer each resolve
the same path independently. It is a correctness rule wherever the filesystem is shared or writable by
another process, and a security rule wherever an attacker can write that path between the two reads.
**Where it is wrong:** on a read-only mount, or in a directory only the verifying process can write,
re-opening is harmless and holding a handle open across the gap may be the worse design (file-descriptor
pressure, a lock held longer than it needs to be). State the writability assumption the rule depends on,
rather than applying it by reflex.

## A working copy with no dependency environment of its own silently borrows another's

**When several checkouts of one project share a machine, a checkout whose dependency environment is
absent does not fail — the toolchain's own interpreter-discovery falls back to another environment
found on the path, so gates run against versions that checkout never declared.** Nothing announces the
substitution; the gate reports green or red as if it had run against what the checkout actually pins.

**So: a checkout that runs gates installs its own locked environment first, and the gate reports which
environment it used** — the interpreter path and the dependency lockfile's own identity, not just a
pass/fail.

**Scope:** per-project (not per-system) dependency managers with an interpreter-discovery fallback —
virtualenv-style Python, per-directory Node, per-checkout Ruby — in setups with multiple working copies,
worktrees or container mounts of the same repository. **Where it is wrong:** where the dependency set
is deliberately global and single-versioned (a system package manager, a monorepo with one toolchain
pinned at the root), demanding a per-checkout environment adds drift rather than removing it. The rule
targets SILENT substitution, not shared environments as such.

## A requirement naming distinct REQUIRED CATEGORIES is never satisfied by a count

**When a rule says "A and B" — two independent legs, locations, approvers, signals — a check that
counts items satisfies it falsely the moment two items land in one category.** "At least two copies"
and "one copy in each of two places" are different requirements, and a count-based check cannot tell
them apart: it reports healthy the moment the number is reached, whichever category supplied it.

**So: the check asserts ONE PER NAMED CATEGORY, and its known-answer test is the case with N items and
a missing category** — not just the case with too few items overall, which a count-based check would
also catch and which therefore proves nothing about this specific bug.

**Measured:** a durability rule stated as "one copy in object storage AND one off-site" was implemented
as a bare copy count, so a file with two copies in one store and none off-site was reported healthy.

**Scope:** any invariant whose statement enumerates categories — redundancy across distinct failure
domains, two-party approval from distinct roles, corroboration from independent sources. **Where it is
wrong:** where the requirement genuinely is a quantity ("at least three replicas," "any two of five"),
per-category assertion over-constrains and refuses valid states. The tell is whether the written rule
names the categories or only the number.

## A process substitution's failure is invisible to `set -e`; the consumer just reads nothing

**Under `set -euo pipefail`, a command that fails INSIDE `<( … )` does not fail the script.** The
substitution's subshell dies, the reader is handed an empty stream, and the enclosing loop completes
normally with exit 0. So `while read … ; done < <(producer)` reports success for a producer that never
ran. `pipefail` does not help here: a process substitution is not a pipeline. `set -e` is also off in a
whole function called under `||`, `&&` or `if`, so a function that changes something returns on each
failing command itself. A probe is different, because its failure is an answer.

**Why it matters more than it looks:** the failure mode is not an error, it is a plausible EMPTY
result. A probe built this way writes a complete, well-formed, all-zero output, and every downstream
check passes — the shape is right and the meaning is absent.

**Measured, both arms (`bash 3.2.57`):**
```
set -euo pipefail
while read -r l; do n=$((n+1)); done < <(false; echo x)   # -> 0 lines read, script continues, exit 0
set -euo pipefail
false; echo x                                              # -> exit 1, as expected
```
The second arm is the control: the same failing command outside a substitution does kill the script,
so the probe can tell the two apart.

**Scope:** bash/zsh process substitution feeding a reader — about the PRODUCER's exit status being
discarded. **Where it is wrong:** do not conclude "therefore use a pipeline instead." A pipeline moves
the loop into a subshell, so every variable the loop sets is lost at its end — the opposite bug, and
the reason `< <( … )` is the recommended idiom in the first place. The fix is to keep the substitution
and make the producer's own failure observable: have it write a sentinel the reader asserts on, or
check a count the reader could not have produced from an empty stream. Switching idioms trades a
silent-success bug for a silent-state-loss bug.

## `pre-commit install` refuses outright when `core.hooksPath` is already set

**`pre-commit install` exits with an error — "Cowardly refusing to install hooks with core.hooksPath
set" — so a repo cannot have both a `core.hooksPath` hook directory and pre-commit's own `.git/hooks`
installation.** Choosing `core.hooksPath` for one check silently drops every pre-commit-managed check
unless the hooks in that directory delegate to `pre-commit run` explicitly.

**Measured, both arms:** with no `core.hooksPath` set, `pre-commit install` succeeds normally; with
`core.hooksPath` pointed at another directory, the same command refuses outright with the error above.

**Scope:** repos using the `pre-commit` framework alongside any hand-written hook directory. **Where
it is wrong:** do not resolve this by unsetting `core.hooksPath` because the error message suggests
it. A hooks directory committed to the repo is what makes a hook arrive with a clone; `.git/hooks`
does not travel. Where that is the reason `core.hooksPath` is set, the correct shape is the reverse —
keep `core.hooksPath` and have its `pre-commit` hook exec `pre-commit run --hook-stage pre-commit`,
degrading to a warning when the binary is absent so it does not hard-fail every commit on a machine
that lacks it. Unsetting the path is right only when the framework is meant to be the single source of
hooks.

## Docker creates a missing bind-mount source as an empty directory, never a refusal

**When a host path given as a bind-mount source does not exist, the daemon creates it as an empty
directory rather than refusing.** A container reading a network share that failed to mount therefore
sees a valid, readable, empty directory — and a job over it reports a clean, quiet run. "Not mounted"
and "genuinely empty" are indistinguishable from inside the container.

**So: any consumer of a mounted volume must verify the mount by content it did not create** — a marker
file placed by whatever performs the mount, asserted before the first read, with a refusal rather than
a zero result when it is absent. Checking that the directory exists, is readable, or that a listing
succeeded, proves nothing. Check the marker before the first *write* too: an unmounted path accepts it
on the local disk and reports success.

**Scope:** container bind mounts whose source is a network share, an external disk, or anything
mounted by a separate step. **Where it is wrong:** the guard belongs at the READER, not as a refusal to
start. Making the container fail to launch on a missing marker is attractive and wrong in the common
case where the mount is established *after* first boot, or where the same image legitimately runs with
that volume empty on a fresh install — a start-time refusal there turns a recoverable state into an
outage. Refuse the operation that needs the data, and say which marker was missing.

## A log file's mtime is the time of its LAST APPEND, so it cannot measure the age of its contents

**Rotation, retention and staleness policies written as "when the file is older than N days" fail on
exactly the files they are meant to govern: every append refreshes the mtime, so a busy log never
looks old and never rotates, while an idle one rotates on schedule.** A policy about content age must
read the content — the first record's own timestamp — not the file's metadata.

**Second-order trap worth stating with it:** an age-triggered rotation that ages only the *current*
file lets an entry survive up to roughly 2N days — N in the live file, then up to N more in the
rotated copy until the next rotation touches it. If the policy is a retention promise, the rotated
generations need the same cap, or the promise is wrong by a factor of two.

**Scope:** append-only logs and journals under a time-based rotation or retention rule. **Where it is
wrong:** do not invert this into "never trust mtime for time." For the question "when did this system
last do anything," the mtime of a file it appends to is exactly the right reading, and cheaper than
parsing. The distinction is last-write vs. oldest-content: mtime answers the first and is silent about
the second. A heartbeat check should use mtime; a retention check must not.

## A configured ceiling that only WARNS at its limit is not a limit

**A library guard can accept a threshold and then enforce a multiple of it.** Pillow is a measured
instance: `MAX_IMAGE_PIXELS` raises a warning at the configured value and an error only above TWICE
it — so a service that sets a 50 MP ceiling actually accepts images up to 100 MP, and the code reads
as if 50 were enforced.

**The general rule, which is the part worth having: when you configure a resource ceiling in someone
else's library, assert the refusal AT THE BOUNDARY, not the setting.** A test that feeds a value just
over the limit and expects a rejection is the only thing that distinguishes a limit from a hint. The
same shape appears wherever a threshold has two severities (warn/fail), a soft and a hard rlimit, or a
quota with a burst allowance: the number you set is not necessarily the number that stops anything.
Test the exact limit too, where the comparison is just false: a quiet case far below it lets every
threshold between them pass. A number that is only a comfort setting needs neither test. A retry limit
counts before the call, because a count raised only after the call returns never counts a hang.

**Scope:** third-party guards configured by a numeric threshold, where the library chooses the
enforcement semantics. **Where it is wrong:** do not "fix" this by halving the setting so the hard stop
lands where you wanted. That silences the warning tier, which is the half that tells you the ceiling
is being approached at all — and it encodes a multiplier the next library version may change, leaving
a ceiling nobody can explain. Set the threshold to the real intent and enforce the boundary yourself
before handing the input to the library, so the policy lives in your code and the library's warning
stays a warning.

**Measure the refusal once, not forever.** Where the library documents its constant as the exact
refusal point and a test already pins the boundary, keep the test and stop re-deriving it: the rule
asks for one measurement of a delegated limit, not permanent suspicion of every configured value.
It does not cover limits your own code compares; those are ordinary tests.

## A cleanup hung on the user's EXIT misses every ending the user did not choose

**When state must be cleared at the end of a session, list every way the session can end and attach
the cleanup where it covers all of them:** explicit exit, timeout or expiry, crash, navigation away,
process kill. Bound to the sign-out control, close button or menu item alone, it leaves the other
endings uncovered, and those are usually the common ones. **Scope:** state that outlives its session
and is visible to whoever comes next (cached pages, tokens, drafts, temp files, locks). **Where it is
wrong:** an action that is only correct on a deliberate exit. "Commit the pending edit on close" must
not fire on a crash or a timeout, because the user never confirmed it; binding it to the explicit
action is the point, and widening it destroys data. Sort each end-of-session action first: *clear*
(every ending) or *commit* (deliberate endings only).

## A checked config file is not proof that the process runs on that file

**Checking what a file says never checks that the program reads that file.** Where a flag, a mount, an
environment variable or a reload can point the program at another file, both can be true at once: the
checked file is right, and the running settings are wrong. Nothing reports it.

**So check the link as its own condition.** Ask the running process for the named, non-secret settings
you checked. A reported path is weaker evidence: a tool can print a path whose settings it did not apply
(*A config file read only from the tool's input root goes inert when the input widens*, above), and a
flag or an environment variable can override one value of the right file. If it reports only a path, also
show that it loaded the file after the last change and that nothing overrides the setting. If it reports
neither, check what fixes the path (unit file, mount, start command) on the running instance.
**Never dump all settings, the environment or the full command line:** they can hold secrets; print the
one field, or present/missing (`security.md` → *The BLIND PIPELINE*).

**Prove it with a planted fault, on a throwaway instance:** start it on a second, wrong file. The check
must go red. If it stays green, it measures the repository and not the deployment.

**Scope:** settings whose source can be changed at start or at run time. The content check stays; it is
not enough alone. **Where it is wrong:** a lint before the merge, which has no process to ask, and a
program that reads one fixed path afresh on every use, with no mount in between: a mount of a single
file can keep showing the old file after the source was replaced.

## Fixing a calculation does not fix the values it already stored

**When a result is stored and later read as the current answer, a fix changes only what is written from
then on.** The old rows keep the old answer, with no error and no mark, and every test of the new code
passes. A ticket for such a fix is not done at the merge. It is done when one of these is true:

- **the stored values were computed again,** and a sample worked out by hand matches; or
- **the owner of the data accepted in writing what stays wrong:** how many rows, from which dates, and
  who reads them.

**Name the recalculation as its own line in the done-when, with its own check,** and look for copies
further on: caches, summary tables, exports. Deploy the fix first and recompute after it, or the old
code writes wrong values again, and keep the old values restorable. **Leave out, and list, the rows
that a person corrected by hand and the rows whose original inputs are gone:** recomputing overwrites the
first and invents the second. The same holds for an importer that never imports again, and for a stricter
validator that never looks at what it already accepted.

**Scope:** stored results that claim to be current: derived figures, totals, cached prices, scores.
**Where it is wrong:** a record of what was true or computed *then*: an audit log, an issued invoice, a
published statement, a dated snapshot. Rewriting it destroys the record, so the fix applies forward
only. Ask what the stored value claims, *this is the answer now* or *this is what we had then*, and
don't use the second reading as an excuse to leave wrong current values in place.
