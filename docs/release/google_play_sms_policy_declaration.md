# Google Play SMS Permissions Policy & Distribution Declaration
**Application:** MeraVyapar AI + KharidSaathi  
**Date:** 2026-11-30  
**Policy Status:** **NOT SUBMITTED / APPROVAL NOT OBTAINED**  

---

## 1. Declared SMS Permissions & Core Justification
`frontend/android/app/src/main/AndroidManifest.xml` declares:
- `android.permission.RECEIVE_SMS` (used by `com.shounakmulay.telephony.sms.IncomingSmsReceiver` for real-time bank/UPI SMS broadcast capture)
- `android.permission.READ_SMS` (used by `SmsService.syncInbox` for bounded, checkpointed incremental recovery of missed transactional SMS when background broadcasts are throttled by OEM battery managers)

### Technical Scope & Privacy Controls
1. **Explicit Consent**: Capture never starts silently; `PermissionSettingsScreen` explains scope and requests runtime permission via `Permission.sms.request()`.
2. **Strict Financial Relevance Filter**: `SmsParser.parse()` filters out OTPs, promotional messages, loan offers, balance-only alerts, and failed/declined messages before any SQLite write. OTPs are never stored.
3. **Raw SMS Minimization**: `LocalSmsCaptureRepository` clears `raw_body = NULL` in `sms_processing_queue` immediately upon terminal processing (`processed`, `duplicate`, `ignored`), retaining only SHA-256 `evidence_fingerprint` and canonical transaction reference.
4. **100% Local-First Storage**: Zero raw SMS text or financial records are transmitted off-device or logged in `debugPrint`.

---

## 2. Google Play Policy Blocker vs Controlled Pilot Route

### Public Google Play Store Distribution (**POLICY BLOCKER**)
- Google Play's **Permissions and APIs that Access Sensitive Information (SMS & Call Log)** policy restricts `RECEIVE_SMS` and `READ_SMS` to narrow core-functionality categories (Default SMS handler, Backup/Restore, Caller ID, Enterprise).
- Standalone personal/merchant accounting and expense-tracking apps are **frequently rejected** during Play Console Permissions Declaration review unless an explicit Play Policy exception is granted, or `RECEIVE_SMS`/`READ_SMS` are removed in favor of `NotificationListenerService` (`BIND_NOTIFICATION_LISTENER_SERVICE`, already implemented in `FinancialNotificationListenerService.kt`) + manual statement import.
- **No Google Play approval has been obtained.**

### Controlled Pilot Distribution (Sideloaded / Private Merchant APK)
- For controlled real-merchant pilot testing, distribute a **release-signed private APK** (after provisioning production `applicationId` and release keystore).
- Sideloaded Android builds retain full `RECEIVE_SMS` / `READ_SMS` + `NotificationListenerService` functionality with explicit runtime user consent.
- For any future **Play Store public track**, either obtain Play Console SMS declaration approval OR strip `RECEIVE_SMS`/`READ_SMS` in a Play-specific flavor relying on `FinancialNotificationListenerService` + PDF/CSV statement import.
