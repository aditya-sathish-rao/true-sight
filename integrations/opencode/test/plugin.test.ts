import assert from "node:assert/strict"
import { mkdtemp, readFile, readdir, rm, writeFile } from "node:fs/promises"
import { registerHooks } from "node:module"
import { tmpdir } from "node:os"
import { join } from "node:path"
import test from "node:test"

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier === "@opencode/plugin") {
      return {
        url: "data:text/javascript,export const Plugin = { define: (definition) => definition }",
        shortCircuit: true,
      }
    }
    return nextResolve(specifier, context)
  },
})

const { createTrueSightPlugin, default: defaultPlugin } = await import("../index.ts")
const { createRecordWriter } = await import("../writer.ts")

type EventStream = unknown[] | ((signal: AbortSignal) => AsyncIterable<unknown>)

function fakeContext(
  events: EventStream,
  options: { failSubscribe?: boolean; directory?: string | null } = {},
) {
  let receivedOptions: Record<string, unknown> | undefined
  let finished!: () => void
  const done = new Promise<void>((resolve) => {
    finished = resolve
  })

  const ctx = {
    location:
      options.directory === null ? undefined : { directory: options.directory ?? "/fallback/project" },
    event: {
      subscribe(subscribeOptions: Record<string, unknown>) {
        receivedOptions = subscribeOptions
        if (options.failSubscribe) throw new Error("subscription failed")
        const signal = subscribeOptions.signal as AbortSignal
        const stream: AsyncIterable<unknown> =
          typeof events === "function"
            ? events(signal)
            : (async function* () {
                for (const event of events) {
                  if (signal.aborted) return
                  yield event
                }
              })()
        return (async function* () {
          for await (const event of stream) {
            if (signal.aborted) return
            yield event
          }
          finished()
        })()
      },
    },
  }

  return {
    ctx,
    done,
    receivedOptions: () => receivedOptions,
  }
}

async function tempDir(): Promise<string> {
  return mkdtemp(join(tmpdir(), "true-sight-opencode-plugin-"))
}

test("default export is the true-sight V2 plugin", () => {
  assert.equal(defaultPlugin.id, "true-sight")
  assert.equal(typeof defaultPlugin.setup, "function")
})

test("plugin subscribes to allowlisted native events and writes only allowlisted JSONL", async () => {
  const root = await tempDir()
  try {
    const secrets = [
      "PROMPT_SECRET_MARKER",
      "RESPONSE_SECRET_MARKER",
      "TOOL_ARGS_SECRET_MARKER",
      "COMMAND_OUTPUT_SECRET_MARKER",
      "TOKEN_SECRET_MARKER",
    ]
    const sensitive = {
      prompt: secrets[0],
      response: secrets[1],
      text: secrets[1],
      arguments: secrets[2],
      toolArgs: secrets[2],
      output: secrets[3],
      content: secrets[3],
      command: "printenv",
      apiKey: secrets[4],
    }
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
          title: secrets[0],
        },
      },
      {
        id: "e1",
        created: t0,
        type: "session.execution.started",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_123", ...sensitive },
        metadata: sensitive,
      },
      {
        id: "e2",
        created: t0 + 1000,
        type: "permission.asked",
        location: { directory: "/example/project" },
        data: {
          sessionID: "ses_123",
          id: "p1",
          action: "bash",
          resources: ["/secret"],
          message: secrets[0],
          ...sensitive,
        },
      },
      {
        id: "e3",
        created: t0 + 3000,
        type: "permission.replied",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_123", requestID: "p1", reply: "once", ...sensitive },
      },
      {
        id: "e4",
        created: t0 + 4000,
        type: "session.usage.updated",
        location: { directory: "/example/project" },
        data: {
          sessionID: "ses_123",
          tokens: {
            input: 1200,
            output: 340,
            reasoning: 9,
            cache: { read: 800, write: 7 },
            prompt: secrets[0],
            command: secrets[3],
          },
          cost: 0.1,
          ...sensitive,
        },
      },
      {
        id: "e5",
        created: t0 + 5000,
        type: "session.idle",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_123", ...sensitive },
      },
      {
        id: "e6",
        created: t0 + 6000,
        type: "session.execution.succeeded",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_123", ...sensitive },
      },
    ]

    const plugin = createTrueSightPlugin({ root })
    assert.equal(plugin.id, "true-sight")
    const { ctx, done, receivedOptions } = fakeContext(events)
    assert.equal(typeof plugin.setup(ctx), "function")
    await done

    const types = receivedOptions()?.types as string[]
    assert.equal(Array.isArray(types), true)
    assert.equal(types.includes("session.execution.started"), true)
    assert.equal(types.includes("session.execution.succeeded"), true)
    assert.equal(types.includes("permission.asked"), true)
    assert.equal(types.includes("session.usage.updated"), true)
    assert.equal(types.includes("session.text.delta"), false)
    assert.equal(types.includes("session.tool.input.delta"), false)
    assert.equal((receivedOptions()?.signal as AbortSignal).aborted, false)

    const files = await readdir(root)
    assert.deepEqual(files, ["ses_123.jsonl"])
    const raw = await readFile(join(root, "ses_123.jsonl"), "utf8")
    for (const secret of secrets) assert.equal(raw.includes(secret), false)

    const records = raw.trimEnd().split("\n").map((line) => JSON.parse(line))
    assert.deepEqual(
      records.map((record) => [record.id, record.type]),
      [
        ["e1", "working"],
        ["e2", "permission.asked"],
        ["e3", "permission.replied"],
        ["e4", "usage"],
        ["e5", "idle"],
        ["e6", "idle"],
      ],
    )
    const allowedKeys = new Set([
      "version",
      "id",
      "sessionID",
      "timestamp",
      "type",
      "workspace",
      "model",
      "requestID",
      "inputTokens",
      "outputTokens",
      "cacheReadTokens",
    ])
    for (const record of records) {
      for (const key of Object.keys(record)) assert.equal(allowedKeys.has(key), true)
    }
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})

test("two plugin instances loaded for different locations write each native event once", async () => {
  const root = await tempDir()
  try {
    const t0 = Date.UTC(2026, 11, 21, 9, 0, 0)
    const events = [
      {
        id: "dupe_1",
        created: t0,
        type: "permission.asked",
        location: { directory: "/example/location-a" },
        data: { sessionID: "ses_shared", id: "p1" },
      },
      {
        id: "dupe_2",
        created: t0 + 1000,
        type: "permission.replied",
        location: { directory: "/example/location-a" },
        data: { sessionID: "ses_shared", requestID: "p1" },
      },
    ]

    const first = createTrueSightPlugin({ root })
    const second = createTrueSightPlugin({ root })
    const firstContext = fakeContext(events)
    const secondContext = fakeContext(events)
    const firstCleanup = first.setup(firstContext.ctx)
    const secondCleanup = second.setup(secondContext.ctx)
    await Promise.all([firstContext.done, secondContext.done])
    await firstCleanup()
    await secondCleanup()

    const raw = await readFile(join(root, "ses_shared.jsonl"), "utf8")
    const records = raw.trimEnd().split("\n").map((line) => JSON.parse(line))
    assert.deepEqual(
      records.map((record) => record.id),
      ["dupe_1", "dupe_2"],
    )
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})

test("plugin instances share workspace and model state by output root", async () => {
  const root = await tempDir()
  try {
    const t0 = Date.UTC(2026, 11, 21, 9, 0, 0)
    const sessionID = "ses_shared_workspace"
    let firstProcessedCreated!: () => void
    const createdProcessed = new Promise<void>((resolve) => {
      firstProcessedCreated = resolve
    })
    let releaseFirst!: () => void
    const firstGate = new Promise<void>((resolve) => {
      releaseFirst = resolve
    })
    const createdEvent = {
      id: "created_1",
      created: t0,
      type: "session.created",
      location: { directory: "/example/project-a" },
      data: {
        sessionID,
        model: { providerID: "p", id: "model-a" },
        location: { directory: "/example/project-a" },
      },
    }
    const workingEvent = {
      id: "work_1",
      created: t0 + 1000,
      type: "session.execution.started",
      data: { sessionID },
    }

    const first = createTrueSightPlugin({ root })
    const firstContext = fakeContext(
      async function* () {
        yield createdEvent
        firstProcessedCreated()
        await firstGate
        yield workingEvent
      },
      { directory: "/example/project-a" },
    )
    const firstCleanup = first.setup(firstContext.ctx)
    await createdProcessed

    const second = createTrueSightPlugin({ root })
    const secondContext = fakeContext([workingEvent], { directory: "/example/project-b" })
    const secondCleanup = second.setup(secondContext.ctx)
    await secondContext.done
    releaseFirst()
    await firstContext.done
    await firstCleanup()
    await secondCleanup()

    const raw = await readFile(join(root, `${sessionID}.jsonl`), "utf8")
    const records = raw.trimEnd().split("\n").map((line) => JSON.parse(line))
    assert.deepEqual(
      records.map((record) => [record.id, record.workspace, record.model]),
      [["work_1", "/example/project-a", "model-a"]],
    )
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})

test("plugin instances share usage baselines and normalize each event once by output root", async () => {
  const root = await tempDir()
  try {
    const t0 = Date.UTC(2026, 11, 21, 9, 0, 0)
    const sessionID = "ses_shared_usage"
    const location = { directory: "/example/project-usage" }
    const usage = (id: string, seconds: number, input: number, output: number, read: number) => ({
      id,
      created: t0 + seconds * 1000,
      type: "session.usage.updated",
      location,
      data: {
        sessionID,
        tokens: { input, output, cache: { read } },
      },
    })
    const u1 = usage("u1", 0, 1000, 100, 10)
    const u2 = usage("u2", 1, 1500, 150, 20)
    const u3 = usage("u3", 2, 1600, 160, 25)

    let processedFirst!: () => void
    const firstProcessed = new Promise<void>((resolve) => {
      processedFirst = resolve
    })
    let releaseFirst!: () => void
    const firstGate = new Promise<void>((resolve) => {
      releaseFirst = resolve
    })

    const first = createTrueSightPlugin({ root })
    const firstContext = fakeContext(
      async function* () {
        yield u1
        processedFirst()
        await firstGate
        yield u2
        yield u3
      },
      { directory: "/example/project-a" },
    )
    const firstCleanup = first.setup(firstContext.ctx)
    await firstProcessed

    const second = createTrueSightPlugin({ root })
    const secondContext = fakeContext([u2, u1, u3], { directory: "/example/project-b" })
    const secondCleanup = second.setup(secondContext.ctx)
    await secondContext.done
    releaseFirst()
    await firstContext.done
    await firstCleanup()
    await secondCleanup()

    const raw = await readFile(join(root, `${sessionID}.jsonl`), "utf8")
    const records = raw.trimEnd().split("\n").map((line) => JSON.parse(line))
    assert.deepEqual(
      records.map((record) => [
        record.id,
        record.inputTokens,
        record.outputTokens,
        record.cacheReadTokens,
      ]),
      [
        ["u1", 1000, 100, 10],
        ["u2", 500, 50, 10],
        ["u3", 100, 10, 5],
      ],
    )
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})

test("plugin instances resolve a missing workspace from the handling instance", async () => {
  const root = await tempDir()
  try {
    const t0 = Date.UTC(2026, 11, 21, 9, 0, 0)
    const workingEvent = {
      id: "resume_1",
      created: t0,
      type: "session.execution.started",
      data: { sessionID: "ses_resumed" },
    }

    const first = createTrueSightPlugin({ root })
    const firstContext = fakeContext([], { directory: "/example/project-a" })
    const firstCleanup = first.setup(firstContext.ctx)
    await firstContext.done

    const second = createTrueSightPlugin({ root })
    const secondContext = fakeContext([workingEvent], { directory: "/example/project-b" })
    const secondCleanup = second.setup(secondContext.ctx)
    await secondContext.done
    await firstCleanup()
    await secondCleanup()

    const raw = await readFile(join(root, "ses_resumed.jsonl"), "utf8")
    const records = raw.trimEnd().split("\n").map((line) => JSON.parse(line))
    assert.deepEqual(
      records.map((record) => [record.id, record.workspace]),
      [["resume_1", "/example/project-b"]],
    )
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})

test("a later instance can resolve an event the first instance could not place", async () => {
  const root = await tempDir()
  try {
    const t0 = Date.UTC(2026, 11, 21, 9, 0, 0)
    const workingEvent = {
      id: "resume_2",
      created: t0,
      type: "session.execution.started",
      data: { sessionID: "ses_unplaced" },
    }
    let processedFirst!: () => void
    const firstProcessed = new Promise<void>((resolve) => {
      processedFirst = resolve
    })
    let releaseFirst!: () => void
    const firstGate = new Promise<void>((resolve) => {
      releaseFirst = resolve
    })

    const first = createTrueSightPlugin({ root })
    const firstContext = fakeContext(
      async function* () {
        yield workingEvent
        processedFirst()
        await firstGate
      },
      { directory: null },
    )
    const firstCleanup = first.setup(firstContext.ctx)
    await firstProcessed

    const second = createTrueSightPlugin({ root })
    const secondContext = fakeContext([workingEvent], { directory: "/example/project-b" })
    const secondCleanup = second.setup(secondContext.ctx)
    await secondContext.done
    releaseFirst()
    await firstContext.done
    await firstCleanup()
    await secondCleanup()

    const raw = await readFile(join(root, "ses_unplaced.jsonl"), "utf8")
    const records = raw.trimEnd().split("\n").map((line) => JSON.parse(line))
    assert.deepEqual(
      records.map((record) => [record.id, record.workspace]),
      [["resume_2", "/example/project-b"]],
    )
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})

test("plugin setup survives subscription and filesystem failures", async () => {
  const base = await tempDir()
  try {
    const blockedParent = join(base, "file-parent")
    await writeFile(blockedParent, "not a directory", "utf8")
    const plugin = createTrueSightPlugin({ root: join(blockedParent, "child") })
    const events = [
      {
        id: "e1",
        created: Date.UTC(2026, 11, 21, 9, 0, 0),
        type: "session.idle",
        location: { directory: "/example/project" },
        data: { sessionID: "ses_blocked" },
      },
    ]
    const { ctx, done } = fakeContext(events)
    const cleanup = plugin.setup(ctx)
    await done
    assert.equal(typeof cleanup, "function")
    await cleanup()

    const failing = createTrueSightPlugin({ root: join(base, "unused") })
    const failedContext = fakeContext([], { failSubscribe: true })
    const failedCleanup = failing.setup(failedContext.ctx)
    await new Promise<void>((resolve) => setImmediate(resolve))
    assert.equal(typeof failedCleanup, "function")
    await failedCleanup()
  } finally {
    await rm(base, { recursive: true, force: true })
  }
})

test("writer can append the shared fixture newline-delimited without rewriting earlier lines", async () => {
  const root = await tempDir()
  try {
    const writer = createRecordWriter({ root })
    const first = {
      version: 1 as const,
      id: "e1",
      sessionID: "ses_123",
      timestamp: "2026-12-21T09:00:00.000Z",
      type: "idle" as const,
      workspace: "/example/project",
    }
    const second = { ...first, id: "e2" }
    assert.equal(await writer.write(first), true)
    assert.equal(await writer.write(second), true)
    const raw = await readFile(join(root, "ses_123.jsonl"), "utf8")
    assert.equal(raw, JSON.stringify(first) + "\n" + JSON.stringify(second) + "\n")
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})
