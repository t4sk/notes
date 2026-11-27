import { ethers } from "ethers"
import fs from "fs"
import path from "path"
import * as Types from "./types"

const PROGRESS_INTERVAL = 10_000

function jsonValue(value: unknown): unknown {
  if (typeof value === "bigint") {
    return value.toString()
  }

  if (Array.isArray(value)) {
    return value.map(jsonValue)
  }

  if (value && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value).map(([key, item]) => [key, jsonValue(item)]),
    )
  }

  return value
}

type EventCounts = Map<string, { name: string; count: number }>

function collectEvents(iface: ethers.Interface): EventCounts {
  const counts: EventCounts = new Map()

  iface.forEachEvent((fragment) => {
    counts.set(fragment.topicHash, { name: fragment.name, count: 0 })
  })

  return counts
}

function decode(iface: ethers.Interface, log: Types.Log) {
  try {
    return iface.parseLog({ topics: log.topics, data: log.data })
  } catch {
    return null
  }
}

function format(
  log: Types.Log,
  parsed: ethers.LogDescription,
  proxy: boolean,
): Types.ParsedLog {
  const args = Object.fromEntries(
    parsed.fragment.inputs.map((input, i) => [
      input.name || String(i),
      jsonValue(parsed.args[i]),
    ]),
  )

  return {
    ...log,
    event: parsed.name,
    signature: parsed.signature,
    args,
    proxy,
  }
}

function parse(
  log: Types.Log,
  primary: ethers.Interface,
  secondary?: ethers.Interface,
): Types.ParsedLog {
  const primaryParsed = decode(primary, log)

  if (primaryParsed) {
    return format(log, primaryParsed, Boolean(secondary))
  }

  if (secondary) {
    const secondaryParsed = decode(secondary, log)

    if (secondaryParsed) {
      return format(log, secondaryParsed, false)
    }
  }

  return { ...log, event: null, proxy: false }
}

function main() {
  const args = process.argv.slice(2)
  const [rawPath, outputPath, primaryPath, secondaryPath] = args

  if (args.length < 3 || args.length > 4) {
    console.error(
      "Usage: ts-node src/parse.ts <raw_path> <output_path> <proxy_abi> [impl_abi]",
    )
    process.exitCode = 1
    return
  }

  if (fs.existsSync(outputPath)) {
    throw new Error(`Output path already exists: ${outputPath}`)
  }

  const primary = new ethers.Interface(
    JSON.parse(fs.readFileSync(primaryPath, "utf8")),
  )
  const secondary = secondaryPath
    ? new ethers.Interface(JSON.parse(fs.readFileSync(secondaryPath, "utf8")))
    : undefined
  const logs = JSON.parse(fs.readFileSync(rawPath, "utf8"))

  if (!Array.isArray(logs)) {
    throw new Error(`Expected an array of logs in ${rawPath}`)
  }

  const primaryEvents = collectEvents(primary)
  const secondaryEvents = secondary ? collectEvents(secondary) : undefined

  const parsed: Types.ParsedLog[] = []
  let unparsed = 0

  for (let i = 0; i < logs.length; i++) {
    const result = parse(logs[i] as Types.Log, primary, secondary)

    parsed.push(result)

    if (result.event === null) {
      unparsed++
    } else {
      const counts = secondary && !result.proxy ? secondaryEvents : primaryEvents
      const event = counts?.get(result.topics[0])

      if (event) {
        event.count++
      }
    }

    if ((i + 1) % PROGRESS_INTERVAL === 0) {
      console.log(`Parsed ${i + 1} / ${logs.length} logs`)
    }
  }

  fs.mkdirSync(path.dirname(outputPath), { recursive: true })
  fs.writeFileSync(outputPath, JSON.stringify(parsed, null, 2) + "\n")

  console.log(
    `Parsed ${parsed.length - unparsed} / ${parsed.length} logs to ${outputPath}`,
  )

  console.log("Event counts:")
  console.log("primary:")
  for (const { name, count } of primaryEvents.values()) {
    console.log(`  ${name}: ${count}`)
  }

  if (secondaryEvents) {
    console.log("secondary:")
    for (const { name, count } of secondaryEvents.values()) {
      console.log(`  ${name}: ${count}`)
    }
  }
}

try {
  main()
} catch (err) {
  console.error(err)
  process.exitCode = 1
}
