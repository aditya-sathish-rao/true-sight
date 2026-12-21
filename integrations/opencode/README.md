# True Sight OpenCode plugin

An opt-in OpenCode V2 plugin that writes local metadata records for True Sight. It never changes OpenCode permissions, never makes a permission decision, and never stores prompts, responses, tool arguments, secrets or command output.

The plugin uses the host `@opencode/plugin` SDK and Node built-ins only. It adds no package dependency, daemon, network listener or database.

## Manual installation

Copy the three plugin files into the user plugin directory, keeping them together:

```sh
mkdir -p "$HOME/.config/opencode/plugins/true-sight"
cp integrations/opencode/index.ts \
  integrations/opencode/normalize.ts \
  integrations/opencode/writer.ts \
  "$HOME/.config/opencode/plugins/true-sight/"
```

OpenCode V2 discovers local plugins under `~/.config/opencode/plugins/` automatically. This change does not edit `opencode.json`, `opencode.jsonc` or any other user configuration. Restart OpenCode if it does not reload local plugins on its own.

The plugin writes one JSONL file per session to:

```text
~/Library/Application Support/True Sight/opencode/<session-id>.jsonl
```

The output directory is created on first write with mode `0700`; files use mode `0600`. If the directory is missing, cannot be created or is not writable, the plugin skips the write and OpenCode continues normally.

## Removal

Remove the plugin directory:

```sh
rm -rf "$HOME/.config/opencode/plugins/true-sight"
```

To also remove all data the plugin collected:

```sh
rm -f "$HOME/Library/Application Support/True Sight/opencode/"*.jsonl
```

Removal does not edit OpenCode configuration.

## Event mapping

Records are built from an explicit allowlist. The raw event is never spread or serialized.

| Native OpenCode V2 event | Output `type` | Fields used |
| --- | --- | --- |
| `session.created` | none (metadata only) | `sessionID`, `location.directory`, `model.id` |
| `session.model.selected` | none (metadata only) | `sessionID`, `model.id` |
| `session.moved` | none (metadata only) | `sessionID`, `location.directory` |
| `session.execution.started` | `working` | `sessionID`, workspace, current model |
| `session.status` | `working` for `busy` and `retry`; `idle` for `idle` | `sessionID`, status type, workspace, current model for working |
| `permission.asked` | `permission.asked` | `sessionID`, `data.id` as `requestID`, workspace |
| `permission.replied` | `permission.replied` | `sessionID`, `data.requestID`, workspace |
| `session.idle` | `idle` | `sessionID`, workspace |
| `session.execution.succeeded` | `idle` | `sessionID`, workspace |
| `session.execution.failed` | `failed` | `sessionID`, workspace |
| `session.execution.interrupted` | `cancelled` | `sessionID`, workspace |
| `session.usage.updated` | `usage` | `sessionID`, workspace, current model, token deltas |

`session.execution.succeeded` ends a successful turn and maps to `idle`, not `Finished`. Idle never implies Finished.

The model string is the bare OpenCode `model.id` so it matches True Sight's pricing table keys. Workspace and model are remembered per session; workspace is repeated on every record so a resumed reader can recover it. Every record has `version: 1`, the native event ID as a stable `id`, `sessionID`, a UTC ISO 8601 `timestamp` derived from the event's epoch-millisecond `created` value, `type` and `workspace`.

## Usage counters

OpenCode's `session.usage.updated` event carries cumulative session counters, not a per-update delta. The plugin tracks the last cumulative input, output and cache-read counters per session and emits a `usage` record only for a positive increase. If any counter decreases, the plugin treats the event as the start of a new counter epoch: it resets the baseline to zero and emits the current cumulative totals, including any counters that increased in the same event. Token values are emitted only when they are non-negative safe integers. `reasoning` and `cache.write` are not part of the shared True Sight record format and are not written.

The baseline is shared in memory by all plugin instances loaded for the same output root. It lasts until every instance for that root has stopped; a later instance treats the first usage event for a session as a fresh baseline, so it may include totals accumulated before the reload.

## Safety

- Session IDs must match `^[A-Za-z0-9_-]+$` before being used in a path. Other events are ignored.
- Symlink output roots and symlink session files are rejected. Files are opened with `O_NOFOLLOW`, `O_APPEND` and mode `0600`.
- Multiple plugin instances loaded in one OpenCode process coordinate by output root: they share workspace, model and usage state, resolve a missing workspace from the instance handling the event, and keep normalized results and written event IDs within a bounded recent window.
- Invalid records, malformed events, failed subscriptions and filesystem errors are caught. Monitoring failures never throw into OpenCode, block its event loop or change its behaviour.
- Only allowlisted metadata is read from events. Prompts, responses, tool arguments, secrets, permission messages, error messages, command output and resource lists are never copied into a record or logged.

## Testing

From the repository root, with Node.js 24 or newer:

```sh
node --test integrations/opencode/test/*.test.ts
```

The tests use synthetic SDK-shaped events, temporary directories and no third-party dependencies. They verify the shared section 3 fixture on disk, event mapping, per-session workspace and model tracking, cumulative usage deltas, sensitive dummy-field exclusion, invalid IDs, symlink rejection, failure tolerance, multi-instance coordination and bounded deduplication.

## Verification status and assumptions

The event names, payload shapes, timestamp units, status values, permission IDs and cumulative usage semantics were verified against OpenCode v2.6.6 (`@opencode/plugin` version 2.6.6) and exercised inside a running OpenCode v2.6.6 process.

OpenCode v2.6.6 marks `session.status` and `session.idle` as compatibility events and emits neither on a successful turn; it emits `session.execution.succeeded` instead. The plugin maps all three families, so idle detection works with either emission style.
