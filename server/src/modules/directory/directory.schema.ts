import { z } from 'zod';
import { PROTOCOL_CONSTANTS } from '../../shared/generated-protocol.js';

export const HintParamSchema = z
  .string()
  .trim()
  .regex(/^[0-9a-fA-F]{8}$/, 'hint must be an 8-character hex string (4 bytes)')
  .transform((s) => s.toLowerCase());

export const RegisterDirectorySchema = z.object({
  publicKey: z
    .string()
    .trim()
    .min(40, 'publicKey must encode 32 bytes in hex or base64')
    .max(128),
  hint: z
    .string()
    .trim()
    .regex(/^[0-9a-fA-F]{8}$/, 'hint must be 4 bytes in hex')
    .transform((s) => s.toLowerCase())
    .optional(),
  expiresInDays: z.coerce.number().int().min(1).max(365).optional(),
});

export type RegisterDirectoryInput = z.infer<typeof RegisterDirectorySchema>;

export function decodePublicKey32(encoded: string): Buffer {
  const trimmed = encoded.trim();
  let bytes: Buffer;
  if (/^[0-9a-fA-F]{64}$/.test(trimmed)) {
    bytes = Buffer.from(trimmed, 'hex');
  } else {
    bytes = Buffer.from(trimmed, 'base64');
  }
  if (bytes.length !== PROTOCOL_CONSTANTS.PUBLIC_KEY_BYTES) {
    throw new Error(`Expected ${PROTOCOL_CONSTANTS.PUBLIC_KEY_BYTES}-byte X25519 public key, got ${bytes.length}`);
  }
  return bytes;
}
