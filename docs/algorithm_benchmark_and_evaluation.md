# Algorithm Benchmark and Evaluation Framework
## VyaparSutra (SMS Financial Intelligence) & KharidNiti (KharidSaathi Procurement Intelligence)
**Version:** 1.1.0-freeze | **Status:** Baseline Audited & Refined

---

## 1. Executive Summary & Benchmark Scope

MeraVyapar AI operates entirely on-device under strict zero-cloud, privacy-preserving, and low-resource constraints. Its proprietary intelligence stack comprises two core deterministic algorithm families:

1. **VyaparSutra**: High-precision SMS financial transaction intelligence, lifecycle state machine, deterministic heuristic confidence scoring, Financial Integrity Gate, and canonical ledger integration.
2. **KharidNiti**: Procurement decision copilot, exact integer landed-cost engine, rate-normalized dual-signal Empirical Bayes reliability estimator, and on-device multi-attribute utility preference learner.

This benchmark and evaluation framework establishes rigorous, repeatable, and automated criteria to measure accuracy, edge efficiency, latency, memory footprint, and regression boundaries across both algorithm families.

---

## 2. Architecture & Provenance Separation

| Component | Baseline Provenance | Enhanced MeraVyapar AI Implementation |
| :--- | :--- | :--- |
| **SMS Regex Foundations** | Adapted from open-source SpendSense banking patterns | Verb-first & amount-first separation, prefix/postfix currency (`INR 500` / `500.00 INR`), UPI handle parsing, Indian banking sender aliases. |
| **Paise-Integer Arithmetic** | MeraVyapar AI Original | Exact integer conversion (`parsePaise`), zero floating-point drift, full ledger reconciliation. |
| **Lifecycle State Machine** | MeraVyapar AI Original | 6 explicit states (`settled`, `pending`, `failed`, `refund`, `reversal`, `nonFinancial`). |
| **Financial Integrity Gate** | MeraVyapar AI Original | Deterministic multi-attribute heuristic gating ($C_{\text{overall}} \ge 0.60, C_{\text{direction}} \ge 0.80, C_{\text{amount}} \ge 0.80$), pending quarantine. Ledger unpolluted. |
| **Tombstone Deduplication** | MeraVyapar AI Original | SHA-256 fingerprinting + `tableEvidenceTombstones` check prevents deleted transaction resurrect. |
| **Evidence vs Transaction Identity** | MeraVyapar AI Original | Distinguishes evidence identity (`idempotency_key = sms_$shaHash`) from financial event identity (`bankRefNo` + `transaction_type`). Refunds/reversals sharing bankRefNo with debits are preserved. |
| **Counterparty Memory** | MeraVyapar AI Original | Local merchant counterparty override dictionary with categorization inheritance. |
| **Total Landed Cost (TLC)** | MeraVyapar AI Original | Scaled-integer minor units (paise), GST inclusive/exclusive calculation, freight & misc itemization. |
| **Supplier Reliability Engine**| MeraVyapar AI Original | Rate-normalized dual-signal Empirical Bayes with Laplace smoothing ($\alpha=2, \mu_0=0.50$): 60% on-time fulfillment, 40% accepted quality. Eliminates small-sample ($N=1$) bias. |
| **Learning Signal Separation** | MeraVyapar AI Original | Decouples supplier performance learning (isolated to Supplier Memory) from merchant preference weights ($w_p, w_r, w_l$). |
| **Preference Learning (MAUT)** | MeraVyapar AI Original | Model-free multi-attribute utility adaptation ($\eta=0.05, [0.10, 0.70]$ bounding), override tracking. |
| **Unit Normalization** | MeraVyapar AI Original | Rule-based canonical equivalence map (`kg`/`kgs`/`kilograms`, `ton`/`tonne`/`mt`, `pc`/`pcs`). |

---

## 3. Ground-Truth Dataset Strategy & Privacy Compliance

To guarantee 100% compliance with DPDP Act (India) and strict local-first privacy:
- **Zero Production Data Leakage**: No merchant financial records, customer phone numbers, bank accounts, or supplier quotes are ever harvested, synchronized, or stored centrally.
- **Evaluation Corpus Requirements**:
  - Future live accuracy evaluation requires an explicitly consented, locally evaluated, anonymized benchmark corpus.
  - Current verification is executed via automated unit test scenarios validating deterministic rules, arithmetic, state transitions, and edge cases.
- **Reporting Standard**:
  - Capabilities verified via unit tests are marked as `VERIFIED IN CI UNIT SUITE`.
  - Real-world field accuracy across uncurated merchant SMS corpora is marked as `NOT YET MEASURED (Awaiting In-Situ Pilot Dataset)`.

---

## 4. VyaparSutra Benchmark Matrix

### 4.1 Classification & Extraction Metrics

| Task / Attribute | Evaluation Metric | Baseline (SpendSense-derived) | VyaparSutra Implementation | Evaluation Status |
| :--- | :--- | :--- | :--- | :--- |
| **Transaction Classification** (Credit / Debit) | Precision / Recall / F1 | Binary classification only | Multi-attribute paired regex with prefix/postfix currency | **VERIFIED IN CI UNIT SUITE** |
| **Non-Financial Filtering** (OTP, Promo, Bal) | Specificity / True Neg Rate | Partial keyword match | Explicit 5-stage cascade (OTP, Promo, Collect, Decline, Bal) | **VERIFIED IN CI UNIT SUITE** |
| **Lifecycle State Isolation** (Pending, Refund) | Accuracy | Not supported (assumes settled) | 6-state machine (`settled`, `pending`, `failed`, `refund`, `reversal`, `nonFinancial`) | **VERIFIED IN CI UNIT SUITE** |
| **Amount Extraction (Paise Accuracy)** | Exact Match Rate | Floating-point (drift prone) | 100% Integer Paise (`parsePaise`) | **VERIFIED IN CI UNIT SUITE (100% Exact)** |
| **Merchant / Alias Normalization** | Entity Extraction F1 | Raw string token | Alias dictionary + UPI handle + sender extraction | **VERIFIED IN CI UNIT SUITE** |
| **Payment Mode Detection** | Precision | Basic heuristic | Keyword classifier (UPI, Card, ATM, Auto-debit, Bank Transfer) | **VERIFIED IN CI UNIT SUITE** |
| **Deduplication & Tombstone Defense** | Replay Resistance | Not supported | SHA-256 evidence fingerprint + Tombstone defense | **VERIFIED IN CI UNIT SUITE (100% Exact)** |
| **Evidence vs Transaction Identity** | Reversal / Refund Coexistence | Conflates evidence with txn | RefNo + Transaction Type separation | **VERIFIED IN CI UNIT SUITE** |
| **Real-World Uncurated SMS Corpus F1** | Statistical Precision / Recall | Not measured | Minimum 1,000 live Indian banking SMS corpus required | **NOT YET MEASURED (Awaiting Pilot Corpus)** |

### 4.2 Multi-Attribute Heuristic Confidence Formulation
> [!NOTE]
> The confidence metric is a **Deterministic Multi-Attribute Heuristic Confidence Score**, NOT a calibrated statistical probability (such as Platt scaling). It provides deterministic risk-gating.

$$C_{\text{overall}} = 0.35 \cdot C_{\text{amount}} + 0.35 \cdot C_{\text{direction}} + 0.15 \cdot C_{\text{merchant}} + 0.15 \cdot C_{\text{lifecycle}}$$

- Field heuristic weights:
  - $C_{\text{amount}}$: 1.0 if parsed paise $> 0$; else 0.0.
  - $C_{\text{direction}}$: 0.95 for unambiguous credit/debit match; 0.0 for unknown.
  - $C_{\text{merchant}}$: 1.0 (alias dict), 0.90 (UPI/sender), 0.80 (pattern), 0.20 (Unknown).
  - $C_{\text{lifecycle}}$: 0.95 (settled), 0.98 (refund/reversal), 0.90 (pending), 0.99 (filtered non-financial).

- **Financial Integrity Gate Policy**:
  - Gated if `lifecycleStatus == pending` OR $C_{\text{overall}} < 0.60$ OR $C_{\text{direction}} < 0.80$ OR $C_{\text{amount}} < 0.80$.
  - Gated transactions are quarantined in `transaction_candidates` with status `PENDING_CONFIRMATION` or `REQUIRES_REVIEW`.
  - Canonical ledger commit is strictly blocked until merchant confirmation.
  - Unknown merchant ($C_{\text{merchant}}=0.20$) with verified amount and direction yields $C_{\text{overall}} = 0.855 > 0.60$, correctly preserving legitimate financial movements under "Unknown".

---

## 5. KharidNiti Benchmark Matrix

### 5.1 Deterministic Arithmetic & Multi-Attribute Utility Metrics

| Engine Capability | Formulation / Test Method | Baseline Architecture | KharidNiti Implementation | Evaluation Status |
| :--- | :--- | :--- | :--- | :--- |
| **Total Landed Cost Arithmetic** | $TLC = (P_{\text{base}} \times Q) + GST + Freight + Misc$ | Probabilistic / Floating Point | 100% Exact Integer Paise | **VERIFIED IN CI UNIT SUITE (0 error)** |
| **Small-Sample Reliability Bias** | $N=1$ on-time vs $N=20$ (19 on-time) | Raw on-time rate (100% vs 95%) | Laplace Smoothing ($\alpha=2, \mu_0=0.50$): Veteran ($0.927$) $>$ Newcomer ($0.667$) | **VERIFIED IN CI UNIT SUITE** |
| **Defect Rate Normalization** | $N=100, \text{defects}=2$ vs $N=1, \text{defects}=1$ | Unnormalized penalty ($2 \times 0.25 = 0.50$) | Rate-normalized dual-signal Laplace quality ($0.971$ vs $0.333$) | **VERIFIED IN CI UNIT SUITE** |
| **Signal Separation** | Supplier Outcome vs Merchant Preference | Outcome distorted merchant weights | Outcomes isolated to Supplier Memory; preferences adapt strictly on merchant decision | **VERIFIED IN CI UNIT SUITE** |
| **Preference Adaptation Step** | $\Delta w = \pm 0.05$, bounds $[0.10, 0.70]$ | Heuristic weight shift | Normalized step $\eta=0.05$, exact $\sum w_i = 1.00$ sum | **VERIFIED IN CI UNIT SUITE** |
| **Unit Normalization Match** | Equivalence Dictionary (`kg` == `kilograms`) | Exact string match only | Canonical base dictionary | **VERIFIED IN CI UNIT SUITE** |

### 5.2 Supplier Reliability Dual-Signal Formulation

Given total completed purchase orders $N_{\text{total}}$, on-time deliveries $N_{\text{on-time}}$, and defect/rejection count $N_{\text{defects}}$:

1. **On-Time Fulfillment Reliability**:
   $$\hat{R}_{\text{on-time}} = \frac{N_{\text{on-time}} + 1.0}{N_{\text{total}} + 2.0}$$

2. **Accepted Quality Reliability**:
   $$\hat{R}_{\text{quality}} = \frac{\max(0, N_{\text{total}} - N_{\text{defects}}) + 1.0}{N_{\text{total}} + 2.0}$$

3. **Composite Supplier Reliability Score**:
   $$R(s) = \text{clamp}\left(0.60 \cdot \hat{R}_{\text{on-time}} + 0.40 \cdot \hat{R}_{\text{quality}}, \, 0.10, \, 1.0\right)$$

- **Cold Start ($N=0$)**: $0.60(0.50) + 0.40(0.50) = 0.50$ (Neutral baseline).
- **Single Perfect Delivery ($N=1$)**: $0.60(0.667) + 0.40(0.667) = 0.667$.
- **Veteran Consistent Supplier ($N=20, 19\text{ on-time}, 0\text{ defects}$)**: $0.60(0.909) + 0.40(0.955) = 0.927 > 0.667$.
- **Volume Defect Normalization ($N=100, 98\text{ on-time}, 2\text{ defects}$)**: $0.60(0.971) + 0.40(0.971) = 0.971$.

---

## 6. Execution Latency & Edge Footprint Targets

| Measurement | Target Envelope | Measurement Status |
| :--- | :---: | :--- |
| Single SMS Parse Latency | $< 10.0$ ms | **NOT YET MEASURED (Awaiting Physical Device Profiling)** |
| Database Idempotency Check | $< 15.0$ ms | **NOT YET MEASURED (Awaiting Physical Device Profiling)** |
| Candidate + Ledger Insertion | $< 25.0$ ms | **NOT YET MEASURED (Awaiting Physical Device Profiling)** |
| Memory Allocated per Parse | $< 100$ KB | **NOT YET MEASURED (Awaiting Physical Device Profiling)** |
| Garbage Collection Pressure | Zero heap retention post-parse | **VERIFIED AT ARCHITECTURE LEVEL (No persistent static objects)** |

---

## 7. Continuous Regression Gates & CI Acceptance Rules

Every code change must satisfy these hard automated checks:
1. `sms_parsing_cashflow_test.dart`: 100% pass across all credit, debit, postfix currency, refund, reversal, OTP, promo, and gated scenarios.
2. `procurement_lifecycle_test.dart`: 100% pass across complete procurement lifecycle, unit normalization, rate-normalized Laplace smoothing, and learning signal separation.
3. **Zero Float in Ledger**: No transaction table may contain floating-point currency minor units.
4. **Zero Cloud Dependency**: No test may invoke external network sockets or HTTP services.
5. **Deterministic Idempotency**: Duplicate SMS replay tests must produce zero duplicate canonical entries.
