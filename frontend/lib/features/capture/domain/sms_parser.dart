enum SmsLifecycleStatus {
  settled,
  pending,
  failed,
  refund,
  reversal,
  nonFinancial,
}

class ParsedSmsTransaction {
  final String amount;
  final int amountPaise;
  final String type; // 'MONEY_IN' or 'MONEY_OUT'
  final String rawDirection; // 'credit' or 'debit'
  final String merchant;
  final String paymentMode; // 'UPI', 'Card', 'ATM', 'Auto-debit', 'Bank Transfer'
  final String accountNo;
  final String bankRefNo;
  final bool isEligible;
  final String classification;
  final String? rejectionReason;
  final SmsLifecycleStatus lifecycleStatus;
  final double amountConfidence;
  final double directionConfidence;
  final double merchantConfidence;
  final double lifecycleConfidence;
  final double overallConfidence;

  const ParsedSmsTransaction({
    required this.amount,
    required this.amountPaise,
    required this.type,
    required this.rawDirection,
    required this.merchant,
    required this.paymentMode,
    required this.accountNo,
    required this.bankRefNo,
    required this.isEligible,
    required this.classification,
    this.rejectionReason,
    this.lifecycleStatus = SmsLifecycleStatus.settled,
    this.amountConfidence = 1.0,
    this.directionConfidence = 1.0,
    this.merchantConfidence = 0.90,
    this.lifecycleConfidence = 0.90,
    this.overallConfidence = 0.90,
  });
}

class SmsParser {
  static final List<Map<String, dynamic>> _smsPatterns = [
    {
      // Credit: verb-first (credited, received, deposited, paid you, sent you, refunded, reversed)
      // Supports prefix (Rs. 500, ₹500, INR 500) and postfix (500.00 INR, 500 Rs)
      'pattern': RegExp(
        r'(?:credited|received|credit\s+of|deposited|paid\s+you|sent\s+you|refunded|reversed).{0,35}?(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹))',
        caseSensitive: false,
      ),
      'type': 'credit',
    },
    {
      // Credit: amount-first
      'pattern': RegExp(
        r'(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹)).{0,50}?(?:credited|received|deposited|refunded|reversed)',
        caseSensitive: false,
      ),
      'type': 'credit',
    },
    {
      // Debit: card usage (e.g. using your ... Card ... for Rs. 500)
      'pattern': RegExp(
        r'(?:using\s+your|use\s+of|card).{0,60}?for\s+(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹))',
        caseSensitive: false,
      ),
      'type': 'debit',
    },
    {
      // Debit: ACH / NACH / Mandate debit
      'pattern': RegExp(
        r'(?:ach|nach|mandate|ecs)\s+debit\s+of\s+(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹))',
        caseSensitive: false,
      ),
      'type': 'debit',
    },
    {
      // Debit: amount-first
      'pattern': RegExp(
        r'(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹)).{0,50}?(?:debited|deducted|spent|paid|withdrawn)',
        caseSensitive: false,
      ),
      'type': 'debit',
    },
    {
      // Debit: verb-first (debited, deducted, spent, paid to, payment of, purchase of)
      'pattern': RegExp(
        r'(?:debited|deducted|spent|paid\s+to|payment\s+of|purchase\s+of|(?:you\s+)?paid(?![\s]+you)).{0,35}?(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹))',
        caseSensitive: false,
      ),
      'type': 'debit',
    },
    {
      // Debit: sent
      'pattern': RegExp(
        r'sent\s+(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹))\s+(?:to|from)',
        caseSensitive: false,
      ),
      'type': 'debit',
    },
    {
      // Debit: withdrawn verb-first
      'pattern': RegExp(
        r'(?:withdrawn|withdrawal\s+of|cash\s+w/d\s+of)\s+(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹))',
        caseSensitive: false,
      ),
      'type': 'debit',
    },
    {
      // Debit: transferred to
      'pattern': RegExp(
        r'(?:transferred|trf\s+to)\s+(?:(?:Rs\.?|INR|₹)\s*(\d[\d,]*(?:\.\d{1,2})?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:INR|Rs\.?|₹))\s+to',
        caseSensitive: false,
      ),
      'type': 'debit',
    },
  ];

  static final RegExp _merchantPattern = RegExp(
    r'(?:at|to|from|via|for(?!\s*(?:Rs\.?|INR|₹|[\d,]|dispute|query|help|queries)))\s+([A-Za-z0-9\s&\-\.]+?)(?:\s+on|\s+for|\s+ref|\s+avl|\.|;|$)',
    caseSensitive: false,
  );

  static final RegExp _merchantPatternSecondary = RegExp(
    r';\s*([A-Za-z0-9\s&\-\.]+?)\s+credited',
    caseSensitive: false,
  );

  static final RegExp _cardAtMerchantPattern = RegExp(
    r'at\s+([A-Za-z0-9\s&\-\.]+?)\s+on\s+\d',
    caseSensitive: false,
  );

  static final RegExp _upiTowardsPattern = RegExp(
    r'towards\s+UPI\/[0-9]+\/([A-Za-z0-9\s&\-\.]+?)\/',
    caseSensitive: false,
  );

  static final RegExp _achForPattern = RegExp(
    r'ach\s+debit\s+of\s+.*?for\s+([A-Za-z0-9\s&\-\.]+?)\s+processed',
    caseSensitive: false,
  );

  static final RegExp _upiPattern = RegExp(
    r'UPI[\s:]+([a-zA-Z0-9@\.\-_]+)',
    caseSensitive: false,
  );

  static final RegExp _accountNoPattern = RegExp(
    r'(?:a/c|acct|account|card)(?:\s*no\.?|\s*number)?[\s:-]*(?:ending\s+with\s+|ending\s+in\s+|ending\s+)?([xX*0-9]+)',
    caseSensitive: false,
  );

  static final RegExp _refNoPattern = RegExp(
    r'(?:upi\s*(?:ref(?:\s*no)?|\/)|ref(?:\s*no)?|reference(?:\s*no)?|utr(?:\s*no)?|txn\s*(?:id|#)?|rrn)[\s:-]*([a-zA-Z0-9_-]{6,})',
    caseSensitive: false,
  );

  /// Parse currency amount into exact integer paise (1 INR = 100 paise)
  static int parsePaise(String amountStr) {
    final clean = amountStr.replaceAll(',', '').trim();
    if (clean.isEmpty) return 0;
    final parts = clean.split('.');
    final rupees = int.tryParse(parts[0]) ?? 0;
    int paise = 0;
    if (parts.length > 1) {
      final frac = parts[1].padRight(2, '0').substring(0, 2);
      paise = int.tryParse(frac) ?? 0;
    }
    return rupees * 100 + paise;
  }

  /// Known merchant alias mapping dictionary
  static final Map<String, String> _knownAliases = {
    'AMZN': 'Amazon',
    'AMAZON PAY': 'Amazon',
    'AVENUE SUPERMARTS': 'DMart',
    'DMART': 'DMart',
    'SWIGGY': 'Swiggy',
    'SWIGGY INSTAMART': 'Swiggy Instamart',
    'INSTAMART': 'Swiggy Instamart',
    'ZOMATO': 'Zomato',
    'BLINKIT': 'Blinkit',
    'ZEPTO': 'Zepto',
    'BIGBASKET': 'BigBasket',
    'GROFERS': 'Blinkit',
    'FLIPKART': 'Flipkart',
    'IRCTC': 'IRCTC',
    'JIO': 'Reliance Jio',
    'AIRTEL': 'Bharti Airtel',
    'VI': 'Vodafone Idea',
    'INDIAN OIL': 'Indian Oil',
    'HPCL': 'Hindustan Petroleum',
    'BPCL': 'Bharat Petroleum',
    'PETROL PUMP': 'Fuel Station',
    'PAYTM': 'Paytm',
    'PHONEPE': 'PhonePe',
    'BHARATPE': 'BharatPe',
    'GOOGLEPAY': 'Google Pay',
    'GPAY': 'Google Pay',
    'OLA': 'Ola Cabs',
    'UBER': 'Uber',
    'RAPIDO': 'Rapido',
    'MAKEMYTRIP': 'MakeMyTrip',
    'MMT': 'MakeMyTrip',
    'CLEARTRIP': 'Cleartrip',
    'BOOKMYSHOW': 'BookMyShow',
    'NETFLIX': 'Netflix',
    'HOTSTAR': 'Disney+ Hotstar',
    'SPOTIFY': 'Spotify',
    'APOLLO': 'Apollo Pharmacy',
    'PHARMEASY': 'PharmEasy',
    '1MG': 'Tata 1mg',
    'RELIANCE RETAIL': 'Reliance Retail',
  };

  /// High precision parse of an SMS body into structured transaction
  static ParsedSmsTransaction? parse(String smsBody) {
    if (smsBody.trim().isEmpty) return null;
    final lower = smsBody.toLowerCase();

    // 1. Filter out OTP & security codes
    if (lower.contains('otp') ||
        lower.contains('verification code') ||
        lower.contains('one time password') ||
        lower.contains('secret code') ||
        lower.contains('do not share')) {
      final isOtpOnly = !lower.contains('debited') &&
          !lower.contains('credited') &&
          !lower.contains('paid you');
      if (isOtpOnly) {
        return const ParsedSmsTransaction(
          amount: '0.00',
          amountPaise: 0,
          type: 'UNKNOWN',
          rawDirection: 'unknown',
          merchant: 'Unknown',
          paymentMode: 'UNKNOWN',
          accountNo: '',
          bankRefNo: '',
          isEligible: false,
          classification: 'OTP',
          rejectionReason: 'Security OTP verification code',
          lifecycleStatus: SmsLifecycleStatus.nonFinancial,
          amountConfidence: 0.0,
          directionConfidence: 0.0,
          merchantConfidence: 0.0,
          lifecycleConfidence: 0.99,
          overallConfidence: 0.0,
        );
      }
    }

    // 2. Filter out Promotional & Loan offers
    if (lower.contains('pre-approved') ||
        lower.contains('apply now') ||
        lower.contains('get loan') ||
        lower.contains('congratulations! you are eligible') ||
        lower.contains('flat off on your next') ||
        lower.contains('cashback offer')) {
      return const ParsedSmsTransaction(
        amount: '0.00',
        amountPaise: 0,
        type: 'UNKNOWN',
        rawDirection: 'unknown',
        merchant: 'Unknown',
        paymentMode: 'UNKNOWN',
        accountNo: '',
        bankRefNo: '',
        isEligible: false,
        classification: 'PROMO',
        rejectionReason: 'Promotional marketing message',
        lifecycleStatus: SmsLifecycleStatus.nonFinancial,
        amountConfidence: 0.0,
        directionConfidence: 0.0,
        merchantConfidence: 0.0,
        lifecycleConfidence: 0.99,
        overallConfidence: 0.0,
      );
    }

    // 3. Filter out Payment Requests (collect requests)
    if (lower.contains('requested money') ||
        lower.contains('requested rs') ||
        lower.contains('has requested') ||
        lower.contains('request for rs') ||
        lower.contains('collect request') ||
        lower.contains('has requested ₹')) {
      return const ParsedSmsTransaction(
        amount: '0.00',
        amountPaise: 0,
        type: 'UNKNOWN',
        rawDirection: 'unknown',
        merchant: 'Unknown',
        paymentMode: 'UPI',
        accountNo: '',
        bankRefNo: '',
        isEligible: false,
        classification: 'PAYMENT_REQUEST',
        rejectionReason: 'Payment collect request; not settled',
        lifecycleStatus: SmsLifecycleStatus.pending,
        amountConfidence: 0.0,
        directionConfidence: 0.0,
        merchantConfidence: 0.0,
        lifecycleConfidence: 0.95,
        overallConfidence: 0.0,
      );
    }

    // 4. Filter out Failed / Declined transactions
    if (lower.contains('failed') ||
        lower.contains('declined') ||
        lower.contains('unsuccessful') ||
        lower.contains('could not be processed') ||
        lower.contains('transaction failed')) {
      return const ParsedSmsTransaction(
        amount: '0.00',
        amountPaise: 0,
        type: 'UNKNOWN',
        rawDirection: 'unknown',
        merchant: 'Unknown',
        paymentMode: 'UNKNOWN',
        accountNo: '',
        bankRefNo: '',
        isEligible: false,
        classification: 'FAILED',
        rejectionReason: 'Failed or declined transaction at gateway',
        lifecycleStatus: SmsLifecycleStatus.failed,
        amountConfidence: 0.0,
        directionConfidence: 0.0,
        merchantConfidence: 0.0,
        lifecycleConfidence: 0.99,
        overallConfidence: 0.0,
      );
    }

    // 5. Filter out Balance-only notifications
    final hasBalKeywords = lower.contains('avail bal') ||
        lower.contains('available balance') ||
        lower.contains('clear balance') ||
        lower.contains('bal rs.') ||
        lower.contains('balance is');
    final hasTxKeywords = lower.contains('debited') ||
        lower.contains('credited') ||
        lower.contains('paid you') ||
        lower.contains('sent you') ||
        lower.contains('transferred') ||
        lower.contains('paid rs') ||
        lower.contains('spent');

    if (hasBalKeywords && !hasTxKeywords) {
      return const ParsedSmsTransaction(
        amount: '0.00',
        amountPaise: 0,
        type: 'UNKNOWN',
        rawDirection: 'unknown',
        merchant: 'Unknown',
        paymentMode: 'UNKNOWN',
        accountNo: '',
        bankRefNo: '',
        isEligible: false,
        classification: 'BALANCE_ONLY',
        rejectionReason: 'Balance inquiry notification',
        lifecycleStatus: SmsLifecycleStatus.nonFinancial,
        amountConfidence: 0.0,
        directionConfidence: 0.0,
        merchantConfidence: 0.0,
        lifecycleConfidence: 0.99,
        overallConfidence: 0.0,
      );
    }

    // 6. Extract Amount & Direction using paired regexes
    String? amountStr;
    String rawDirection = 'unknown';

    for (final entry in _smsPatterns) {
      final pattern = entry['pattern'] as RegExp;
      final match = pattern.firstMatch(smsBody);
      if (match != null) {
        amountStr = (match.group(1) ?? match.group(2))?.replaceAll(',', '');
        rawDirection = entry['type'] as String;
        break;
      }
    }

    // Handle reversal / refund / pending keywords
    SmsLifecycleStatus lifecycleStatus = SmsLifecycleStatus.settled;
    double lifecycleConfidence = 0.95;

    if (lower.contains('refunded') || lower.contains('refund')) {
      lifecycleStatus = SmsLifecycleStatus.refund;
      rawDirection = 'credit';
      lifecycleConfidence = 0.98;
    } else if (lower.contains('reversed') || lower.contains('reversal')) {
      lifecycleStatus = SmsLifecycleStatus.reversal;
      rawDirection = 'credit';
      lifecycleConfidence = 0.98;
    } else if (lower.contains('pending') ||
        lower.contains('processing') ||
        lower.contains('in progress') ||
        lower.contains('initiated')) {
      lifecycleStatus = SmsLifecycleStatus.pending;
      lifecycleConfidence = 0.90;
    }

    if (amountStr == null) return null;
    final int amountPaise = parsePaise(amountStr);
    if (amountPaise <= 0) return null;

    // 7. Extract Merchant / Counterparty
    String merchant = 'Unknown';
    String merchantSource = 'unknown';

    // Priority A: "X paid you" / "X sent you"
    final paidYouRegex = RegExp(
      r'^([A-Za-z0-9\s]{3,35}?)\s+(?:paid|sent)\s+you',
      caseSensitive: false,
    );
    final paidYouMatch = paidYouRegex.firstMatch(smsBody.trim());

    if (paidYouMatch != null) {
      merchant = paidYouMatch.group(1)!.trim();
      merchantSource = 'paid_you';
    } else {
      // Priority B: Card / ACH / UPI towards merchant patterns
      final cardMatch = _cardAtMerchantPattern.firstMatch(smsBody);
      final towardsMatch = _upiTowardsPattern.firstMatch(smsBody);
      final achMatch = _achForPattern.firstMatch(smsBody);

      if (cardMatch != null && cardMatch.group(1)?.trim().isNotEmpty == true) {
        merchant = cardMatch.group(1)!.trim();
        merchantSource = 'pattern';
      } else if (towardsMatch != null && towardsMatch.group(1)?.trim().isNotEmpty == true) {
        merchant = towardsMatch.group(1)!.trim();
        merchantSource = 'pattern';
      } else if (achMatch != null && achMatch.group(1)?.trim().isNotEmpty == true) {
        merchant = achMatch.group(1)!.trim();
        merchantSource = 'pattern';
      } else {
        // Priority C: UPI handle
        final upiMatch = _upiPattern.firstMatch(smsBody);
        if (upiMatch != null) {
          final upiVal = upiMatch.group(1)!;
          if (!upiVal.toLowerCase().startsWith('ref')) {
            merchant = upiVal.contains('@') ? upiVal.split('@').first : upiVal;
            merchantSource = 'upi';
          }
        }

        // Priority D: Standard merchant pattern
        if (merchant == 'Unknown') {
          final secondaryMatch = _merchantPatternSecondary.firstMatch(smsBody);
          final primaryMatch = _merchantPattern.firstMatch(smsBody);

          if (secondaryMatch != null &&
              secondaryMatch.group(1)?.trim().isNotEmpty == true) {
            merchant = secondaryMatch.group(1)!.trim();
            merchantSource = 'pattern';
          } else if (primaryMatch != null &&
              primaryMatch.group(1)?.trim().isNotEmpty == true) {
            final cand = primaryMatch.group(1)!.trim();
            final lowerCand = cand.toLowerCase();
            if (!lowerCand.startsWith('rs') &&
                !lowerCand.startsWith('inr') &&
                !lowerCand.startsWith('₹') &&
                !RegExp(r'^\d').hasMatch(lowerCand) &&
                !lowerCand.contains('account') &&
                !lowerCand.contains('a/c') &&
                !lowerCand.contains('your')) {
              merchant = cand;
              merchantSource = 'pattern';
            }
          }
        }
      }
    }

    // Clean up trailing punctuation and payment mode keywords in merchant name
    merchant = merchant
        .replaceAll(RegExp(r'\s+upi$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\.,;:]+$'), '')
        .trim();
    if (merchant.isEmpty) merchant = 'Unknown';

    // Normalize known merchant alias
    final upperM = merchant.toUpperCase();
    final words = upperM.split(RegExp(r'\s+'));
    for (final entry in _knownAliases.entries) {
      if (upperM == entry.key || words.contains(entry.key)) {
        merchant = entry.value;
        merchantSource = 'alias';
        break;
      }
    }

    // 8. Payment Mode
    String paymentMode = 'Bank Transfer';
    if (lower.contains('upi') || lower.contains('vpa') || smsBody.contains('@')) {
      paymentMode = 'UPI';
    } else if (lower.contains('atm') || lower.contains('cash withdrawal')) {
      paymentMode = 'ATM';
    } else if (lower.contains('credit card') ||
        lower.contains('debit card') ||
        lower.contains('cc ') ||
        lower.contains('dc ') ||
        lower.contains('card') ||
        lower.contains('pos')) {
      paymentMode = 'Card';
    } else if (lower.contains('auto') ||
        lower.contains('nach') ||
        lower.contains('mandate')) {
      paymentMode = 'Auto-debit';
    } else if (lower.contains('netbanking') ||
        lower.contains('imps') ||
        lower.contains('neft') ||
        lower.contains('rtgs')) {
      paymentMode = 'Bank Transfer';
    }

    // 9. Account Number & Bank Reference
    final accountMatch = _accountNoPattern.firstMatch(smsBody);
    final rawAccount = accountMatch?.group(1)?.trim() ?? '';
    final accountNo = rawAccount.replaceAll(RegExp(r'^[xX*]+'), '');

    final refMatch = _refNoPattern.firstMatch(smsBody);
    final bankRefNo = refMatch?.group(1)?.trim() ?? '';

    final canonicalType = rawDirection == 'credit' ? 'MONEY_IN' : 'MONEY_OUT';

    // 10. Multi-Attribute Heuristic Confidence Scoring
    // Note: Deterministic heuristic score, NOT an empirical calibrated probability.
    final double amountConfidence = (amountPaise > 0) ? 1.0 : 0.0;
    final double directionConfidence = (rawDirection == 'credit' || rawDirection == 'debit') ? 0.95 : 0.0;
    double merchantConfidence = 0.80;
    if (merchantSource == 'alias') {
      merchantConfidence = 1.0;
    } else if (merchantSource == 'paid_you' || merchantSource == 'upi') {
      merchantConfidence = 0.90;
    } else if (merchant == 'Unknown') {
      merchantConfidence = 0.20;
    }

    final double overallConfidence = double.parse((
      (amountConfidence * 0.35) +
      (directionConfidence * 0.35) +
      (merchantConfidence * 0.15) +
      (lifecycleConfidence * 0.15)
    ).toStringAsFixed(2));

    return ParsedSmsTransaction(
      amount: amountStr,
      amountPaise: amountPaise,
      type: canonicalType,
      rawDirection: rawDirection,
      merchant: merchant,
      paymentMode: paymentMode,
      accountNo: accountNo,
      bankRefNo: bankRefNo,
      isEligible: true,
      classification: rawDirection == 'credit' ? 'CREDIT' : 'DEBIT',
      lifecycleStatus: lifecycleStatus,
      amountConfidence: amountConfidence,
      directionConfidence: directionConfidence,
      merchantConfidence: merchantConfidence,
      lifecycleConfidence: lifecycleConfidence,
      overallConfidence: overallConfidence,
    );
  }
}
