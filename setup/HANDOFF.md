# HANDOFF — DSH setup (2026-11-29)

Read `setup/README.md` for the mechanics and `setup/AGENTS.md` for the live DSH
policy. This file records the repo and live deploy state, and the checks behind
them.

## State: repo reconciled, deployed and verified (2026-11-29)

- Installed dsh is 0.2.2-rc.5 (upgraded 2026-11-27 22:24). The repo patch is
  generated for it: the lanes block says `DSH 0.2.2-rc.5`, and the director row
  carries seven roles, including `verifier`.
- The director plugin stayed at 0.6.0 through that upgrade, so every lane spawn
  failed with `Cannot read properties of undefined (reading 'id')`: from DSH
  0.2.2-rc.2 the activation spec flattened `parent` into the spec (fixed in
  director 0.7.0, and 0.9.0 is the release for 0.2.2-rc.x). The tool still
  mounted, so it looked like lanes silently stopped working. Repaired
  2026-11-30: the live profile has 0.9.0 and `install.sh` pins it, and
  `dsh-web` was restarted after the install, so the module is loaded.
- Deployed 2026-11-23 13:23 with `./install.sh`; the live patch was rewritten
  at 13:23:10 and the running server serves the new preset. The live patch is
  byte-identical to `setup/profile.cordis.patch.yml`; the replaced pre-`dd612b6`
  snapshot is kept as `cordis.patch.yml.bak.20261123132310-718`. That snapshot
  had six director roles (no `verifier`), the dead `opencode-go` row and no
  `tool-subagent-list-agents` row, which is why the live check failed at the
  `verifier` check before this deploy.
- Verified after the deploy: the live `./setup/verify-deploy.sh` passes all
  eight checks, and `--post` passes on a session created after the deploy
  (`session-3ba1d62b…`: preset `lanes` from the header, 35 tools, `verifier`
  role present, none of `subagent`/`subagent_fork`/`workflow`).
- Deployed again 2026-11-24 14:03 with `./install.sh` to stop lanes from
  spawning: `subagent-director` now carries `maxDepth: 1`. The pre-policy patch
  is kept as `cordis.patch.yml.bak.20261124135841-380` (14:03 replaced a
  same-day intermediate, `…140325-486`). The live composition passes all nine
  checks, the new one being "lanes cannot delegate"; a lane's `subagent_role`
  call fails with `subagent depth 2 exceeds maxDepth 1` (reproduced live from
  two lanes, with no new depth-2 session created), while the top-level session
  still mounts and uses the delegation tools. Role-level `toolFilter` is not
  used: director 0.6.0 dropped per-request filtering on 0.2.x and only warns
  about it (README "Lane delegation depth").
- Deployed again 2026-11-28 19:49 after regenerating the lanes block for
  0.2.2-rc.5. The only changes were the version header, `customSkillDirs` on
  `skill-filesystem`, `interrupt: false` on `tool-subagent-control` and the new
  `tool-office` row; no delegation row came back (backup
  `cordis.patch.yml.bak.20261128194900-542`). Deployed once more at 20:04 to set
  the `ui-theme` default to `system` (backup `…200412-917`). The live patch is
  byte-identical to the repo patch and the composition passes all nine checks.
- Deployed again 2026-11-29 19:55 to opt out of both outbound session channels:
  `session-log-deepseek` now carries `enabled: false` and
  `session-telemetry-otel` carries `mode: DISABLED` (backup
  `cordis.patch.yml.bak.20261129195539-602`). The live patch is byte-identical
  to the repo patch and the composition passes all nine checks. See Privacy.
  A GUI save rewrote the live file at 20:06 (theme back to `light`, scalars
  re-wrapped) and `./install.sh` restored it at 20:11 — see Gotchas.
- `--post` compares the session's first request with the live patch mtime, so
  a session whose first turn ran before the deploy keeps failing that guard
  afterwards: `session-a2b4729a…` does, and so does `session-3ba1d62b…` after
  the 2026-11-24 deploy. Run it from a session created after the deploy; a
  blank session that first runs after it passes, and later requests are
  ignored.
- Patch rows hot-apply through `dsh-hmr`. The default is re-resolved on resume
  only for a session that has not started a turn, so a blank pre-deploy session
  joins `lanes` (logged as `agent-preset/selected`); one that had already run
  keeps its preset — the resume returns the `agent-preset/locked` API error —
  and stays on `standard`. The creation header keeps the old name either way,
  which is why `--post` reads the effective preset.

## Deploy

```bash
./install.sh
systemctl --user restart dsh-web   # needed for plugin/module changes; patch rows hot-apply
./setup/verify-deploy.sh             # live composition must PASS
# from a session shell, or after opening one:
./setup/verify-deploy.sh --post
```

`install.sh` backs the live patch up to `cordis.patch.yml.bak.<timestamp>`,
copies the repo patch atomically as mode 600, and re-adds
`dsh-plugin-subagent-director`. `verify-deploy.sh` copies the profile to
`/tmp` before composing it, so it never writes the live profile.

`install.sh` prints the upgrade commands (apt, npm, pnpm, DSH, OpenCode) by
default; `./install.sh --update` runs them first. After a DSH upgrade, regenerate the lanes block first
(`./dsh/gen-lanes-preset.py --target setup/profile.cordis.patch.yml`), review the
diff, then deploy. The 0.2.2-rc.1 upgrade dropped the separate
`tool-subagent-list-agents` row and added `applyPatch: false` and the
`tool-plugin-manager` `!!js` guard. The 0.2.2-rc.5 upgrade added
`customSkillDirs` on `skill-filesystem`, `interrupt: false` on
`tool-subagent-control` and the `tool-office` row.

## Privacy (outbound data)

Two channels could carry session content off the machine; both are disabled by
rows in the repo patch, so every `./install.sh` redeploy keeps them off:

| Row | Setting | Effect |
|---|---|---|
| `session-log-deepseek` | `enabled: false` | the Settings → General "Upload Session Log when using the official model API" switch: no `dsh_session_log` field is attached to official DeepSeek API requests |
| `session-telemetry-otel` | `mode: DISABLED` | no OTel transport is constructed, so feedback never uploads a session prefix |

Before 2026-11-29 both sat at their shipped defaults (session-log `enabled:
true`; telemetry `FEEDBACK_ONLY` with collector
`https://dsh-otel-collector.deepseeksvc.com/v1/logs`). A scan of all 69 local
session logs (31,090 events) found no `feedback/*` and no
`session-log-deepseek/*` events, and every model selection used a third-party
provider (`opencode-go`, `open-kodo`), never the official `deepseek` one — so
nothing was uploaded through either channel before the opt-out.

To re-enable deliberately, drop the row (session log) or set `mode:
FEEDBACK_ONLY` and redeploy. The Settings switch writes only the live patch, so
a GUI toggle is reverted by the next `./install.sh`; record the intent here
instead. Desktop product analytics is gated on `profileContext.name ===
'desktop'` and stays off in the web profile; model requests themselves still go
to the configured provider, which is inherent.

## Editing roles and defaults

- The repo patch is the source of truth. Edit it, then redeploy.
- The plugin page and Settings write the live file. If you use them, copy the
  live file back into the repo only after checking it still contains
  `preset-lanes` and the `verifier` role; a blind `cp` has deleted the lanes
  block before.
- The volatile *Settings → Agent presets → set as new task default* control
  writes `selectedDefault` into the live registry row and outranks
  `default: lanes`. Leave it alone; `install.sh` restores the repo row.
- The dead `- id: opencode-go` plugin row is gone from both the repo patch and
  the live file; the `opencode-go` provider routes the roles use remain, by
  design. The compose warning about the missing entry disappeared with the
  redeploy.

## Gotchas

- `dsh --dump-config` prints an `@local/terminal-skin` warning when the
  profile is copied to another path, because that bundle is a relative
  symlink. It is a copy artifact, not a live failure. It can also recreate
  `cordis.yml` when the file is missing, so run it against a copy.
- The launcher `~/.local/bin/dsh-web-launch` and the systemd unit are outside
  this repo; on a new machine `install.sh` initializes a missing web profile
  with `dsh --profile web --dump-config`, so a manual `dsh web` is only needed
  if that fails.
- A stale live file shows up as an old backup: compare
  `diff -u setup/profile.cordis.patch.yml ~/.dsh/profiles/web/cordis.patch.yml`
  (GUI saves can re-wrap scalars, so read the diff, not just its size). The
  live `verify-deploy.sh` names the exact broken check; `--patch
  setup/profile.cordis.patch.yml` separates a bad repo patch from a stale deploy.
  A GUI settings save can also rewrite `ui-theme.preference` from the browser's
  current selection — it reverted a deployed `system` default to `light` on
  2026-11-29 20:06 — so diff the live file after touching Settings and re-run
  `./install.sh` (or choose the theme in the UI).
