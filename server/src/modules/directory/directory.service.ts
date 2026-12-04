import { sha256 } from '@noble/hashes/sha2.js';
import { NotFoundError, ValidationError } from '../../shared/errors.js';
import { PROTOCOL_CONSTANTS } from '../../shared/generated-protocol.js';
import type { DirectoryRecord, DirectoryRepository } from './directory.repository.js';
import { decodePublicKey32, type RegisterDirectoryInput } from './directory.schema.js';

export interface PublicDirectoryEntryDto {
  hint: string;
  publicKeyHex: string;
  publicKeyBase64: string;
  registeredAt: string;
  expiresAt: string | null;
}

export class DirectoryService {
  private readonly repository: DirectoryRepository;
  private readonly defaultTtlDays: number;

  constructor(repository: DirectoryRepository, defaultTtlDays = 30) {
    this.repository = repository;
    this.defaultTtlDays = defaultTtlDays;
  }

  async register(input: RegisterDirectoryInput): Promise<PublicDirectoryEntryDto> {
    let publicKey: Buffer;
    try {
      publicKey = decodePublicKey32(input.publicKey);
    } catch (err) {
      throw new ValidationError(
        err instanceof Error ? err.message : 'Invalid X25519 public key',
      );
    }

    const derivedHint = Buffer.from(sha256(publicKey).slice(0, PROTOCOL_CONSTANTS.HINT_BYTES));
    const derivedHintHex = derivedHint.toString('hex');
    if (input.hint && input.hint !== derivedHintHex) {
      throw new ValidationError(
        `Provided hint (${input.hint}) does not match SHA-256(publicKey)[0..4] (${derivedHintHex})`,
      );
    }

    const ttlDays = input.expiresInDays ?? this.defaultTtlDays;
    const expiresAt = new Date(Date.now() + ttlDays * 86_400_000);
    const saved = await this.repository.upsert({
      hint: derivedHint,
      publicKey,
      expiresAt,
    });
    return DirectoryService.toDto(saved);
  }

  async resolve(hintHex: string): Promise<PublicDirectoryEntryDto> {
    const hint = Buffer.from(hintHex, 'hex');
    const found = await this.repository.findByHint(hint);
    if (!found) {
      throw new NotFoundError(`No active public key registered for hint ${hintHex}`);
    }
    return DirectoryService.toDto(found);
  }

  async stats(): Promise<{ activeEntries: number }> {
    return { activeEntries: await this.repository.countActive() };
  }

  static toDto(record: DirectoryRecord): PublicDirectoryEntryDto {
    return {
      hint: record.hint.toString('hex'),
      publicKeyHex: record.publicKey.toString('hex'),
      publicKeyBase64: record.publicKey.toString('base64'),
      registeredAt: record.registeredAt.toISOString(),
      expiresAt: record.expiresAt ? record.expiresAt.toISOString() : null,
    };
  }
}
