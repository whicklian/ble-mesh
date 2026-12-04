# BLE Advertising Mesh — Binary Packet Protocol Specification (v1)

## 1. Transport Framing (BLE Manufacturer Specific Data)

All packets transmitted over Bluetooth Low Energy use Advertising Data (AD) Type `0xFF` (**Manufacturer Specific Data**) with:

- **Company ID**: `0xFFFF` (Bluetooth SIG reserved testing/development ID, encoded little-endian `[0xFF, 0xFF]` on the air by Android/iOS BLE stacks).
- **Magic Byte**: `0xA1` at manufacturer payload offset `0`.

Android API 26+ supports **BLE 5.0 Extended Advertising** (`AdvertisingSetParameters`), carrying up to **251 bytes** of manufacturer payload per frame. For older hardware restricted to **BLE 4.2 Legacy Advertising**, the maximum manufacturer payload is **27 bytes** (31-byte total AD cap minus 4 bytes AD header + Company ID).

## 2. Phase 1 Raw Beacon Frame (16 Bytes)

Used for initial hardware verification and discovery (`version = 0`):

| Offset | Size | Field | Description |
|---:|---:|---|---|
| 0 | 1 | `magic` | `0xA1` |
| 1 | 1 | `versionFlags` | `0x00` (raw beacon v0) |
| 2..3 | 2 | `sequence` | `uint16` big-endian beacon sequence |
| 4..9 | 6 | `senderTag` | 6-byte ephemeral node tag |
| 10..14 | 5 | `payload` | 5 ASCII bytes (default `"HELLO"`) |
| 15 | 1 | `crc8` | CRC-8-CCITT over bytes `0..14` |

Total manufacturer payload length: **16 bytes exact**.

## 3. Version 1 Mesh Packet Frame (`18..251` Bytes)

### Header (16 Bytes)

| Offset | Size | Field | Encoding / Bit Layout |
|---:|---:|---|---|
| 0 | 1 | `magic` | `0xA1` |
| 1 | 1 | `versionFlags` | Bits 7..4: `version` (`1`), Bit 3: `encrypted` (`0/1`), Bits 2..0: `packetType` (`0=beacon, 1=dm, 2=broadcast, 3=ack, 4=keyAnnounce`) |
| 2 | 1 | `ttl` | `uint8` remaining hops (`0..15`, default `5`) |
| 3 | 1 | `hopCount` | `uint8` traversed hops (`0..15`, starts at `0`, incremented by `1` on each relay) |
| 4..7 | 4 | `messageId` | `uint32` big-endian message identifier |
| 8 | 1 | `chunkIndex` | `uint8` 0-based chunk index (`0..254`) |
| 9 | 1 | `chunkTotal` | `uint8` total chunk count (`1..255`) |
| 10..13 | 4 | `recipientHint` | 4-byte truncated SHA-256 of recipient X25519 public key (`0xFFFFFFFF` for broadcast) |
| 14 | 1 | `payloadLength` | `uint8` payload byte count (`0..233`) |
| 15 | 1 | `codecFlags` | Bits 7..4: `priority` (`0..3`), Bits 3..0: `codec` (`0=rawUtf8, 1=xchacha20Poly1305Sealed, 2=ed25519Signed`) |

### Body (`0..233` Bytes)

- Offset `16 .. 16 + payloadLength - 1`: raw payload bytes (ciphertext when `encrypted = 1`).

### Trailer (2 Bytes)

- Offset `16 + payloadLength .. 17 + payloadLength`: `uint16` big-endian **CRC-16-CCITT-FALSE** (`poly = 0x1021`, `init = 0xFFFF`) computed over bytes `0 .. 16 + payloadLength - 1`.

## 4. Chunking & Reassembly

- Default chunk payload size in BLE 5 Extended mode: **180 bytes**. A 500-byte UTF-8 message splits into `ceil(500 / 180) = 3` packets (`180 + 180 + 140` bytes payload; max wire size `198` bytes <= `251`).
- In BLE 4.2 Legacy compatibility mode (`maxChunkPayload = 9` bytes), each packet is at most `18 + 9 = 27` bytes.
- Reassembly key is `(messageId, chunkTotal)`; out-of-order chunks are accepted until all `0..chunkTotal-1` arrive or the reassembly window expires.

## 5. Relay, TTL, and Deduplication Rules

1. Validate `magic == 0xA1`, packet bounds, and `crc16` (or `crc8` for v0 beacon).
2. Deduplicate by `(messageId, chunkIndex)` inside the replay window (`300_000 ms` / 5 min) backed by persistent SQLite (`seen_packets`).
3. If `ttl > 0` and packet is not exclusively consumed (e.g., broadcast or non-matching `recipientHint`):
   - Decrement `ttl` by 1, increment `hopCount` by 1, recompute `crc16`, and enqueue in `relay_queue`.
4. Relay queue capacity is bounded (`256` frames); overflow evicts lowest-priority / oldest entries first.
5. Round-robin scheduler drains queued packets across messages to prevent large multi-chunk transfers from starving single-packet messages.
