# Dumbbell Desktop (Windows & macOS)

Offline-first, real-time synced desktop application for **Dumbbell Gym Management**, built with **Flutter**, **Riverpod**, and **SQLCipher (AES-256)** — matching the Dumbbell Web Design System.

---

## Key Features

- **Offline-First ACID Storage:** Encrypted local **SQLCipher (AES-256)** database with WAL mode so reception, check-ins, memberships, installments, expenses, and staff HR work seamlessly even without internet.
- **Real-Time & Queue-Ordered Sync:**
  - **350ms Outbox Push:** Local mutations are queued in `sync_outbox` with topological priority and `idempotency_key` deduplication.
  - **Laravel Reverb WebSocket + 15s Fallback Pull:** Instant delta updates ordered monotonically by `seq_id`.
  - **20-Min SHA-256 Checksum Self-Healing:** Automatic detection and reconciliation of any missed rows.
  - **Conflict Protection:** Append-only financial/check-in truth tables (`check_ins`, `transactions`, `expenses`, `penalties`), `sync_version` + field-level `changed_fields` merge, and `sync_conflicts` audit logging.
- **Strict Tenant & Branch Isolation:** Devices paired with a branch-scoped pairing code (`DMB-XXXX-XXXX`) are hardware-bound (`Machine ID`), branch-locked at staff login (`BCrypt`), and isolated at both the Cloud Sync API and local queries.
- **Instant USB QR / Barcode Check-In:** Sub-5ms local verification with Arabic keyboard layout auto-translation, per-branch daily check-in limit (`daily_checkin_limit`), freeze/debt checks, and 80mm thermal receipt printing.
- **Zero-Downtime Encrypted Backups:** Automatic hot snapshots every **6 hours** via SQLite `VACUUM INTO`, encrypted with **AES-256-GCM** and verified with **SHA-256** on restore (with optional secondary mirror path for USB / external drive).
- **Hardware-Bound Licensing:** Single-use pairing codes (`pairing_code_hash` cleared on activation), bearer tokens bound to `X-Machine-Id`, and offline **Ed25519** signed licenses.

---

## Project Structure

```text
lib/
├── app/
│   ├── config/          # Build-time environment & sync intervals (AppConfig)
│   ├── di/              # Riverpod providers
│   └── theme/           # Dumbbell Design System tokens & cached ThemeData
├── core/
│   ├── backup/          # AES-256-GCM hot backup & restore engine
│   ├── database/        # SQLCipher AES-256 local schema & migrations
│   ├── printing/        # 80mm thermal receipt generator
│   ├── scanner/         # USB barcode/QR helper (Arabic keyboard support)
│   ├── security/        # Ed25519 license verifier, MachineId, SecureVault
│   └── sync/            # BackgroundSyncEngine, ReverbWakeupClient, SyncApplier
├── features/            # Dashboard, Members, Memberships, Finance, Team/HR, PT/Nutrition, Admin
└── shared/              # DesktopShell, DumbbellSidebar, DS Widgets, PaginationBar
```

---

## Local Development & Testing

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

Run in debug mode (pointing to Stage or Production Cloud):

```bash
flutter run -d macos --dart-define=DUMBBELL_CLOUD_URL=https://dumbbell.stagebase.cloud
# or on Windows:
flutter run -d windows --dart-define=DUMBBELL_CLOUD_URL=https://dumbbell.stagebase.cloud
```

---

## Automated Builds (GitHub Actions)

Workflow: [`.github/workflows/build-windows.yml`](.github/workflows/build-windows.yml)

- **Windows:** Builds obfuscated native AOT binary + Inno Setup installer (`Dumbbell-Setup-v1.0.0.exe`).
- **macOS:** Builds obfuscated native AOT `.app` + compressed `.dmg` installer (`Dumbbell-Setup-v1.0.0.dmg`).

Download the latest installers from the **Artifacts** section of the latest successful run in **Actions**.

> **macOS First Launch Note:** If macOS Gatekeeper warns that the app is not notarized, open via **Right Click → Open** or run:
> ```bash
> xattr -cr /Applications/Dumbbell.app
> ```
