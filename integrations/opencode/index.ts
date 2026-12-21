import { Plugin } from "@opencode/plugin"
import { createNormalizer, SUPPORTED_EVENT_TYPES } from "./normalize.ts"
import { createRecordWriter, defaultRoot } from "./writer.ts"

export interface TrueSightPluginOptions {
  root?: string
}

export function createTrueSightPlugin(options: TrueSightPluginOptions = {}) {
  return Plugin.define({
    id: "true-sight",
    setup(ctx) {
      const controller = new AbortController()
      const writer = createRecordWriter({ root: options.root ?? defaultRoot() })
      const fallbackWorkspace =
        typeof ctx?.location?.directory === "string" ? ctx.location.directory : undefined
      const normalizer = createNormalizer({ fallbackWorkspace })

      const watch = async () => {
        try {
          const subscription = ctx.event.subscribe({
            types: [...SUPPORTED_EVENT_TYPES],
            signal: controller.signal,
          })
          for await (const event of subscription) {
            try {
              const record = normalizer.normalize(event)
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
      return () => controller.abort()
    },
  })
}

export default createTrueSightPlugin()
