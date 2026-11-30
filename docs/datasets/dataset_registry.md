# Approved Dataset Registry
## MeraVyapar AI + KharidSaathi Intelligence Stack

---

## 1. Executive Summary & Inventory Overview

Exactly five approved datasets are registered in accordance with strict architectural governance.
All files reside locally within the project `Dataset/` directory. Zero external cloud AI or runtime internet connectivity is required.

| Dataset ID | Name | Source / Author | License | File Format | Local Size | Record Count | Status |
| :---: | :--- | :--- | :--- | :--- | :---: | :---: | :---: |
| **K1** | Product Classification & Clustering | UCI Machine Learning Repository | CC BY 4.0 | CSV | 3.74 MB | 35,311 | **VALIDATED** |
| **K2** | Current Daily Mandi Prices | AGMARKNET / data.gov.in | GODL | CSV | 824.1 KB | 7,995 | **VALIDATED** |
| **K3** | Historical Mandi Prices (2001–2026) | Devapriyaraja (Hugging Face) | CC BY / ODC | Parquet (Batch) | 140.6 MB (24-26) | Millions (Indexed) | **VALIDATED (BATCH)** |
| **M1** | Indian Bank Txn Parsing | TARizvi (Hugging Face) | Apache 2.0 | JSONL | 3.10 MB | 6,300 | **VALIDATED** |
| **M2** | Indian Transaction Categorization | Sumeetgpt (Hugging Face) | MIT | CSV | 50.7 KB | 970 | **VALIDATED** |

---

## 2. Dataset Specifics & Provenance

### 2.1 DATASET K1 — UCI Product Classification & Clustering
- **Official URL**: https://archive.ics.uci.edu/dataset/837/product+classification+and+clustering
- **Local Path**: `Dataset/Product Classification & Clustering — UCI.csv`
- **SHA-256**: `35b55e774a55da272c349d4bc18aa3eb243691340d8d95d8c199136daf35df10`
- **License**: Creative Commons Attribution 4.0 International (CC BY 4.0)
- **Schema**: `Product ID`, `Product Title`, `Merchant ID`, `Cluster ID`, `Cluster Label`, `Category ID`, `Category Label`
- **Summary**: 35,311 product offers across 306 merchants and 10 categories.
- **Role in KharidSaathi**: Product description normalization, unit/pack extraction, brand/variant preservation, and product equivalence testing.

### 2.2 DATASET K2 — AGMARKNET Current Daily Mandi Prices
- **Official URL**: https://data.gov.in/catalog/current-daily-price-various-commodities-various-markets-mandi
- **Local Path**: `Dataset/AGMARKNET  Government of India Mandi Prices (Dataset 1- Current Daily Price of Various Commodities from Various Markets (Mandi) ).csv`
- **SHA-256**: `0d4292e48bdd51d32219d15f44b119518c3a2e6d6f2ee3f87a79be0efcb96ef1`
- **License**: Government Open Data License - India (GODL)
- **Schema**: `State`, `District`, `Market`, `Commodity`, `Variety`, `Grade`, `Arrival_Date`, `Min_x0020_Price`, `Max_x0020_Price`, `Modal_x0020_Price`
- **Snapshot Date**: 29/11/2026
- **Summary**: 7,995 market arrival observations across Indian APMCs. Prices in INR per Quintal (100 kg).
- **Role in KharidSaathi**: Recent mandi modal price context for agricultural procurement comparisons.

### 2.3 DATASET K3 — Historical Mandi Prices (2001–2026)
- **Official URL**: https://huggingface.co/datasets/Devapriyaraja/mandi-india-daily-prices-2001-2026
- **Local Path**: `Dataset/K3_mandi_historical/`
- **License**: Open Data Commons / CC BY (per repository card)
- **Files Acquired**:
  - `mandi_daily_2026.parquet`: 6.25 MB (582310 records) | SHA-256: `3f768db13bf083749611bc12d4766cf04ab4b307e30429f05794552ad6ea8fe2`
  - `mandi_daily_2025.parquet`: 68.53 MB | SHA-256: `65a848dfc4be3f84a911e5375abfa5d67481cf547c6a9ae382932d9166bb5e93`
  - `mandi_daily_2024.parquet`: 65.82 MB | SHA-256: `74430fe70839da147fc316563a48a68b477516ce770a1d5c2597d8d13b3e281c`
- **Edge Strategy**: Large multi-year dataset (813 MB total) downloaded in bounded batches. Pre-processed into compact, versioned SQLite/JSON lookup table for supported commodities, leaving raw Parquet files outside mobile runtime.

### 2.4 DATASET M1 — TARizvi Indian Bank Transaction Parsing
- **Official URL**: https://huggingface.co/datasets/TARizvi/indian-bank-txn-parsing
- **Local Path**: `Dataset/M1_bank_txn_parsing/`
- **License**: Apache 2.0
- **Splits & Integrity**:
  - `train.jsonl`: 5000 records | SHA-256: `fa4f398393485df39689e600310736fb2b68cec7e00ecfe0691c7678e1c11755`
  - `val.jsonl`: 300 records | SHA-256: `5dfcd51901e8730331ee13877533c8704a7a3ac10aeebc9b8cf70abc4fa281eb`
  - `test_id.jsonl`: 500 records | SHA-256: `45e986886491a443dda56ab6ec677b4341efb376aa620a20e4f7362bd52a0ad3`
  - `test_ood.jsonl`: 500 records | SHA-256: `c59860b9fd89a0315a757f10957773da0d87a5cd0b8215cef07b355d06060e7a`
  - Total records: 6300
- **Strict Data Hygiene**: `test_id.jsonl` and `test_ood.jsonl` strictly isolated as held-out evaluation sets. Zero training on test splits.
- **Role in VyaparSutra**: Regression evaluation of amount extraction, debit/credit classification, merchant alias extraction, reference numbers, and lifecycle states.

### 2.5 DATASET M2 — Sumeetgpt Indian Transaction Categorization
- **Official URL**: https://huggingface.co/datasets/Sumeetgpt/indian-transaction-categorization-synthetic
- **Local Path**: `Dataset/M2_transaction_categorization/synthetic_indian_transactions.csv`
- **SHA-256**: `b05043a303e4e5ef83d0140c884d9dffd15cac8dddab084a31d3a5a9d3abf589`
- **License**: MIT
- **Schema**: `text`, `category` (970 synthetic narration pairs across 21 categories)
- **Role in MeraVyapar AI**: Establishes category taxonomy mapping and provides training/evaluation reference for lightweight local categorization (`CategoryLite`).

---

## 3. Storage & Low-Resource Android Compliance

1. **Source Preservation**: Original dataset files stored exclusively in root `Dataset/` directory outside Flutter asset bundle.
2. **Runtime Artifacts**: Only compact, derived reference lookup files (<500 KB total) are packaged for offline device operation.
3. **Ledger Protection**: No synthetic dataset records are ever imported into merchant production tables.
