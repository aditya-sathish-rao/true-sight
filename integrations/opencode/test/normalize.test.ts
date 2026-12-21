import assert from "node:assert/strict"
import test from "node:test"
import { createNormalizer, SESSION_ID_PATTERN } from "../normalize.ts"

const T0 = Date.UTC(2026, 11, 21, 9, 0, 0)

function timed(seconds: number): number {
  return T0 + seconds * 1000
}

function event(
  id: string,
  type: string,
  seconds: number,
  data: Record<string, unknown>,
  extra: Record<string, unknown> = {},
) {
  return {
    id,
    created: timed(seconds),
    type,
    location: { directory: "/example/project", workspaceID: "ws_hidden" },
    data,
    ...extra,
  }
}

test("maps native events to the shared fixture records", () => {
  const normalizer = createNormalizer()
  const events = [
    event("evt_created", "session.created", 0, {
      sessionID: "ses_123",
      model: { providerID: "example", id: "example-model", variant: "hidden" },
      location: { directory: "/example/project" },
    }),
    event("e1", "session.execution.started", 0, { sessionID: "ses_123" }, { location: undefined }),
    event("e2", "permission.asked", 1, {
      sessionID: "ses_123",
      id: "p1",
      action: "bash",
      resources: ["/secret"],
      message: "secret prompt",
    }),
    event("e3", "permission.replied", 3, {
      sessionID: "ses_123",
      requestID: "p1",
      reply: "once",
    }),
    event("e4", "session.usage.updated", 4, {
      sessionID: "ses_123",
      tokens: { input: 1200, output: 340, reasoning: 9, cache: { read: 800, write: 7 } },
      cost: 0.1,
    }),
    event("e5", "session.idle", 5, { sessionID: "ses_123" }),
  ]

  const records = events.map((input) => normalizer.normalize(input)).filter(Boolean)

  assert.deepEqual(records, [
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
  ])
})

test("maps verified status values and execution outcomes", () => {
  const normalizer = createNormalizer()
  const normalize = (input: unknown) => normalizer.normalize(input)

  assert.equal(
    normalize(event("s1", "session.status", 0, { sessionID: "ses_status", status: { type: "busy" } }))?.type,
    "working",
  )
  assert.equal(
    normalize(event("s2", "session.status", 1, { sessionID: "ses_status", status: { type: "retry", attempt: 1, message: "secret", next: 2 } }))?.type,
    "working",
  )
  assert.equal(
    normalize(event("s3", "session.status", 2, { sessionID: "ses_status", status: { type: "idle" } }))?.type,
    "idle",
  )
  assert.equal(
    normalize(event("s4", "session.status", 3, { sessionID: "ses_status", status: { type: "unknown" } })),
    null,
  )
  assert.equal(
    normalize(event("f1", "session.execution.failed", 4, { sessionID: "ses_status", error: { message: "secret output" } }))?.type,
    "failed",
  )
  assert.equal(
    normalize(event("c1", "session.execution.interrupted", 5, { sessionID: "ses_status", reason: "user" }))?.type,
    "cancelled",
  )
  assert.equal(
    normalize(event("i1", "session.idle", 6, { sessionID: "ses_status" }))?.type,
    "idle",
  )
  assert.equal(normalize(event("u1", "session.usage.recorded", 7, { sessionID: "ses_status" })), null)
  assert.equal(
    normalize(event("u2", "session.execution.succeeded", 8, { sessionID: "ses_status" }))?.type,
    "idle",
  )
})

test("keeps workspaces and models separate per session and follows moves", () => {
  const normalizer = createNormalizer()
  const normalize = (input: unknown) => normalizer.normalize(input)

  normalize(event("c1", "session.created", 0, {
    sessionID: "ses_a",
    model: { providerID: "p", id: "alpha" },
    location: { directory: "/work/a" },
  }))
  normalize(event("c2", "session.created", 0, {
    sessionID: "ses_b",
    model: { providerID: "p", id: "beta" },
    location: { directory: "/work/b" },
  }))

  const workingA = normalize(event("w1", "session.execution.started", 1, { sessionID: "ses_a" }, { location: undefined }))
  const workingB = normalize(event("w2", "session.execution.started", 2, { sessionID: "ses_b" }, { location: undefined }))
  assert.deepEqual(workingA, {
    version: 1,
    id: "w1",
    sessionID: "ses_a",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "working",
    workspace: "/work/a",
    model: "alpha",
  })
  assert.equal(workingB?.workspace, "/work/b")
  assert.equal(workingB?.model, "beta")

  assert.equal(
    normalize(event("m1", "session.model.selected", 3, {
      sessionID: "ses_a",
      model: { providerID: "p", id: "alpha-2" },
    })),
    null,
  )
  assert.equal(
    normalize(event("m2", "session.moved", 4, {
      sessionID: "ses_a",
      location: { directory: "/work/a2" },
    })),
    null,
  )

  const moved = normalize(event("w3", "session.execution.started", 5, { sessionID: "ses_a" }, { location: undefined }))
  assert.equal(moved?.workspace, "/work/a2")
  assert.equal(moved?.model, "alpha-2")

  const other = normalize(event("w4", "session.execution.started", 6, { sessionID: "ses_b" }, { location: undefined }))
  assert.equal(other?.workspace, "/work/b")
  assert.equal(other?.model, "beta")
})

test("rejects invalid session IDs, timestamps, request IDs and locations", () => {
  assert.equal(SESSION_ID_PATTERN.test("ses_123-abc"), true)
  assert.equal(SESSION_ID_PATTERN.test("../ses_123"), false)
  assert.equal(SESSION_ID_PATTERN.test("ses/123"), false)
  assert.equal(SESSION_ID_PATTERN.test("ses 123"), false)
  assert.equal(SESSION_ID_PATTERN.test("ses.123"), false)
  assert.equal(SESSION_ID_PATTERN.test(""), false)

  const normalizer = createNormalizer()
  const normalize = (input: unknown) => normalizer.normalize(input)

  for (const sessionID of ["../evil", "ses/1", "ses 1", "ses.1", "", null, 7]) {
    assert.equal(normalize(event("bad", "session.execution.started", 0, { sessionID })), null)
  }

  assert.equal(normalize(event("bad-ts", "session.idle", Number.NaN, { sessionID: "ses_ok" })), null)
  assert.equal(normalize({ id: "x", created: T0, type: "session.idle", data: { sessionID: "ses_ok" } }), null)
  assert.equal(
    normalize(event("no-req", "permission.asked", 0, { sessionID: "ses_ok", action: "read", resources: [] })),
    null,
  )
  assert.equal(
    normalize(event("no-req", "permission.replied", 0, { sessionID: "ses_ok", reply: "once" })),
    null,
  )
  assert.equal(normalize(null), null)
  assert.equal(normalize("session.idle"), null)
  assert.equal(normalize(event("no-data", "session.idle", 0, {})), null)

  const fallback = createNormalizer()
  const fallbackRecord = fallback.normalize(
    {
      id: "f1",
      created: T0,
      type: "session.execution.started",
      data: { sessionID: "ses_fallback" },
    },
    "/fallback",
  )
  assert.equal(fallbackRecord?.workspace, "/fallback")
})

test("emits usage deltas from cumulative session counters", () => {
  const normalizer = createNormalizer()
  const normalize = (input: unknown) => normalizer.normalize(input)

  normalize(event("c", "session.created", 0, {
    sessionID: "ses_usage",
    model: { providerID: "p", id: "metered" },
  }))

  const usage = (id: string, input: unknown, output: unknown, read: unknown, sessionID = "ses_usage") =>
    normalize(event(id, "session.usage.updated", 1, {
      sessionID,
      tokens: { input, output, reasoning: 50, cache: { read, write: 10 } },
      cost: 1.5,
    }))

  assert.deepEqual(usage("u1", 1200, 340, 800), {
    version: 1,
    id: "u1",
    sessionID: "ses_usage",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "usage",
    workspace: "/example/project",
    model: "metered",
    inputTokens: 1200,
    outputTokens: 340,
    cacheReadTokens: 800,
  })

  const second = usage("u2", 1500, 400, 900)
  assert.equal(second?.inputTokens, 300)
  assert.equal(second?.outputTokens, 60)
  assert.equal(second?.cacheReadTokens, 100)
  assert.equal(usage("u3", 1500, 400, 900), null)

  assert.deepEqual(usage("u4", 20, 10, 5), {
    version: 1,
    id: "u4",
    sessionID: "ses_usage",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "usage",
    workspace: "/example/project",
    model: "metered",
    inputTokens: 20,
    outputTokens: 10,
    cacheReadTokens: 5,
  })
  assert.deepEqual(usage("u5", 25, 12, 6), {
    version: 1,
    id: "u5",
    sessionID: "ses_usage",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "usage",
    workspace: "/example/project",
    model: "metered",
    inputTokens: 5,
    outputTokens: 2,
    cacheReadTokens: 1,
  })
  assert.deepEqual(usage("u6", 30, 2, 7), {
    version: 1,
    id: "u6",
    sessionID: "ses_usage",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "usage",
    workspace: "/example/project",
    model: "metered",
    inputTokens: 30,
    outputTokens: 2,
    cacheReadTokens: 7,
  })
  assert.deepEqual(usage("u7", 31, 3, 4), {
    version: 1,
    id: "u7",
    sessionID: "ses_usage",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "usage",
    workspace: "/example/project",
    model: "metered",
    inputTokens: 31,
    outputTokens: 3,
    cacheReadTokens: 4,
  })
  assert.deepEqual(usage("u8", 32, 4, 5), {
    version: 1,
    id: "u8",
    sessionID: "ses_usage",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "usage",
    workspace: "/example/project",
    model: "metered",
    inputTokens: 1,
    outputTokens: 1,
    cacheReadTokens: 1,
  })
  assert.deepEqual(usage("u9", 1, 5, 6), {
    version: 1,
    id: "u9",
    sessionID: "ses_usage",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "usage",
    workspace: "/example/project",
    model: "metered",
    inputTokens: 1,
    outputTokens: 5,
    cacheReadTokens: 6,
  })
  assert.deepEqual(usage("u10", 2, 6, 7), {
    version: 1,
    id: "u10",
    sessionID: "ses_usage",
    timestamp: "2026-12-21T09:00:01.000Z",
    type: "usage",
    workspace: "/example/project",
    model: "metered",
    inputTokens: 1,
    outputTokens: 1,
    cacheReadTokens: 1,
  })

  const other = usage("o1", 10, 2, 1, "ses_other")
  assert.equal(other?.inputTokens, 10)
  assert.equal(other?.outputTokens, 2)
  assert.equal(other?.cacheReadTokens, 1)

  assert.equal(usage("bad1", 1.5, 2, 3), null)
  assert.equal(usage("bad2", -1, 2, 3), null)
  assert.equal(usage("bad3", "4", 2, 3), null)
  assert.equal(
    normalize(event("bad4", "session.usage.updated", 1, { sessionID: "ses_usage", tokens: { input: 1 } })),
    null,
  )
})

test("constructs records only from allowlisted metadata", () => {
  const normalizer = createNormalizer()
  const secrets = [
    "PROMPT_SECRET_MARKER",
    "RESPONSE_SECRET_MARKER",
    "TOOL_ARGS_SECRET_MARKER",
    "COMMAND_OUTPUT_SECRET_MARKER",
    "API_KEY_SECRET_MARKER",
  ]
  const sensitive = {
    prompt: secrets[0],
    response: secrets[1],
    text: secrets[1],
    toolArgs: secrets[2],
    arguments: secrets[2],
    content: secrets[3],
    output: secrets[3],
    command: "cat ~/.ssh/id_rsa",
    apiKey: secrets[4],
    authorization: "Bearer " + secrets[4],
    metadata: { nested: secrets[0] },
  }

  const inputs = [
    event("s1", "session.execution.started", 0, { sessionID: "ses_private", ...sensitive }, { metadata: sensitive }),
    event("s2", "permission.asked", 1, {
      sessionID: "ses_private",
      id: "p1",
      action: "bash",
      resources: [secrets[3]],
      message: secrets[0],
      ...sensitive,
    }, { metadata: sensitive }),
    event("s3", "session.execution.failed", 2, {
      sessionID: "ses_private",
      error: { message: secrets[3], data: sensitive },
      ...sensitive,
    }, { metadata: sensitive }),
    event("s4", "session.usage.updated", 3, {
      sessionID: "ses_private",
      tokens: {
        input: 5,
        output: 2,
        reasoning: 1,
        cache: { read: 3, write: 1 },
        prompt: secrets[0],
        command: secrets[4],
      },
      cost: 0.2,
      ...sensitive,
    }, { metadata: sensitive }),
  ]

  const records = inputs.map((input) => normalizer.normalize(input)).filter(Boolean)
  assert.equal(records.length, 4)
  for (const record of records) {
    const text = JSON.stringify(record)
    for (const secret of secrets) assert.equal(text.includes(secret), false)
    assert.deepEqual(
      Object.keys(record).sort(),
      ["id", "sessionID", "timestamp", "type", "version", "workspace"].concat(
        record.type === "permission.asked" ? ["requestID"] : [],
        record.type === "usage" ? ["cacheReadTokens", "inputTokens", "outputTokens"] : [],
      ).sort(),
    )
  }
})
