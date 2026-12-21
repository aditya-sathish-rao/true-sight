import { Plugin } from "@opencode/plugin"
import {
  createNormalizer,
  SUPPORTED_EVENT_TYPES,
  type Normalizer,
  type OpenCodeRecord,
} from "./normalize.ts"
import { createRecordWriter, defaultRoot } from "./writer.ts"

const SHARED_NORMALIZERS_KEY = Symbol.for("true-sight.opencode.normalizers")

interface SharedNormalizer {
  normalizer: Normalizer
  instances: number
  results: Map<string, OpenCodeRecord | null>
}

function sharedNormalizers(): Map<string, SharedNormalizer> {
  const holder = globalThis as unknown as {
    [key: symbol]: Map<string, SharedNormalizer> | undefined
  }
  const normalizers = holder[SHARED_NORMALIZERS_KEY] ?? new Map<string, SharedNormalizer>()
  holder[SHARED_NORMALIZERS_KEY] = normalizers
  return normalizers
}

function eventKey(event: unknown): string | null {
  if (typeof event !== "object" || event === null) return null
  const id = (event as Record<string, unknown>).id
  const data = (event as Record<string, unknown>).data
  if (typeof id !== "string" || id.length === 0) return null
  if (typeof data !== "object" || data === null) return null
  const sessionID = (data as Record<string, unknown>).sessionID
  if (typeof sessionID !== "string" || sessionID.length === 0) return null
  return JSON.stringify([sessionID, id])
}

function acquireNormalizer(root: string, fallbackWorkspace?: string): SharedNormalizer {
  const normalizers = sharedNormalizers()
  let shared = normalizers.get(root)
  if (!shared) {
    shared = {
      normalizer: createNormalizer({ fallbackWorkspace }),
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

function normalizeOnce(shared: SharedNormalizer, event: unknown): OpenCodeRecord | null {
  const key = eventKey(event)
  if (key !== null && shared.results.has(key)) return shared.results.get(key) ?? null
  const record = shared.normalizer.normalize(event)
  if (key !== null) shared.results.set(key, record)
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
      const fallbackWorkspace =
        typeof ctx?.location?.directory === "string" ? ctx.location.directory : undefined
      const shared = acquireNormalizer(root, fallbackWorkspace)
      let released = false

      const watch = async () => {
        try {
          const subscription = ctx.event.subscribe({
            types: [...SUPPORTED_EVENT_TYPES],
            signal: controller.signal,
          })
          for await (const event of subscription) {
            try {
              const record = normalizeOnce(shared, event)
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
