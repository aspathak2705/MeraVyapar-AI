# MeraVyapar AI

**A local-first money and procurement companion for India's small merchants.**

MeraVyapar AI turns the scattered records of a small business — bank and UPI SMS, udhar (credit) promises, supplier quotes and purchase orders — into one reliable ledger on the merchant's own phone. Core workflows run fully offline, and no merchant data is sent to any server.

| | |
|---|---|
| Platform | Android (Flutter) |
| Package | `com.meravyapar.ai` |
| Languages | English, Hindi, Marathi |
| Data store | On-device SQLite (WAL, foreign keys, versioned migrations) |
| Money model | Exact integer paise — no floating-point money arithmetic |

---

## Contents

- [Features](#features)
- [Architecture](#architecture)
- [Repository structure](#repository-structure)
- [Getting started](#getting-started)
- [Testing](#testing)
- [Building a release APK](#building-a-release-apk)
- [Privacy and security model](#privacy-and-security-model)
- [Known limitations](#known-limitations)
- [Documentation](#documentation)

---

## Features

### Money intelligence

- **Automatic capture** of bank and UPI SMS through a durable local queue with checkpointed incremental sync. OTP, promotional and failed-payment messages are filtered out.
- **Deterministic SMS parser** with a six-state lifecycle (settled, pending, failed, refund, reversal, non-financial) and a confidence gate. Raw SMS text is minimized after processing.
- **Canonical ledger** with SHA-256 evidence fingerprints for de-duplication and deletion tombstones, so a deleted entry is never resurrected by a later sync.
- **Passbook** with search and Money In / Money Out / Reconciled / Needs Review filters, transaction detail and category correction that never alters amount, direction or date.
- **Receivables and payment promises**, cash-flow outlook, expense breakdowns and a daily priority-actions list.
- **Statement import** (PDF / CSV) and notification-shade quick entry.

### KharidSaathi — procurement intelligence

- **Purchase requests** → **supplier quotations** → **landed-cost comparison** → **purchase order** → **supplier obligation**.
- Landed cost = quantity × unit price + GST + freight + other charges, computed in integer paise with basis-point GST.
- Comparison flags unit, specification and quantity mismatches rather than ranking on unit price alone, and benchmarks against bundled Agmarknet mandi reference prices.
- Quotation approval is atomic and single-use; an approved request can no longer be edited. Creating a purchase order never creates a payment.
- Deterministic, model-free learning from merchant-verified delivery and quality outcomes only.

### Platform

- PIN-protected workspace (PBKDF2-hashed PIN, attempt lockout).
- **Encrypted backup and restore** (AES-256-GCM, PBKDF2-HMAC-SHA256 with 600,000 iterations) with integrity check, schema-version guard and crash-safe rollback. The merchant chooses where the file is saved.
- Localization in English, Hindi and Marathi.

---

## Architecture

```
┌──────────────────────────── Flutter app (frontend/) ────────────────────────────┐
│  Presentation   screens, router, Riverpod providers                              │
│  Domain         SMS parser, category engine, reconciliation, landed cost,        │
│                 quotation comparison, cash-flow forecasting, procurement learning│
│  Data           repositories (all SQL lives here, never in widgets)              │
│  Storage        SQLite — canonical source of truth (schema v9)                   │
└──────────────────────────────────────────────────────────────────────────────────┘
        Android: SMS receiver · notification listener · quick-entry receiver

   backend/  (optional FastAPI service — not used by the mobile app)
```

Design rules:

- **Single source of truth.** The local database is canonical; every dashboard figure derives from it.
- **No hidden commitments.** Purchase orders and obligations are created only by an explicit merchant action.
- **Explainable intelligence.** Rules and exact arithmetic, no external model dependency.

---

## Repository structure

```
.
├── frontend/                 Flutter application
│   ├── lib/
│   │   ├── core/             database, backup, router, theme, localization, config
│   │   ├── features/         actions, auth, backup, capture, events, evidence, home,
│   │   │                     intelligence, memory, onboarding, procurement,
│   │   │                     reconciliation, transactions
│   │   └── l10n/             ARB files (en, hi, mr)
│   ├── android/              native Android project and Kotlin receivers
│   ├── test/                 unit and widget tests
│   └── integration_test/     on-device tests (real SQLite)
├── backend/                  optional FastAPI service (see below)
│   ├── app/                  api, features, models, repositories, services, gateway
│   ├── alembic/              database migrations
│   └── tests/                pytest suite
├── docs/                     benchmark methodology, dataset registry, release notes
├── .env.example              backend configuration template
├── docker-compose.yml        local Postgres / Redis for the backend
└── render.yaml               gateway deployment blueprint
```

---

## Getting started

### Prerequisites

- Flutter SDK (Dart `>=3.0 <4.0`) and the Android SDK
- JDK 17+ for Gradle
- An Android device or emulator (SMS capture needs a real device)

### Run the app

```bash
cd frontend
flutter pub get
flutter run
```

The first launch asks for a business name and a 4–6 digit PIN, then opens an empty dashboard. There is no sample data.

### Run the optional backend

The mobile app does not call the backend. It is kept for future cloud features.

```bash
cd backend
python -m venv venv
venv\Scripts\activate          # Windows;  source venv/bin/activate on macOS/Linux
pip install -r requirements.txt
cp ../.env.example .env        # fill in values; never commit .env
uvicorn app.main:app --reload
```

Production deployments must set `ENVIRONMENT=production` and an explicit `SUPABASE_JWT_SECRET`; the service refuses to start otherwise.

---

## Testing

```bash
# Flutter unit and widget tests
cd frontend && flutter test

# On-device tests against real SQLite (phone must be unlocked and awake)
flutter test integration_test/device_core_flows_test.dart -d <device-id>
flutter test integration_test/device_backup_test.dart -d <device-id>

# Backend
cd backend && python -m pytest -q
```

The on-device tests use synthetic data in isolated databases and cover SMS-to-ledger insertion with de-duplication, atomic purchase-order approval with exact landed cost, and the encrypted backup round trip.

---

## Building a release APK

Release builds are blocked unless a production application ID and signing key are configured. Create `frontend/android/key.properties` (git-ignored):

```properties
storeFile=/absolute/path/to/release-keystore.jks
storePassword=…
keyAlias=…
keyPassword=…
applicationId=com.meravyapar.ai
```

Then:

```bash
cd frontend
flutter build apk --release
# output: build/app/outputs/flutter-apk/app-release.apk
```

Keep the keystore and its passwords backed up. A lost key means installed copies can never be updated.

---

## Privacy and security model

- All merchant records stay on the device. The release build does not declare the `INTERNET` permission, and no cloud database, sync or external AI service is used.
- SMS is read only after the merchant grants permission; OTPs are discarded and raw message bodies are minimized after parsing.
- The workspace PIN is stored salted and hashed in secure storage with lockout after repeated failures.
- Backups are authenticated and encrypted (AES-256-GCM); a wrong passphrase or tampered file is rejected before any data is touched.
- Application data is excluded from Android auto-backup (`allowBackup=false`).

---

## Known limitations

- **Play Store distribution:** `READ_SMS` / `RECEIVE_SMS` require Google Play's SMS permission approval, which has not been obtained. Distribute the signed APK directly, or ship a build that relies on notification capture and statement import. See `docs/release/`.
- **Database at rest:** the SQLite file is not encrypted; it relies on Android's app sandbox and the PIN lock.
- **Languages:** the interface supports English, Hindi and Marathi only. Voice input and live market-price search are not implemented.
- **Accuracy figures** in `docs/algorithm_benchmark_and_evaluation.md` are measured on public datasets, not on real merchant data. Some use synthetic data and are upper bounds.
- **Backend:** the optional gateway's device enrollment is not production-ready and the service is not used by the app.

---

## Documentation

- [`docs/algorithm_benchmark_and_evaluation.md`](docs/algorithm_benchmark_and_evaluation.md) — parser and engine evaluation methodology and results
- [`docs/datasets/dataset_registry.md`](docs/datasets/dataset_registry.md) — dataset provenance
- [`docs/release/google_play_sms_policy_declaration.md`](docs/release/google_play_sms_policy_declaration.md) — Play Store SMS policy notes
