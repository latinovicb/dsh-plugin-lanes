# Profile-level DSH setup

This directory holds the DSH profile-level setup that complements the
[dsh-plugin-lanes](../README.md) bundle. The bundle owns the lanes rows; this
setup owns the provider/model, theme, privacy, subagent allowlist and the
verifier.

## Files

- 'AGENTS.md' — the global execution/delegation policy. When the lanes bundle
  is installed its 'policy.md' is injected into lanes sessions; do not load the
  lanes sections here as well, or trim them first.
- 'profile.cordis.patch.yml' — provider/model, theme, privacy and subagent model
  allowlist. It deliberately has no 'subagent-director', 'agent-preset-registry'
  or 'preset-lanes' rows: the bundle supplies those.
- 'verify-deploy.sh' — composes a profile copy and checks the lanes composition;
  '--post' checks a real session.
- 'HANDOFF.md' — historical deploy/privacy notes.

## Install

1. Install the lanes bundle from the repository root (local path or npm), then
   restart 'dsh web'.
2. Merge 'profile.cordis.patch.yml' into
   '~/.dsh/profiles/web/cordis.patch.yml'. Do not add the lanes rows back.
3. If you link 'AGENTS.md' to '~/.dsh/AGENTS.md', trim its lanes sections first:
   the bundle's 'policy.md' is the lanes policy.
4. Restart 'dsh web' after plugin/module changes.

## Migrating from an old profile patch

1. Back up the live patch.
2. Remove 'subagent-director', the 'agent-preset-registry' default and the
   'insert' entry holding 'preset-lanes' from the live patch.
3. Remove 'dsh-plugin-subagent-director' from 'dsh.profile.bundles' so its own
   bundle patch does not insert duplicate director rows. It can remain a normal
   dependency; the lanes bundle depends on it.
4. Trim lanes rules from '~/.dsh/AGENTS.md' or an equivalent global instruction
   file; keep project-level instruction files.
5. Install the bundle, restart 'dsh web', and open a new session.

## Privacy and theme

The profile patch keeps:

- 'session-log-deepseek' with 'enabled: false';
- 'session-telemetry-otel' with 'mode: DISABLED';
- 'ui-theme' preference 'system'.

These are deliberate. Change the source patch, not only the live file, so the
next deploy keeps them.

## Verify

From a project workspace:

    ./setup/verify-deploy.sh
    ./setup/verify-deploy.sh --post

'--post' reads the session log with 'zstd' and 'python3'; 'DSH_WORKSPACE'
overrides the workspace path used to find sessions. The script copies the live
profile under '/tmp' before running 'dsh --dump-config', so it never writes the
live profile.

## After a DSH upgrade

Regenerate the lanes preset in the bundle, never in this profile patch:

    ./gen-lanes-preset.py --target cordis.patch.yml

Review the diff, bump the director pin and 'engines.dsh' if needed, then
reinstall/restart the bundle.

Credentials are never tracked. See the root README and the repository's
'NOTES' for what a new machine needs.
