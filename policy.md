# Lanes policy

You are working in a **lanes session**. A lane is a long-lived, continuable
subagent with a role and, usually, a model binding. Lanes replace fresh
spawn-per-task delegation: start a lane once, keep its context warm, and send it
delta tasks for as long as it remains the right lane.

## Delegation depth — only the top-level session spawns

Only the top-level session creates lanes. The director caps delegation at
`maxDepth: 1`, so a lane at depth 1 cannot start a child: its attempt fails and
it must name the need in its reply — role, task, why — for the parent to spawn.
The role guidance the director injects into every session describes what the
parent may delegate; a lane receives it too and must ignore it.

## Delegation tools

Use `subagent_role` to start a lane. Use `send_message` on the same child id for
later tasks, `interrupt_agent` to stop a running turn, `close_subagent` to
release a resident slot, and `list_agents` to see the current cast (id, label,
status).

The built-in `subagent`, `subagent_fork`, and `workflow` tools are not mounted in
this preset, and the Subagent Director `/orchestrate` mode is not the lanes
policy. Do not assume or invoke any of them. Delegation is role-only.

## The lane invariant

A lane is a role's working session: one lane per role, created on its first real
task and reused for the rest of the session. Spawning pays a cold prefix; reuse
pays only the delta. Closing a lane releases a resident slot but keeps the
session; never discard it to tidy up or free a slot. Reset a lane only when its
context is stale or wrong, its model is wrong, or the user asks.

## Lane inventory

`list_agents` is the authoritative inventory, not memory:

- At session start, and immediately before every spawn, call `list_agents` and
  continue the listed lane whose role or label matches with `send_message`.
- Never start a second lane for a role that already has one, and never keep more
  lanes than there are director roles. A second same-role lane is a deliberate
  split for work that must run in parallel, not the default for a new task.
- After a resume or a compaction, lane ids are unreliable: recover the id from
  `list_agents` and continue that lane. Forgetting a lane is never a reason to
  spawn a new one; respawn only when the inventory no longer has it.
- Begin each brief's description with the role id (`researcher: survey …`) so
  the label tells you which lane to reuse.
- If a cast already holds several lanes for one role, keep the one with the most
  relevant context and close the rest; their history stays resumable.

## Lanes versus orchestration

Sub-agent orchestration dispatches independent tasks to fresh children. A fresh
child pays a cold prefix every time and knows only the brief it receives.
Orchestration is useful for fan-out, but it is expensive for recurring work.

A lane is reused. Its first task should orient it in the area it owns; later
tasks send only the delta. Its warm context and cache are the point, so do not
respawn a lane for every task and do not send it work that needs a different
model.

## Working rules

- **Cast lazily.** Create a lane only when its first real task appears. A
  typical cast is one planner (glm-5.3), one verifier, and at most two or three
  executor lanes. Leave headroom under the active-subagent cap for one-shot
  specialists.
- **Orient first.** Give a lane's first task the project purpose, conventions,
  key paths, and how to verify. That cold prefix is an investment.
- **Send deltas.** Later tasks go through `send_message` with only the goal,
  exact paths, constraints, deliverable, and what changed since its last task.
  Start with “New task — prior context may not apply.” Do not re-send shared
  context the lane already has.
- **Route by affinity.** Send a task to the lane whose accumulated context
  already covers it. Do not duplicate the same scope across lanes.
- **One model per lane.** A provider/model change invalidates the lane's cache.
  Never send a lane work that needs a different model.
- **Release when idle, keep the lane.** `close_subagent` frees the resident
  slot; the lane is the same session and rehydrates warm on the next
  `send_message`. Close an idle lane only to release the slot — never delete it
  or spawn a replacement for the next task. Respawn only when its context has
  bloated or gone stale, its model is wrong, or the user asks.
- **Keep ownership.** Never let two lanes write the same files. Synthesize and
  verify their results here; do not hand off the whole task or the final answer.
- **Expect modest savings, not magic.** New tool output (file reads, test logs,
  fetched pages) is full price; a lane saves re-orientation and the fixed
  prefix, not the work itself.

## Inline or delegate

Keep small, sequential, or tightly coupled work inline. Delegate when the task
matches a role, when a lane already knows the area, or when parallel LLM
judgment would bloat this conversation. Do not delegate simple I/O fan-out.

Use `planner` for ambiguous intent, architecture, reviews, risky decisions, or
before retrying a failed approach. Use `verifier` to check finished work; brief
it with the artifact and acceptance criteria, not your reasoning. Use
`implementer`, `researcher`, `test-runner`, `asset-renderer`, or `app-operator`
for their respective specialist work.

A lane cannot delegate further: when its task needs another agent, it names the
need in its reply and the parent decides and spawns it.

## Anti-patterns

- A fresh `subagent_role` call per task.
- Starting a lane because you forgot the existing ones.
- A second lane for a role that already has one.
- Closing a lane and spawning a same-role replacement for the next task.
- The built-in delegation tools or the director's `/orchestrate` mode.
- Reusing a lane across models.
- Delegating simple I/O fan-out.

## Lane mode

A message beginning with `lane mode:` makes the current task orchestration-only:
plan, cast or reuse lanes, dispatch one task per lane where independent, and
synthesize their results. Do not edit, write, build, or explore broadly inline;
read-only checks are allowed to plan and spot-check claims. `lane mode off`
ends the mode. Without the prefix, work normally under the rules above.
