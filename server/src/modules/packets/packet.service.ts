import { SERVER_CONSTANTS } from '../../config/constants.js';
import { ValidationError } from '../../shared/errors.js';
import type { DecodedMeshPacketHeader } from '../../shared/generated-protocol.js';
import { decodeWireInput, validatePacketBounds } from './packet.validator.js';

interface EphemeralRelayFrame {
  dedupKey: string;
  recipientHintHex: string;
  wireBase64: string;
  header: DecodedMeshPacketHeader;
  expiresAtMs: number;
}

export class PacketService {
  private readonly maxBridgePackets: number;
  private readonly bridgeTtlMs: number;
  private readonly relayBuffer = new Map<string, EphemeralRelayFrame>();

  constructor(
    maxBridgePackets = SERVER_CONSTANTS.MAX_RELAY_BRIDGE_PACKETS,
    bridgeTtlMs = SERVER_CONSTANTS.RELAY_BRIDGE_TTL_MS,
  ) {
    this.maxBridgePackets = maxBridgePackets;
    this.bridgeTtlMs = bridgeTtlMs;
  }

  validateWireFrame(input: { wireBase64?: string; wireHex?: string }): {
    valid: true;
    header: DecodedMeshPacketHeader;
  } {
    const bytes = decodeWireInput(input);
    const header = validatePacketBounds(bytes);
    return { valid: true, header };
  }

  /**
   * Ephemeral cross-network relay bridge: accepts strictly encrypted frames only.
   * Never stores plaintext messages or decrypts payloads.
   */
  enqueueEncryptedBridge(input: { wireBase64?: string; wireHex?: string }): {
    accepted: boolean;
    duplicate: boolean;
    header: DecodedMeshPacketHeader;
  } {
    const bytes = decodeWireInput(input);
    const header = validatePacketBounds(bytes);
    if (!header.encrypted) {
      throw new ValidationError('Relay bridge accepts strictly encrypted frames only');
    }

    const now = Date.now();
    this.pruneExpired(now);

    const dedupKey = `${header.messageId}:${header.chunkIndex}`;
    if (this.relayBuffer.has(dedupKey)) {
      return { accepted: false, duplicate: true, header };
    }

    if (this.relayBuffer.size >= this.maxBridgePackets) {
      const oldestKey = this.relayBuffer.keys().next().value;
      if (oldestKey !== undefined) {
        this.relayBuffer.delete(oldestKey);
      }
    }

    this.relayBuffer.set(dedupKey, {
      dedupKey,
      recipientHintHex: header.recipientHintHex,
      wireBase64: Buffer.from(bytes).toString('base64'),
      header,
      expiresAtMs: now + this.bridgeTtlMs,
    });

    return { accepted: true, duplicate: false, header };
  }

  pullEncryptedBridge(hintHex?: string, limit = 32): Array<{
    wireBase64: string;
    header: DecodedMeshPacketHeader;
  }> {
    const now = Date.now();
    this.pruneExpired(now);
    const normalizedHint = hintHex?.toLowerCase();
    const out: Array<{ wireBase64: string; header: DecodedMeshPacketHeader }> = [];

    for (const item of this.relayBuffer.values()) {
      if (normalizedHint && item.recipientHintHex !== normalizedHint) {
        continue;
      }
      out.push({ wireBase64: item.wireBase64, header: item.header });
      if (out.length >= limit) break;
    }
    return out;
  }

  bridgeDepth(): number {
    this.pruneExpired(Date.now());
    return this.relayBuffer.size;
  }

  private pruneExpired(nowMs: number): void {
    for (const [k, v] of this.relayBuffer.entries()) {
      if (v.expiresAtMs <= nowMs) {
        this.relayBuffer.delete(k);
      }
    }
  }
}
