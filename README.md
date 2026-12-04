# BLE Advertising Mesh

Offline peer-to-peer messaging over BLE advertising, with an optional Node.js backend for directory lookup, validation, relays, telemetry, and cross-network bridging.

## Repository Structure

```text
ble-mesh/
├── README.md
├── .gitignore
├── docker-compose.yml
├── docs/
│   ├── protocol.md
│   ├── schema.md
│   └── threat-model.md
├── packages/
│   ├── protocol/
│   │   ├── packet.schema.json
│   │   ├── codegen/
│   │   │   ├── generate-dart.ts
│   │   │   └── generate-ts.ts
│   │   └── fixtures/
│   │       ├── sample-dm.json
│   │       └── sample-broadcast.json
│   └── crypto-test-vectors/
├── app/
│   ├── pubspec.yaml
│   ├── analysis_options.yaml
│   ├── android/
│   │   └── app/src/main/kotlin/com/blemash/
│   │       ├── BleAdvertiser.kt
│   │       ├── BleScanner.kt
│   │       ├── ForegroundService.kt
│   │       └── BleMeshPlugin.kt
│   ├── ios/
│   ├── lib/
│   │   ├── main.dart
│   │   ├── app.dart
│   │   ├── core/
│   │   │   ├── config/
│   │   │   │   ├── env.dart
│   │   │   │   └── constants.dart
│   │   │   ├── di/
│   │   │   │   └── service_locator.dart
│   │   │   ├── errors/
│   │   │   │   ├── failures.dart
│   │   │   │   └── exceptions.dart
│   │   │   └── utils/
│   │   │       ├── logger.dart
│   │   │       └── result.dart
│   │   ├── features/
│   │   │   ├── onboarding/
│   │   │   │   ├── data/
│   │   │   │   ├── domain/
│   │   │   │   └── presentation/
│   │   │   ├── contacts/
│   │   │   │   ├── data/
│   │   │   │   ├── domain/
│   │   │   │   └── presentation/
│   │   │   ├── chat/
│   │   │   │   ├── data/
│   │   │   │   ├── domain/
│   │   │   │   └── presentation/
│   │   │   ├── mesh/
│   │   │   │   ├── data/
│   │   │   │   ├── domain/
│   │   │   │   └── presentation/
│   │   │   └── settings/
│   │   │       ├── data/
│   │   │       ├── domain/
│   │   │       └── presentation/
│   │   ├── mesh_core/
│   │   │   ├── framing/
│   │   │   │   ├── packet.dart
│   │   │   │   ├── serializer.dart
│   │   │   │   └── chunker.dart
│   │   │   ├── crypto/
│   │   │   │   ├── identity.dart
│   │   │   │   ├── box.dart
│   │   │   │   └── hint.dart
│   │   │   ├── routing/
│   │   │   │   ├── dedup.dart
│   │   │   │   ├── ttl.dart
│   │   │   │   └── scheduler.dart
│   │   │   └── transport/
│   │   │       └── ble_transport.dart
│   │   ├── infrastructure/
│   │   │   ├── ble/
│   │   │   │   ├── ble_platform.dart
│   │   │   │   └── ble_event_stream.dart
│   │   │   ├── db/
│   │   │   │   ├── app_database.dart
│   │   │   │   ├── daos/
│   │   │   │   │   ├── seen_packet_dao.dart
│   │   │   │   │   ├── relay_queue_dao.dart
│   │   │   │   │   └── message_dao.dart
│   │   │   │   └── migrations/
│   │   │   │       ├── v1_initial.dart
│   │   │   │       └── v2_contacts_and_keys.dart
│   │   │   └── api/
│   │   │       ├── api_client.dart
│   │   │       └── endpoints/
│   │   │           ├── directory_api.dart
│   │   │           └── health_api.dart
│   │   └── shared/
│   │       └── widgets/
│   └── test/
│       ├── mesh_core/
│       │   ├── framing_test.dart
│       │   ├── chunker_test.dart
│       │   └── crypto_test.dart
│       └── integration/
└── server/
    ├── package.json
    ├── tsconfig.json
    ├── .env.example
    ├── Dockerfile
    ├── src/
    │   ├── index.ts
    │   ├── app.ts
    │   ├── config/
    │   │   ├── env.ts
    │   │   └── constants.ts
    │   ├── modules/
    │   │   ├── directory/
    │   │   │   ├── directory.routes.ts
    │   │   │   ├── directory.controller.ts
    │   │   │   ├── directory.service.ts
    │   │   │   ├── directory.repository.ts
    │   │   │   └── directory.schema.ts
    │   │   ├── packets/
    │   │   │   ├── packet.routes.ts
    │   │   │   ├── packet.controller.ts
    │   │   │   ├── packet.service.ts
    │   │   │   └── packet.validator.ts
    │   │   └── health/
    │   │       └── health.routes.ts
    │   ├── middleware/
    │   │   ├── error-handler.ts
    │   │   ├── rate-limit.ts
    │   │   └── request-logger.ts
    │   ├── infra/
    │   │   ├── db/
    │   │   │   ├── client.ts
    │   │   │   ├── migrations/
    │   │   │   │   └── 001_init.sql
    │   │   │   └── seed.ts
    │   │   └── logger.ts
    │   └── shared/
    │       ├── types.ts
    │       └── errors.ts
    ├── test/
    │   ├── unit/
    │   └── integration/
    └── scripts/
        └── dev.sh
```

## Development Phases

### Phase 1 - Raw Beacon

- [ ] Create the monorepo folders and baseline configuration files.
- [ ] Scaffold the Flutter Android project.
- [ ] Implement `BleAdvertiser.kt`.
- [ ] Implement `BleScanner.kt`.
- [ ] Implement `BleMeshPlugin.kt` with MethodChannel and EventChannel entry points.
- [ ] Implement the Flutter BLE platform and event stream adapters.
- [ ] Add Company ID `0xFFFF` and magic byte `0xA1` constants.
- [ ] Create a BLE debug/payload status screen.
- [ ] Test with two Android phones in airplane mode.
- [ ] Verify that a hardcoded 16-byte manufacturer payload round-trips.

**Milestone:** Phone A sends `HELLO` to Phone B over BLE with no network or backend.

### Phase 2 - Binary Framing and Chunking

- [ ] Draft the binary packet specification in `docs/protocol.md`.
- [ ] Draft `packages/protocol/packet.schema.json`.
- [ ] Add Dart packet framing and serialization.
- [ ] Implement message chunking and reassembly.
- [ ] Add SQLite database setup and initial message migration.
- [ ] Add framing and chunker unit tests.
- [ ] Add protocol fixtures for direct messages and broadcasts.
- [ ] Add protocol code generation for Dart and TypeScript.
- [ ] Add a basic backend packet validator that reuses the protocol package.
- [ ] Test a 500-character message split into three packets and reassembled intact.

**Milestone:** Framing and chunking tests pass, including an on-device three-chunk round trip.

### Phase 3 - Store-and-Forward Relay

- [ ] Implement seen-packet deduplication.
- [ ] Implement TTL and replay-window rules.
- [ ] Implement the round-robin broadcast scheduler.
- [ ] Create relay queue and seen-packet repositories.
- [ ] Implement relay, eviction, and queue overflow policies.
- [ ] Add seen-packet and relay-queue DAOs and migrations.
- [ ] Make the relay queue survive app restart.
- [ ] Create the mesh status/presentation screen.
- [ ] Scaffold the backend health module and local Docker setup.
- [ ] Run a three-phone test: A sends to B, A goes offline, and B relays toward C.

**Milestone:** Store-and-forward relay works across three phones and queue state persists.

### Phase 4 - Zero-Knowledge Encryption

- [ ] Implement Ed25519/X25519 identity generation and storage.
- [ ] Implement sealed-box or XChaCha20-Poly1305 encryption.
- [ ] Implement the truncated SHA-256 recipient hint.
- [ ] Add identity generation screens.
- [ ] Add contact QR display and QR scanner screens.
- [ ] Add contact, key, and migration storage.
- [ ] Import and run cross-language crypto test vectors.
- [ ] Implement the directory routes, controller, service, repository, and schema.
- [ ] Add the directory database migration.
- [ ] Store only `(hint, public_key, registered_at, expires_at)` in the directory.
- [ ] Verify relay nodes receive and log only ciphertext.
- [ ] Test hint lookup and end-to-end encrypted delivery.

**Milestone:** A ciphertext relay succeeds and the directory resolves a hint to a recipient public key.

### Phase 5 - Battery Tuning and Backend Hardening

- [ ] Implement persisted duty-cycle preferences.
- [ ] Implement adaptive scanning and advertising policies.
- [ ] Add battery mode and diagnostic screens.
- [ ] Implement the Android foreground service.
- [ ] Implement API client and directory/health endpoints.
- [ ] Add rate limiting and request logging.
- [ ] Add server unit and integration tests.
- [ ] Add Docker and deployment configuration.
- [ ] Run a five-phone stress test.
- [ ] Verify stable operation, queue bounds, memory use, and battery telemetry.

**Milestone:** Five phones operate stably and the backend runs behind rate limiting.

## Backend Database

```sql
CREATE TABLE directory (
  hint           BYTEA PRIMARY KEY,
  public_key     BYTEA NOT NULL,
  registered_at  TIMESTAMPTZ DEFAULT now(),
  expires_at     TIMESTAMPTZ
);
```

- `hint` is a 4-byte truncated SHA-256 recipient hint.
- `public_key` is a 32-byte X25519 public key.
- The packet gateway validates packet structure and bounds only.
- The backend must never receive or log plaintext messages.
- The backend must not store message content.

## Architecture Rules

| Layer | May import | Must not import |
|---|---|---|
| `app/lib/mesh_core/` | Pure Dart | Flutter, `infrastructure/`, `features/` |
| `app/lib/features/*/domain/` | `mesh_core/`, own `data/` | Other features' `data/`, `infrastructure/` |
| `app/lib/features/*/data/` | `infrastructure/`, own `domain/` | Other features' presentation |
| `app/lib/infrastructure/` | `mesh_core/`, platform APIs | `features/` |
| `server/src/modules/*` | `server/src/infra/`, `server/src/shared/` | Other modules' internals |

- Flutter feature code must follow the feature-first `data/domain/presentation` layout.
- Kotlin BLE code must stay under `app/android/` and be exposed only through `BleMeshPlugin.kt`.
- `mesh_core/` must remain pure Dart and unit-testable outside Flutter.
- The protocol schema must remain the shared source of truth across Dart, TypeScript, and Kotlin.
- Phone-to-phone BLE operation must remain fully functional with no backend dependency.
