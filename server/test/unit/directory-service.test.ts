import { x25519 } from '@noble/curves/ed25519.js';
import { sha256 } from '@noble/hashes/sha2.js';
import { describe, expect, it } from 'vitest';
import { InMemoryDirectoryRepository } from '../../src/modules/directory/directory.repository.js';
import { DirectoryService } from '../../src/modules/directory/directory.service.js';
import { NotFoundError, ValidationError } from '../../src/shared/errors.js';

describe('DirectoryService', () => {
  it('registers a 32-byte X25519 key, derives 4-byte SHA-256 hint, and resolves it', async () => {
    const repo = new InMemoryDirectoryRepository();
    const service = new DirectoryService(repo, 30);

    const sk = new Uint8Array(32).fill(0x2a);
    const pk = Buffer.from(x25519.getPublicKey(sk));
    const expectedHint = Buffer.from(sha256(pk).slice(0, 4)).toString('hex');

    const created = await service.register({
      publicKey: pk.toString('base64'),
      hint: expectedHint,
      expiresInDays: 7,
    });

    expect(created.hint).toBe(expectedHint);
    expect(created.publicKeyHex).toBe(pk.toString('hex'));

    const resolved = await service.resolve(expectedHint);
    expect(resolved.publicKeyBase64).toBe(pk.toString('base64'));
  });

  it('rejects mismatched hint or malformed key length and returns NotFoundError on missing hint', async () => {
    const repo = new InMemoryDirectoryRepository();
    const service = new DirectoryService(repo, 30);

    const pk = Buffer.from(x25519.getPublicKey(new Uint8Array(32).fill(0x19)));
    await expect(
      service.register({ publicKey: pk.toString('hex'), hint: '00000000' }),
    ).rejects.toThrow(ValidationError);

    await expect(service.register({ publicKey: 'abcd' })).rejects.toThrow(ValidationError);
    await expect(service.resolve('deadbeef')).rejects.toThrow(NotFoundError);
  });
});
