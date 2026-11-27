import fs from "fs"
import path from "path"
import * as Types from "./types"

function main() {
  const args = process.argv.slice(2)
  const [filePath, outPath, eventName] = args

  if (args.length !== 3) {
    console.error(
      "Usage: ts-node src/filter.ts <file_path> <output_path> <event_name>",
    )
    process.exitCode = 1
    return
  }

  if (fs.existsSync(outPath)) {
    throw new Error(`Output path already exists: ${outPath}`)
  }

  const logs = JSON.parse(fs.readFileSync(filePath, "utf8")) as Types.ParsedLog[]

  if (!Array.isArray(logs)) {
    throw new Error(`Expected an array of logs in ${filePath}`)
  }

  const filtered = logs.filter((log) => log.event === eventName)

  fs.mkdirSync(path.dirname(outPath), { recursive: true })
  fs.writeFileSync(outPath, JSON.stringify(filtered, null, 2) + "\n")

  console.log(`Wrote ${filtered.length} / ${logs.length} logs to ${outPath}`)
}

try {
  main()
} catch (err) {
  console.error(err)
  process.exitCode = 1
}
