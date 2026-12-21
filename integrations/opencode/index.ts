import { Plugin } from "@opencode/plugin"
import {
  createNormalizer,
  SUPPORTED_EVENT_TYPES,
  type Normalizer,
  type OpenCodeRecord,
} from "./normalize.ts"
import { createRecordWriter, defaultRoot } from "./writer.ts"

const SHARED_NORMALIZERS_KEY = Symbol.for("true-sight.opencode.normalizers")
const MAX_RESULTS = 512

interface SharedNormalizer {
  normalizer: Normalizer
  instances: number
  results: Map<string, OpenCodeRecord | null>
}

interface EventIdentity {
  key: string
  sessionID: string
}

function sharedNormalizers(): Map<string, SharedNormalizer> {
  const holder = globalThis as unknown as {
    [key: symbol]: Map<string, SharedNormalizer> | undefined
  }
  const normalizers = holder[SHARED_NORMALIZERS_KEY] ?? new Map<string, SharedNormalizer>()
  holder[SHARED_NORMALIZERS_KEY] = normalizers
  return normalizers
}

function eventIdentity(event: unknown): EventIdentity | null {
  if (typeof event !== "object" || event === null) return null
  const id = (event as Record<string, unknown>).id
  const data = (event as Record<string, unknown>).data
  if (typeof id !== "string" || id.length === 0) return null
  if (typeof data !== "object" || data === null) return null
  const sessionID = (data as Record<string, unknown>).sessionID
  if (typeof sessionID !== "string" || sessionID.length === 0) return null
  return { key: JSON.stringify([sessionID, id]), sessionID }
}

function acquireNormalizer(root: string): SharedNormalizer {
  const normalizers = sharedNormalizers()
  let shared = normalizers.get(root)
  if (!shared) {
    shared = {
      normalizer: createNormalizer(),
      instances: 0,
      results: new Map<string, OpenCodeRecord | null>(),
    }
    normalizers.set(root, shared)
  }
  shared.instances += 1
  return shared
}

function releaseNormalizer(root: string): void {
  const normalizers = sharedNormalizers()
  const shared = normalizers.get(root)
  if (!shared) return
  shared.instances -= 1
  if (shared.instances <= 0) normalizers.delete(root)
}

function rememberResult(
  results: Map<string, OpenCodeRecord | null>,
  key: string,
  record: OpenCodeRecord | null,
): void {
  results.set(key, record)
  if (results.size > MAX_RESULTS) {
    const oldest = results.keys().next().value
    if (oldest !== undefined) results.delete(oldest)
  }
}

function normalizeOnce(
  shared: SharedNormalizer,
  event: unknown,
  fallbackWorkspace?: string,
): OpenCodeRecord | null {
  const identity = eventIdentity(event)
  if (identity !== null) {
    const cached = shared.results.get(identity.key)
    if (cached !== undefined) return cached
  }
  const record = shared.normalizer.normalize(event, fallbackWorkspace)
  if (identity !== null) {
    const missingWorkspace =
      record === null &&
      !(typeof fallbackWorkspace === "string" && fallbackWorkspace.length > 0) &&
      !shared.normalizer.hasWorkspace(identity.sessionID)
    if (!missingWorkspace) rememberResult(shared.results, identity.key, record)
  }
  return record
}

export interface TrueSightPluginOptions {
  root?: string
}

export function createTrueSightPlugin(options: TrueSightPluginOptions = {}) {
  return Plugin.define({
    id: "true-sight",
    setup(ctx) {
      const controller = new AbortController()
      const root = options.root ?? defaultRoot()
      const writer = createRecordWriter({ root })
      const directory = ctx?.location?.directory
      const fallbackWorkspace =
        typeof directory === "string" && directory.length > 0 ? directory : undefined
      const shared = acquireNormalizer(root)
      let released = false

      const watch = async () => {
        try {
          const subscription = ctx.event.subscribe({
            types: [...SUPPORTED_EVENT_TYPES],
            signal: controller.signal,
          })
          for await (const event of subscription) {
            try {
              const record = normalizeOnce(shared, event, fallbackWorkspace)
              if (record) await writer.write(record)
            } catch {
              // A monitoring failure must not interrupt OpenCode.
            }
          }
        } catch {
          // Monitoring must never interrupt or block OpenCode.
        }
      }

      void watch()
      return () => {
        if (released) return
        released = true
        controller.abort()
        releaseNormalizer(root)
      }
    },
  })
}

export default createTrueSightPlugin()
