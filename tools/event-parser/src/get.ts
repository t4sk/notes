import { ethers } from "ethers"
import fs from "fs"
import path from "path"
import * as Types from "./types"

type Input = {
  rpc_url: string
  addr: string
  from_block: number | string
  to_block: number | string
  chunk_size: number | string
  output_path: string
}

async function main() {
  const input = JSON.parse(fs.readFileSync(0, "utf8")) as Input

  const from_block = Number(input.from_block)
  const to_block = Number(input.to_block)
  const chunk_size = Number(input.chunk_size)

  if (
    !input.rpc_url ||
    !input.addr ||
    !input.output_path ||
    !Number.isSafeInteger(from_block) ||
    !Number.isSafeInteger(to_block) ||
    !Number.isSafeInteger(chunk_size) ||
    from_block < 0 ||
    to_block < from_block ||
    chunk_size <= 0
  ) {
    throw new Error("Invalid input parameters")
  }

  if (fs.existsSync(input.output_path)) {
    throw new Error(`Output path already exists: ${input.output_path}`)
  }

  const provider = new ethers.JsonRpcProvider(input.rpc_url)
  const data: Types.Log[] = []

  try {
    for (
      let start = from_block;
      start <= to_block;
      start += chunk_size
    ) {
      const end = Math.min(start + chunk_size - 1, to_block)

      console.log(`Querying blocks ${start} -> ${end}`)

      try {
        const logs = await provider.getLogs({
          address: input.addr,
          fromBlock: start,
          toBlock: end,
        })

        console.log(`Found ${logs.length} logs`)

        for (const log of logs) {
          data.push({
            block: log.blockNumber,
            tx: log.transactionHash,
            tx_idx: log.transactionIndex,
            idx: log.index,
            topics: log.topics,
            data: log.data,
          })
        }
      } catch (err) {
        console.error(
          `Failed chunk ${start}-${end}:`,
          err instanceof Error ? err.message : String(err),
        )
      }
    }
  } finally {
    fs.mkdirSync(path.dirname(input.output_path), { recursive: true })
    fs.writeFileSync(input.output_path, JSON.stringify(data, null, 2))

    console.log(`Wrote ${data.length} logs to ${input.output_path}`)
  }
}

main().catch((err) => {
  console.error(err)
  process.exitCode = 1
})
