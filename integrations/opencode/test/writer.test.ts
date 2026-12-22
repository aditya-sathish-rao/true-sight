import assert from "node:assert/strict"
import { chmod, lstat, mkdtemp, readFile, readdir, rm, symlink, writeFile } from "node:fs/promises"
import { tmpdir } from "node:os"
import { join } from "node:path"
import test from "node:test"
import { createNormalizer } from "../normalize.ts"
import { createRecordWriter, defaultRoot, MAX_SEEN_RECORDS } from "../writer.ts"

async function tempDir(): Promise<string> {
  return mkdtemp(join(tmpdir(), "true-sight-opencode-"))
}

test("writes the shared fixture as UTF-8 JSONL one file per session", async () => {
  const root = await tempDir()
  try {
    const writer = createRecordWriter({ root })
    const normalizer = createNormalizer()
    const t0 = Date.UTC(2026, 11, 21, 9, 0, 0)
    const events = [
      {
        id: "evt_created",
        created: t0,
        type: "session.created",
        location: { directory: "/example/project" },
        data: {
          sessionID: "ses_123",
          model: { providerID: "example", id: "example-model" },
          location: { directory: "/example/project" },
        },
      },
      {
        id: "e1",
        created: t0,
        type: "session.execution.started",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_123" },
      },
      {
        id: "e2",
        created: t0 + 1000,
        type: "permission.asked",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_123", id: "p1", action: "bash", resources: [] },
      },
      {
        id: "e3",
        created: t0 + 3000,
        type: "permission.replied",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_123", requestID: "p1", reply: "once" },
      },
      {
        id: "e4",
        created: t0 + 4000,
        type: "session.usage.updated",
        location: { directory: "/example/project" },
        data: {
          sessionID: "ses_123",
          tokens: { input: 1200, output: 340, reasoning: 0, cache: { read: 800, write: 0 } },
        },
      },
      {
        id: "e5",
        created: t0 + 5000,
        type: "session.idle",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_123" },
      },
    ]

    for (const input of events) {
      const record = normalizer.normalize(input)
      if (record) assert.equal(await writer.write(record), true)
    }

    const files = await readdir(root)
    assert.deepEqual(files, ["ses_123.jsonl"])

    const raw = await readFile(join(root, "ses_123.jsonl"), "utf8")
    assert.equal(raw.endsWith("\n"), true)
    const lines = raw.trimEnd().split("\n")
    assert.equal(lines.length, 5)

    assert.deepEqual(
      lines.map((line) => JSON.parse(line)),
      [
        {
          version: 1,
          id: "e1",
          sessionID: "ses_123",
          timestamp: "2026-12-21T09:00:00.000Z",
          type: "working",
          workspace: "/example/project",
          model: "example-model",
        },
        {
          version: 1,
          id: "e2",
          sessionID: "ses_123",
          timestamp: "2026-12-21T09:00:01.000Z",
          type: "permission.asked",
          workspace: "/example/project",
          requestID: "p1",
        },
        {
          version: 1,
          id: "e3",
          sessionID: "ses_123",
          timestamp: "2026-12-21T09:00:03.000Z",
          type: "permission.replied",
          workspace: "/example/project",
          requestID: "p1",
        },
        {
          version: 1,
          id: "e4",
          sessionID: "ses_123",
          timestamp: "2026-12-21T09:00:04.000Z",
          type: "usage",
          workspace: "/example/project",
          model: "example-model",
          inputTokens: 1200,
          outputTokens: 340,
          cacheReadTokens: 800,
        },
        {
          version: 1,
          id: "e5",
          sessionID: "ses_123",
          timestamp: "2026-12-21T09:00:05.000Z",
          type: "idle",
          workspace: "/example/project",
        },
      ],
    )

    const fileInfo = await lstat(join(root, "ses_123.jsonl"))
    assert.equal(fileInfo.mode & 0o777, 0o600)
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})

test("creates a missing output directory with private permissions", async () => {
  const base = await tempDir()
  const root = join(base, "nested", "opencode")
  try {
    const writer = createRecordWriter({ root })
    const record = {
      version: 1 as const,
      id: "e1",
      sessionID: "ses_new",
      timestamp: "2026-12-21T09:00:00.000Z",
      type: "idle" as const,
      workspace: "/example/project",
    }
    assert.equal(await writer.write(record), true)
    const dirInfo = await lstat(root)
    assert.equal(dirInfo.mode & 0o777, 0o700)
    assert.equal(await readFile(join(root, "ses_new.jsonl"), "utf8"), JSON.stringify(record) + "\n")
  } finally {
    await rm(base, { recursive: true, force: true })
  }
})

test("rejects symlink output roots and symlink session files", async () => {
  const base = await tempDir()
  const realRoot = join(base, "real")
  const linkedRoot = join(base, "linked")
  try {
    const { mkdir } = await import("node:fs/promises")
    await mkdir(realRoot)
    await symlink(realRoot, linkedRoot)

    const record = {
      version: 1 as const,
      id: "e1",
      sessionID: "ses_link",
      timestamp: "2026-12-21T09:00:00.000Z",
      type: "idle" as const,
      workspace: "/example/project",
    }

    assert.equal(await createRecordWriter({ root: linkedRoot }).write(record), false)
    assert.deepEqual(await readdir(realRoot), [])

    const victim = join(base, "victim.txt")
    await writeFile(victim, "unchanged", "utf8")
    await symlink(victim, join(realRoot, "ses_link.jsonl"))
    assert.equal(await createRecordWriter({ root: realRoot }).write(record), false)
    assert.equal(await readFile(victim, "utf8"), "unchanged")
  } finally {
    await rm(base, { recursive: true, force: true })
  }
})

test("never throws or writes for invalid IDs, unwritable destinations or non-directory roots", async () => {
  const base = await tempDir()
  try {
    const record = {
      version: 1 as const,
      id: "e1",
      sessionID: "ses_ok",
      timestamp: "2026-12-21T09:00:00.000Z",
      type: "idle" as const,
      workspace: "/example/project",
    }

    const root = join(base, "out")
    const writer = createRecordWriter({ root })
    assert.equal(await writer.write({ ...record, sessionID: "../escape" }), false)
    assert.deepEqual(await readdir(base), [])

    const blockedParent = join(base, "file-parent")
    await writeFile(blockedParent, "not a directory", "utf8")
    assert.equal(await createRecordWriter({ root: join(blockedParent, "child") }).write(record), false)

    const fileRoot = join(base, "root-file")
    await writeFile(fileRoot, "not a directory", "utf8")
    assert.equal(await createRecordWriter({ root: fileRoot }).write(record), false)

    const readonlyRoot = join(base, "readonly")
    const { mkdir } = await import("node:fs/promises")
    await mkdir(readonlyRoot, { mode: 0o500 })
    await chmod(readonlyRoot, 0o500)
    try {
      assert.equal(await createRecordWriter({ root: readonlyRoot }).write(record), false)
    } finally {
      await chmod(readonlyRoot, 0o700)
    }
  } finally {
    await rm(base, { recursive: true, force: true })
  }
})

test("bounds dedup memory while still deduplicating recent records", async () => {
  const root = await tempDir()
  try {
    const writer = createRecordWriter({ root })
    const base = {
      version: 1 as const,
      sessionID: "ses_window",
      timestamp: "2026-12-21T09:00:00.000Z",
      type: "idle" as const,
      workspace: "/example/project",
    }
    const first = { ...base, id: "first" }
    assert.equal(await writer.write(first), true)
    assert.equal(await writer.write(first), false)
    for (let index = 0; index < MAX_SEEN_RECORDS; index += 1) {
      assert.equal(await writer.write({ ...base, id: `filler_${index}` }), true)
    }
    assert.equal(await writer.write(first), true)
    const lines = (await readFile(join(root, "ses_window.jsonl"), "utf8")).trimEnd().split("\n")
    assert.equal(lines.length, MAX_SEEN_RECORDS + 2)
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})

test("default output root stays under Application Support", () => {
  const root = defaultRoot()
  assert.equal(root.endsWith("Library/Application Support/True Sight/opencode"), true)
})
