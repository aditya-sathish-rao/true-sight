# Tasks

One file per work stream, taken from the TRD build plan (section 15). Hand one file to one agent. Every file is self-contained enough to start from, but the PRD and TRD in `docs/` remain the source of truth. Agents read them and never edit them.

## Order and dependencies

```
00 Scaffold follow-ups   (you, small, can run any time)
01 TrueSightCore contract    BLOCKING. Tag core-v1 when merged.
        |
        +-- 02 TrueSightIngestTailer   \
        +-- 03 TrueSightIngestProxy     |  parallel, start after core-v1
        +-- 04 TrueSightWallets         |
        +-- 05 TrueSightUI             /
        +-- 06 TrueSightStateStore     can start once the three protocols in 01 are frozen
                |
                +-- 07 Menu bar app   needs 06 + 05
                +-- 08 Widget         needs only 01 + 05 and the TrueSightSnapshot shape
                        |
                        09 Polish (up to three agents)
                        10 Integration hardening and QA
                        11 Packaging
```

## Rules every agent follows

- Read `AGENTS.md` and `README.md` first, then the PRD and TRD sections named in the task.
- `docs/` is read-only. If the documents are unclear or disagree, stop and ask the user. The questions each task already knows about are listed under "Ask the user before deciding".
- One task, one package, one branch named `feat/<package-name>`. Touch only that package and its tests. Frozen APIs are additive only.
- Tests cover business logic through public behaviour, not code structure. Lint and the package tests pass before the work is called done.
- Commit only when the user asks. Commit messages are short plain English with no co-author lines.

## Decisions already made

The decisions already made by the user are listed once in the "Project state and decisions" section of [`AGENTS.md`](../AGENTS.md). That list is the owner; where an older task file below disagrees with it, `AGENTS.md` wins.
