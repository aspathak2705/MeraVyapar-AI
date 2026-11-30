class OverflowException implements Exception {
  final String message;
  const OverflowException(this.message);
  @override
  String toString() => 'OverflowException: $message';
}

/// Representation of a Merchant Purchase Request
class PurchaseRequestModel {
  final String id;
  final String merchantId;
  final String title;
  final String itemName;
  final double quantity;
  final String unit;
  final String? gradeSpec;
  final String? dimensions;
  final String? deliveryTimeline;
  final String status; // OPEN, FULFILLED, CANCELLED
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PurchaseRequestModel({
    required this.id,
    required this.merchantId,
    required this.title,
    required this.itemName,
    required this.quantity,
    required this.unit,
    this.gradeSpec,
    this.dimensions,
    this.deliveryTimeline,
    this.status = 'OPEN',
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'merchant_id': merchantId,
        'title': title,
        'item_name': itemName,
        'quantity': quantity,
        'unit': unit,
        'grade_spec': gradeSpec,
        'dimensions': dimensions,
        'delivery_timeline': deliveryTimeline,
        'status': status,
        'notes': notes,
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
      };

  factory PurchaseRequestModel.fromMap(Map<String, dynamic> map) {
    return PurchaseRequestModel(
      id: map['id'] as String,
      merchantId: map['merchant_id'] as String,
      title: map['title'] as String,
      itemName: map['item_name'] as String,
      quantity: (map['quantity'] as num).toDouble(),
      unit: map['unit'] as String,
      gradeSpec: map['grade_spec'] as String?,
      dimensions: map['dimensions'] as String?,
      deliveryTimeline: map['delivery_timeline'] as String?,
      status: map['status'] as String? ?? 'OPEN',
      notes: map['notes'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

/// Representation of a Vendor / Supplier Profile
class SupplierModel {
  final String id;
  final String merchantId;
  final String name;
  final String? contactPerson;
  final String? phoneNumber;
  final String? email;
  final String? category;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SupplierModel({
    required this.id,
    required this.merchantId,
    required this.name,
    this.contactPerson,
    this.phoneNumber,
    this.email,
    this.category,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'merchant_id': merchantId,
        'name': name,
        'contact_person': contactPerson,
        'phone_number': phoneNumber,
        'email': email,
        'category': category,
        'notes': notes,
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
      };

  factory SupplierModel.fromMap(Map<String, dynamic> map) {
    return SupplierModel(
      id: map['id'] as String,
      merchantId: map['merchant_id'] as String,
      name: map['name'] as String,
      contactPerson: map['contact_person'] as String?,
      phoneNumber: map['phone_number'] as String?,
      email: map['email'] as String?,
      category: map['category'] as String?,
      notes: map['notes'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

/// Structured Supplier Quotation with exact integer paise accounting
class SupplierQuotationModel {
  final String id;
  final String merchantId;
  final String? purchaseRequestId;
  final String supplierId;
  final String supplierName;
  final String itemName;
  final String? specification;
  final double quantity;
  final String unit;
  final int unitPriceMinorUnits; // in paise (e.g., 21000 for ₹210.00)
  final bool isGstInclusive;      // true if unit price already includes GST
  final double gstRatePercent;   // e.g., 18.0
  final int discountMinorUnits;  // in paise (cash/trade discount deducted before tax)
  final int freightMinorUnits;    // in paise
  final int otherChargesMinorUnits;
  final int totalLandedCostMinorUnits;
  final int deliveryDays;
  final String paymentTerms;
  final String? validUntil;
  final bool isAccepted;
  final String? notes;
  final DateTime createdAt;

  const SupplierQuotationModel({
    required this.id,
    required this.merchantId,
    this.purchaseRequestId,
    required this.supplierId,
    required this.supplierName,
    required this.itemName,
    this.specification,
    required this.quantity,
    required this.unit,
    required this.unitPriceMinorUnits,
    this.isGstInclusive = false,
    this.gstRatePercent = 18.0,
    this.discountMinorUnits = 0,
    this.freightMinorUnits = 0,
    this.otherChargesMinorUnits = 0,
    required this.totalLandedCostMinorUnits,
    this.deliveryDays = 7,
    this.paymentTerms = 'CREDIT_30_DAYS',
    this.validUntil,
    this.isAccepted = false,
    this.notes,
    required this.createdAt,
  });

  double get unitPriceInr => unitPriceMinorUnits / 100.0;
  double get totalLandedCostInr => totalLandedCostMinorUnits / 100.0;
  double get freightInr => freightMinorUnits / 100.0;
  double get discountInr => discountMinorUnits / 100.0;

  /// Deterministically calculate total landed cost in exact paise.
  /// Enforces:
  /// - Non-negative validation for monetary components.
  /// - Scaled-integer arithmetic for fractional quantities (scaled by 1,000,000) avoiding float drift.
  /// - Proper GST calculation supporting both GST-inclusive and GST-exclusive quotes.
  /// - Deduction of discount prior to tax computation.
  /// - Addition of freight and other charges.
  /// - Signed 64-bit integer limit protection.
  static int calculateLandedCostPaise({
    required double quantity,
    required int unitPricePaise,
    bool isGstInclusive = false,
    required double gstPercent,
    int discountPaise = 0,
    required int freightPaise,
    required int otherChargesPaise,
  }) {
    if (quantity <= 0.0) return 0;
    if (unitPricePaise < 0 || discountPaise < 0 || freightPaise < 0 || otherChargesPaise < 0 || gstPercent < 0.0) {
      throw ArgumentError('Monetary amounts and tax percentages cannot be negative');
    }

    // 1. Scaled integer multiplication for quantity to eliminate floating point truncation.
    // Scale factor: 1,000,000 (micros)
    final qtyMicros = (quantity * 1000000.0).round();
    // Pure integer half-up rounding (no floating-point division on money).
    final grossBasePaise = (qtyMicros * unitPricePaise + 500000) ~/ 1000000;

    // 2. Apply discount
    final discountedBasePaise = (grossBasePaise - discountPaise).clamp(0, grossBasePaise);

    // 3. Tax calculation
    int baseExcludingTax;
    int taxAmount;

    // GST rate in integer basis points (18% -> 1800) so tax is exact integer math.
    final gstBps = (gstPercent * 100.0).round();
    if (isGstInclusive) {
      // Inclusive: Base = Total / (1 + rate), Tax = Total - Base (half-up)
      final divisorBps = 10000 + gstBps;
      baseExcludingTax = (discountedBasePaise * 10000 + divisorBps ~/ 2) ~/ divisorBps;
      taxAmount = discountedBasePaise - baseExcludingTax;
    } else {
      // Exclusive: Base = discounted base, Tax = Base * rate (half-up)
      baseExcludingTax = discountedBasePaise;
      taxAmount = (discountedBasePaise * gstBps + 5000) ~/ 10000;
    }

    final totalLanded = baseExcludingTax + taxAmount + freightPaise + otherChargesPaise;

    // 4. Overflow check against SQLite max signed 64-bit int (9,223,372,036,854,775,807)
    if (totalLanded < 0) {
      throw OverflowException('Total landed cost exceeded 64-bit integer range');
    }

    return totalLanded;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'merchant_id': merchantId,
        'purchase_request_id': purchaseRequestId,
        'supplier_id': supplierId,
        'supplier_name': supplierName,
        'item_name': itemName,
        'specification': specification,
        'quantity': quantity,
        'unit': unit,
        'unit_price_minor_units': unitPriceMinorUnits,
        'is_gst_inclusive': isGstInclusive ? 1 : 0,
        'gst_rate_percent': gstRatePercent,
        'discount_minor_units': discountMinorUnits,
        'freight_minor_units': freightMinorUnits,
        'other_charges_minor_units': otherChargesMinorUnits,
        'total_landed_cost_minor_units': totalLandedCostMinorUnits,
        'delivery_days': deliveryDays,
        'payment_terms': paymentTerms,
        'valid_until': validUntil,
        'is_accepted': isAccepted ? 1 : 0,
        'notes': notes,
        'created_at': createdAt.toUtc().toIso8601String(),
      };

  factory SupplierQuotationModel.fromMap(Map<String, dynamic> map) {
    return SupplierQuotationModel(
      id: map['id'] as String,
      merchantId: map['merchant_id'] as String,
      purchaseRequestId: map['purchase_request_id'] as String?,
      supplierId: map['supplier_id'] as String,
      supplierName: map['supplier_name'] as String,
      itemName: map['item_name'] as String,
      specification: map['specification'] as String?,
      quantity: (map['quantity'] as num).toDouble(),
      unit: map['unit'] as String,
      unitPriceMinorUnits: map['unit_price_minor_units'] as int,
      isGstInclusive: (map['is_gst_inclusive'] as int? ?? 0) == 1,
      gstRatePercent: (map['gst_rate_percent'] as num).toDouble(),
      discountMinorUnits: map['discount_minor_units'] as int? ?? 0,
      freightMinorUnits: map['freight_minor_units'] as int? ?? 0,
      otherChargesMinorUnits: map['other_charges_minor_units'] as int? ?? 0,
      totalLandedCostMinorUnits: map['total_landed_cost_minor_units'] as int,
      deliveryDays: map['delivery_days'] as int? ?? 7,
      paymentTerms: map['payment_terms'] as String? ?? 'CREDIT_30_DAYS',
      validUntil: map['valid_until'] as String?,
      isAccepted: (map['is_accepted'] as int? ?? 0) == 1,
      notes: map['notes'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

/// Outgoing Supplier Payment Obligation integrated into cashflow
class SupplierObligationModel {
  final String id;
  final String merchantId;
  final String purchaseOrderId;
  final String supplierId;
  final String supplierName;
  final int totalObligationMinorUnits;
  final int settledMinorUnits;
  final int outstandingMinorUnits;
  final DateTime dueDate;
  final String status; // PENDING, PARTIALLY_SETTLED, FULFILLED
  final DateTime createdAt;
  final DateTime? settledAt;

  const SupplierObligationModel({
    required this.id,
    required this.merchantId,
    required this.purchaseOrderId,
    required this.supplierId,
    required this.supplierName,
    required this.totalObligationMinorUnits,
    required this.settledMinorUnits,
    required this.outstandingMinorUnits,
    required this.dueDate,
    this.status = 'PENDING',
    required this.createdAt,
    this.settledAt,
  });

  double get totalObligationInr => totalObligationMinorUnits / 100.0;
  double get outstandingInr => outstandingMinorUnits / 100.0;
  double get settledInr => settledMinorUnits / 100.0;

  Map<String, dynamic> toMap() => {
        'id': id,
        'merchant_id': merchantId,
        'purchase_order_id': purchaseOrderId,
        'supplier_id': supplierId,
        'supplier_name': supplierName,
        'total_obligation_minor_units': totalObligationMinorUnits,
        'settled_minor_units': settledMinorUnits,
        'outstanding_minor_units': outstandingMinorUnits,
        'due_date': dueDate.toUtc().toIso8601String(),
        'status': status,
        'created_at': createdAt.toUtc().toIso8601String(),
        'settled_at': settledAt?.toUtc().toIso8601String(),
      };

  factory SupplierObligationModel.fromMap(Map<String, dynamic> map) {
    return SupplierObligationModel(
      id: map['id'] as String,
      merchantId: map['merchant_id'] as String,
      purchaseOrderId: map['purchase_order_id'] as String,
      supplierId: map['supplier_id'] as String,
      supplierName: map['supplier_name'] as String,
      totalObligationMinorUnits: map['total_obligation_minor_units'] as int,
      settledMinorUnits: map['settled_minor_units'] as int? ?? 0,
      outstandingMinorUnits: map['outstanding_minor_units'] as int,
      dueDate: DateTime.parse(map['due_date'] as String),
      status: map['status'] as String? ?? 'PENDING',
      createdAt: DateTime.parse(map['created_at'] as String),
      settledAt: map['settled_at'] != null ? DateTime.parse(map['settled_at'] as String) : null,
    );
  }
}

/// Representation of an Approved Purchase Order
class PurchaseOrderModel {
  final String id;
  final String merchantId;
  final String? purchaseRequestId;
  final String quotationId;
  final String supplierId;
  final String supplierName;
  final String itemName;
  final double quantity;
  final String unit;
  final int totalAmountMinorUnits;
  final String status; // CONFIRMED, CANCELLED
  final String deliveryStatus; // PENDING, DELIVERED_ON_TIME, DELIVERED_LATE, FAILED
  final String qualityStatus; // PENDING, ACCEPTED_GOOD, PARTIAL_REJECT, DEFECT_REPORTED
  final DateTime createdAt;
  final DateTime? deliveredAt;

  const PurchaseOrderModel({
    required this.id,
    required this.merchantId,
    this.purchaseRequestId,
    required this.quotationId,
    required this.supplierId,
    required this.supplierName,
    required this.itemName,
    required this.quantity,
    required this.unit,
    required this.totalAmountMinorUnits,
    this.status = 'CONFIRMED',
    this.deliveryStatus = 'PENDING',
    this.qualityStatus = 'PENDING',
    required this.createdAt,
    this.deliveredAt,
  });

  double get totalAmountInr => totalAmountMinorUnits / 100.0;

  Map<String, dynamic> toMap() => {
        'id': id,
        'merchant_id': merchantId,
        'purchase_request_id': purchaseRequestId,
        'quotation_id': quotationId,
        'supplier_id': supplierId,
        'supplier_name': supplierName,
        'item_name': itemName,
        'quantity': quantity,
        'unit': unit,
        'total_amount_minor_units': totalAmountMinorUnits,
        'status': status,
        'delivery_status': deliveryStatus,
        'quality_status': qualityStatus,
        'created_at': createdAt.toUtc().toIso8601String(),
        'delivered_at': deliveredAt?.toUtc().toIso8601String(),
      };

  factory PurchaseOrderModel.fromMap(Map<String, dynamic> map) {
    return PurchaseOrderModel(
      id: map['id'] as String,
      merchantId: map['merchant_id'] as String,
      purchaseRequestId: map['purchase_request_id'] as String?,
      quotationId: map['quotation_id'] as String,
      supplierId: map['supplier_id'] as String,
      supplierName: map['supplier_name'] as String,
      itemName: map['item_name'] as String,
      quantity: (map['quantity'] as num).toDouble(),
      unit: map['unit'] as String,
      totalAmountMinorUnits: map['total_amount_minor_units'] as int,
      status: map['status'] as String? ?? 'CONFIRMED',
      deliveryStatus: map['delivery_status'] as String? ?? 'PENDING',
      qualityStatus: map['quality_status'] as String? ?? 'PENDING',
      createdAt: DateTime.parse(map['created_at'] as String),
      deliveredAt: map['delivered_at'] != null ? DateTime.parse(map['delivered_at'] as String) : null,
    );
  }
}

/// Historical Item Purchase Record in Supplier Memory
class HistoricalItemPrice {
  final String itemName;
  final String? specification;
  final double quantity;
  final String unit;
  final int unitPriceMinorUnits;
  final DateTime purchaseDate;

  const HistoricalItemPrice({
    required this.itemName,
    this.specification,
    required this.quantity,
    required this.unit,
    required this.unitPriceMinorUnits,
    required this.purchaseDate,
  });

  double get unitPriceInr => unitPriceMinorUnits / 100.0;
}

/// Verified Supplier Memory aggregated from actual purchase outcomes
class SupplierMemoryModel {
  final String supplierId;
  final String supplierName;
  final bool hasHistory;
  final int totalOrdersCompleted;
  final int onTimeDeliveries;
  final int delayedDeliveries;
  final int defectIncidents;
  final List<HistoricalItemPrice> recentPurchases;
  final String? lastPaymentTerms;

  const SupplierMemoryModel({
    required this.supplierId,
    required this.supplierName,
    required this.hasHistory,
    this.totalOrdersCompleted = 0,
    this.onTimeDeliveries = 0,
    this.delayedDeliveries = 0,
    this.defectIncidents = 0,
    this.recentPurchases = const [],
    this.lastPaymentTerms,
  });

  double get onTimeRatePercent =>
      totalOrdersCompleted > 0 ? (onTimeDeliveries / totalOrdersCompleted) * 100.0 : 0.0;

  bool get hasQualityIssues => defectIncidents > 0;
}

/// Model-free procurement learning preferences and weights.
/// Governs deterministic multi-attribute scoring and adapts based on verified outcomes.
class ProcurementLearningPreferenceModel {
  final String merchantId;
  final bool learningEnabled;
  final double priceWeight;
  final double reliabilityWeight;
  final double leadTimeWeight;
  final int totalCompletedOutcomesLearned;
  final int totalRecommendationOverrides;
  final DateTime lastUpdatedAt;

  const ProcurementLearningPreferenceModel({
    required this.merchantId,
    this.learningEnabled = true,
    this.priceWeight = 0.50,
    this.reliabilityWeight = 0.35,
    this.leadTimeWeight = 0.15,
    this.totalCompletedOutcomesLearned = 0,
    this.totalRecommendationOverrides = 0,
    required this.lastUpdatedAt,
  });

  factory ProcurementLearningPreferenceModel.defaultForMerchant(String merchantId) {
    return ProcurementLearningPreferenceModel(
      merchantId: merchantId,
      learningEnabled: true,
      priceWeight: 0.50,
      reliabilityWeight: 0.35,
      leadTimeWeight: 0.15,
      totalCompletedOutcomesLearned: 0,
      totalRecommendationOverrides: 0,
      lastUpdatedAt: DateTime.now().toUtc(),
    );
  }

  factory ProcurementLearningPreferenceModel.fromMap(Map<String, dynamic> map) {
    return ProcurementLearningPreferenceModel(
      merchantId: map['merchant_id'] as String,
      learningEnabled: (map['learning_enabled'] as int? ?? 1) == 1,
      priceWeight: (map['price_weight'] as num?)?.toDouble() ?? 0.50,
      reliabilityWeight: (map['reliability_weight'] as num?)?.toDouble() ?? 0.35,
      leadTimeWeight: (map['lead_time_weight'] as num?)?.toDouble() ?? 0.15,
      totalCompletedOutcomesLearned: (map['total_completed_outcomes_learned'] as int?) ?? 0,
      totalRecommendationOverrides: (map['total_recommendation_overrides'] as int?) ?? 0,
      lastUpdatedAt: DateTime.tryParse(map['last_updated_at'] as String? ?? '')?.toUtc() ?? DateTime.now().toUtc(),
    );
  }

  Map<String, dynamic> toMap() => {
        'merchant_id': merchantId,
        'learning_enabled': learningEnabled ? 1 : 0,
        'price_weight': priceWeight,
        'reliability_weight': reliabilityWeight,
        'lead_time_weight': leadTimeWeight,
        'total_completed_outcomes_learned': totalCompletedOutcomesLearned,
        'total_recommendation_overrides': totalRecommendationOverrides,
        'last_updated_at': lastUpdatedAt.toUtc().toIso8601String(),
      };

  ProcurementLearningPreferenceModel copyWith({
    bool? learningEnabled,
    double? priceWeight,
    double? reliabilityWeight,
    double? leadTimeWeight,
    int? totalCompletedOutcomesLearned,
    int? totalRecommendationOverrides,
    DateTime? lastUpdatedAt,
  }) {
    return ProcurementLearningPreferenceModel(
      merchantId: merchantId,
      learningEnabled: learningEnabled ?? this.learningEnabled,
      priceWeight: priceWeight ?? this.priceWeight,
      reliabilityWeight: reliabilityWeight ?? this.reliabilityWeight,
      leadTimeWeight: leadTimeWeight ?? this.leadTimeWeight,
      totalCompletedOutcomesLearned: totalCompletedOutcomesLearned ?? this.totalCompletedOutcomesLearned,
      totalRecommendationOverrides: totalRecommendationOverrides ?? this.totalRecommendationOverrides,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
    );
  }
}

/// Explicit record separating recommendation from merchant choice and actual outcome.
class ProcurementLearningRecordModel {
  final String id;
  final String merchantId;
  final String purchaseRequestId;
  final String recommendedQuotationId;
  final String selectedQuotationId;
  final bool isOverride;
  final String? overrideReason;
  final String? purchaseOrderId;
  final String? actualOutcomeStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ProcurementLearningRecordModel({
    required this.id,
    required this.merchantId,
    required this.purchaseRequestId,
    required this.recommendedQuotationId,
    required this.selectedQuotationId,
    this.isOverride = false,
    this.overrideReason,
    this.purchaseOrderId,
    this.actualOutcomeStatus,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ProcurementLearningRecordModel.fromMap(Map<String, dynamic> map) {
    return ProcurementLearningRecordModel(
      id: map['id'] as String,
      merchantId: map['merchant_id'] as String,
      purchaseRequestId: map['purchase_request_id'] as String,
      recommendedQuotationId: map['recommended_quotation_id'] as String,
      selectedQuotationId: map['selected_quotation_id'] as String,
      isOverride: (map['is_override'] as int? ?? 0) == 1,
      overrideReason: map['override_reason'] as String?,
      purchaseOrderId: map['purchase_order_id'] as String?,
      actualOutcomeStatus: map['actual_outcome_status'] as String?,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '')?.toUtc() ?? DateTime.now().toUtc(),
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? '')?.toUtc() ?? DateTime.now().toUtc(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'merchant_id': merchantId,
        'purchase_request_id': purchaseRequestId,
        'recommended_quotation_id': recommendedQuotationId,
        'selected_quotation_id': selectedQuotationId,
        'is_override': isOverride ? 1 : 0,
        'override_reason': overrideReason,
        'purchase_order_id': purchaseOrderId,
        'actual_outcome_status': actualOutcomeStatus,
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
      };
}
