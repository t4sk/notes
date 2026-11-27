# event-parser

Scripts to
- Fetch EVM event logs for a contract over a block range
- Decode them with one or two ABIs (e.g. proxy and implementation)
- Filter the decoded logs by event name

## Setup

```shell
npm install
```

## Workflow

All three scripts refuse to overwrite an existing output path, so remove or rename old outputs before rerunning.

### 1. Fetch raw logs

Update input parameters

```shell
cp .env.sample.json .env.json
# edit .env.json
```

| Field         | Description                                                       |
| ------------- | ----------------------------------------------------------------- |
| `rpc_url`     | JSON-RPC endpoint used for `eth_getLogs`                          |
| `addr`        | Address whose logs are fetched                                    |
| `from_block`  | First block (inclusive)                                           |
| `to_block`    | Last block (inclusive)                                            |
| `chunk_size`  | Blocks per `eth_getLogs` request, to stay under provider limits   |
| `output_path` | Destination for the raw logs JSON (parent dirs are created)       |


Execute script to fetch logs

```shell
cat .env.json | npx ts-node src/get.ts
```

### 2. Decode logs with ABIs

Get ABI files of the contract and the execute this script to decode them.

```shell
npx ts-node src/parse.ts <path to raw logs> <path to output> <path to contract or proxy abi> [path to impl abi if proxy]
```

Each log is decoded with the primary ABI first; the implementation ABI is used as a fallback

### 3. Filter by event

```shell
npx ts-node src/filter.ts <path to parsed logs> <path to output> <event_name>
```

