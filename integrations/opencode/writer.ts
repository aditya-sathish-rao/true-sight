import { constants } from "node:fs"
import { lstat, mkdir, open } from "node:fs/promises"
import { homedir } from "node:os"
import { join } from "node:path"
import { SESSION_ID_PATTERN, type OpenCodeRecord } from "./normalize.ts"

const NOFOLLOW = typeof constants.O_NOFOLLOW === "number" ? constants.O_NOFOLLOW : 0

export function defaultRoot(): string {
  return join(homedir(), "Library", "Application Support", "True Sight", "opencode")
}

export interface RecordWriter {
  write(record: OpenCodeRecord): Promise<boolean>
}

export interface RecordWriterOptions {
  root?: string
}

function errorCode(error: unknown): unknown {
  if (typeof error === "object" && error !== null && "code" in error) {
    return (error as { code?: unknown }).code
  }
  return undefined
}

async function ensureDirectory(root: string): Promise<void> {
  let info
  try {
    info = await lstat(root)
  } catch (error) {
    if (errorCode(error) !== "ENOENT") throw error
    await mkdir(root, { recursive: true, mode: 0o700 })
    info = await lstat(root)
  }
  if (info.isSymbolicLink() || !info.isDirectory()) throw new Error("invalid output directory")
}

async function rejectSymlinkTarget(target: string): Promise<void> {
  try {
    const info = await lstat(target)
    if (info.isSymbolicLink() || !info.isFile()) throw new Error("invalid output file")
  } catch (error) {
    if (errorCode(error) !== "ENOENT") throw error
  }
}

export function createRecordWriter(options: RecordWriterOptions = {}): RecordWriter {
  const root = options.root ?? defaultRoot()

  return {
    async write(record) {
      try {
        if (
          !record ||
          record.version !== 1 ||
          typeof record.sessionID !== "string" ||
          !SESSION_ID_PATTERN.test(record.sessionID)
        ) {
          return false
        }

        await ensureDirectory(root)
        const target = join(root, record.sessionID + ".jsonl")
        await rejectSymlinkTarget(target)

        let handle
        try {
          handle = await open(
            target,
            constants.O_WRONLY | constants.O_CREAT | constants.O_APPEND | NOFOLLOW,
            0o600,
          )
          await handle.writeFile(JSON.stringify(record) + "\n", "utf8")
          return true
        } finally {
          if (handle) await handle.close().catch(() => {})
        }
      } catch {
        return false
      }
    },
  }
}
