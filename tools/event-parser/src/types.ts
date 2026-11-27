export type Log = {
  block: number
  tx: string
  tx_idx: number
  idx: number
  topics: ReadonlyArray<string>
  data: string
}

export type ParsedLog = Log & {
  event: string | null
  signature?: string
  args?: Record<string, unknown>
  proxy: boolean
}
