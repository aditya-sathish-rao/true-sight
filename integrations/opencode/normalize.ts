export const SESSION_ID_PATTERN = /^[A-Za-z0-9_-]+$/

export const SUPPORTED_EVENT_TYPES = [
  "session.created",
  "session.model.selected",
  "session.moved",
  "session.execution.started",
  "session.execution.succeeded",
  "session.status",
  "permission.asked",
  "permission.replied",
  "session.idle",
  "session.execution.failed",
  "session.execution.interrupted",
  "session.usage.updated",
] as const

export type OpenCodeRecordType =
  | "working"
  | "idle"
  | "permission.asked"
  | "permission.replied"
  | "usage"
  | "failed"
  | "cancelled"

export interface OpenCodeRecord {
  version: 1
  id: string
  sessionID: string
  timestamp: string
  type: OpenCodeRecordType
  workspace: string
  model?: string
  requestID?: string
  inputTokens?: number
  outputTokens?: number
  cacheReadTokens?: number
}

export interface NormalizerOptions {
  fallbackWorkspace?: string
}

export interface Normalizer {
  normalize(event: unknown, fallbackWorkspace?: string): OpenCodeRecord | null
  hasWorkspace(sessionID: string): boolean
}

interface UsageTotals {
  input: number
  output: number
  cacheRead: number
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}

function nonEmptyString(value: unknown): string | null {
  return typeof value === "string" && value.length > 0 ? value : null
}

function directoryOf(value: unknown): string | null {
  if (!isObject(value)) return null
  return nonEmptyString(value.directory)
}

function modelIDOf(value: unknown): string | null {
  if (!isObject(value)) return null
  return nonEmptyString(value.id)
}

function tokenCount(value: unknown): number | null {
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 0) return null
  return value
}

function timestampOf(created: unknown): string | null {
  if (typeof created !== "number" || !Number.isFinite(created)) return null
  const date = new Date(created)
  if (Number.isNaN(date.getTime())) return null
  return date.toISOString()
}

export function createNormalizer(options: NormalizerOptions = {}): Normalizer {
  const workspaces = new Map<string, string>()
  const models = new Map<string, string>()
  const usageTotals = new Map<string, UsageTotals>()
  const defaultFallbackWorkspace = nonEmptyString(options.fallbackWorkspace) ?? undefined

  return {
    hasWorkspace(sessionID) {
      return workspaces.has(sessionID)
    },
    normalize(event, fallbackWorkspace) {
      if (!isObject(event)) return null

      const type = nonEmptyString(event.type)
      const data = isObject(event.data) ? event.data : null
      if (!type || !data) return null

      const sessionID = nonEmptyString(data.sessionID)
      if (!sessionID || !SESSION_ID_PATTERN.test(sessionID)) return null

      const id = nonEmptyString(event.id)
      const timestamp = timestampOf(event.created)
      if (!id || !timestamp) return null

      const workspace =
        directoryOf(data.location) ??
        directoryOf(event.location) ??
        workspaces.get(sessionID) ??
        nonEmptyString(fallbackWorkspace) ??
        defaultFallbackWorkspace
      if (!workspace) return null
      workspaces.set(sessionID, workspace)

      const model = modelIDOf(data.model)
      if (model) models.set(sessionID, model)

      if (type === "session.created" || type === "session.model.selected" || type === "session.moved") {
        return null
      }

      switch (type) {
        case "session.execution.started": {
          const record: OpenCodeRecord = {
            version: 1,
            id,
            sessionID,
            timestamp,
            type: "working",
            workspace,
          }
          const currentModel = models.get(sessionID)
          if (currentModel) record.model = currentModel
          return record
        }
        case "session.status": {
          const status = isObject(data.status) ? nonEmptyString(data.status.type) : null
          if (status === "busy" || status === "retry") {
            const record: OpenCodeRecord = {
              version: 1,
              id,
              sessionID,
              timestamp,
              type: "working",
              workspace,
            }
            const currentModel = models.get(sessionID)
            if (currentModel) record.model = currentModel
            return record
          }
          if (status === "idle") {
            return {
              version: 1,
              id,
              sessionID,
              timestamp,
              type: "idle",
              workspace,
            }
          }
          return null
        }
        case "session.idle":
        case "session.execution.succeeded":
          return {
            version: 1,
            id,
            sessionID,
            timestamp,
            type: "idle",
            workspace,
          }
        case "permission.asked": {
          const requestID = nonEmptyString(data.id)
          if (!requestID) return null
          return {
            version: 1,
            id,
            sessionID,
            timestamp,
            type: "permission.asked",
            workspace,
            requestID,
          }
        }
        case "permission.replied": {
          const requestID = nonEmptyString(data.requestID)
          if (!requestID) return null
          return {
            version: 1,
            id,
            sessionID,
            timestamp,
            type: "permission.replied",
            workspace,
            requestID,
          }
        }
        case "session.execution.failed":
          return {
            version: 1,
            id,
            sessionID,
            timestamp,
            type: "failed",
            workspace,
          }
        case "session.execution.interrupted":
          return {
            version: 1,
            id,
            sessionID,
            timestamp,
            type: "cancelled",
            workspace,
          }
        case "session.usage.updated": {
          const tokens = isObject(data.tokens) ? data.tokens : null
          const cache = tokens && isObject(tokens.cache) ? tokens.cache : null
          const input = tokenCount(tokens?.input)
          const output = tokenCount(tokens?.output)
          const cacheRead = tokenCount(cache?.read)
          if (input === null || output === null || cacheRead === null) return null

          const previous = usageTotals.get(sessionID) ?? { input: 0, output: 0, cacheRead: 0 }
          usageTotals.set(sessionID, { input, output, cacheRead })
          const reset =
            input < previous.input || output < previous.output || cacheRead < previous.cacheRead
          const baseline = reset ? { input: 0, output: 0, cacheRead: 0 } : previous

          const inputTokens = input - baseline.input
          const outputTokens = output - baseline.output
          const cacheReadTokens = cacheRead - baseline.cacheRead
          if (inputTokens === 0 && outputTokens === 0 && cacheReadTokens === 0) return null

          const record: OpenCodeRecord = {
            version: 1,
            id,
            sessionID,
            timestamp,
            type: "usage",
            workspace,
          }
          const currentModel = models.get(sessionID)
          if (currentModel) record.model = currentModel
          record.inputTokens = inputTokens
          record.outputTokens = outputTokens
          record.cacheReadTokens = cacheReadTokens
          return record
        }
        default:
          return null
      }
    },
  }
}
