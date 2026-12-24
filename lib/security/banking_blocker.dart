/// Result returned when checking an app package/label against BankingBlocker.
class BankingBlockResult {
  const BankingBlockResult({required this.blocked, this.reason});

  final bool blocked;
  final String? reason;
}

/// Result returned when inspecting text for OTP / PIN / CVV / MPIN / IFSC data.
class SensitiveTextResult {
  const SensitiveTextResult({required this.sensitive, this.matchedCategory});

  final bool sensitive;
  final String? matchedCategory;
}

/// Dart-side layer of the Dual-Layer Hardcoded Banking / UPI / Wallet Blocker.
///
/// Mirrors `android/app/src/main/kotlin/com/myagent/BankingBlocker.kt` so that
/// banking/finance apps are permanently refused in BOTH the UI layer and the
/// native Kotlin runtime/accessibility/notification/intent layer.
class BankingBlocker {
  BankingBlocker._();

  static const Set<String> blockedPackages = {
    'com.google.android.apps.nbu.paisa.user', // Google Pay (Tez)
    'com.google.android.apps.walletnfcrel', // Google Wallet
    'com.phonepe.app', // PhonePe
    'com.phonepe.app.business', // PhonePe Business
    'net.one97.paytm', // Paytm
    'com.paytm.business', // Paytm Business
    'in.org.npci.upiapp', // BHIM UPI
    'com.sbi.lotusintouch', // YONO SBI
    'com.sbi.SBIFreedomPlus', // YONO Lite SBI
    'com.sbi.upi', // BHIM SBI Pay
    'com.snapwork.hdfc', // HDFC Bank MobileBanking
    'com.hdfcbank.payzapp', // PayZapp
    'com.csam.icici.bank.imobile', // ICICI iMobile Pay
    'com.axis.mobile', // Axis Mobile
    'com.msf.kbank.mobile', // Kotak Mobile Banking
    'com.kotak.bank.mobile', // Kotak 811 / Mobile
    'com.dreamplug.androidapp', // CRED
    'in.amazon.mShop.android.shopping', // Amazon (includes Amazon Pay)
    'com.amazon.mShop.android.shopping', // Amazon Global (includes Amazon Pay)
    'com.amazon.mpay', // Amazon Pay
    'in.amazon.amazonpay', // Amazon Pay
    'com.mobikwik_new', // MobiKwik
    'com.freecharge.android', // Freecharge
    'com.bharatpe.app', // BharatPe
    'com.postpe.app', // PostPe
    'com.naviapp', // Navi UPI/Loan
    'com.groww.android', // Groww
    'com.zerodha.kite3', // Zerodha Kite
    'com.nextbillion.groww', // Groww
    'com.bankofbaroda.mconnect', // Bob World
    'com.Version1', // PNB One
    'com.canarabank.mobility', // Canara ai1
    'com.infrasoft.uboi', // Union Vyom
    'com.icicibank.pockets', // ICICI Pockets
    'com.indusind.indusmobile', // IndusMobile
    'com.idfcfirstbank.optimus', // IDFC First Bank
    'com.fedmobile', // FedMobile
    'com.yesbank.yesmobile', // YES Mobile
    'com.paypal.android.p2pmobile', // PayPal
    'com.razorpay.payments', // Razorpay
    'com.airtel.paymentsbank', // Airtel Payments Bank
    'com.myairtelapp', // Airtel Thanks (includes Payments Bank/UPI)
    'com.jio.myjio', // Jio (includes JioFinance/UPI)
  };

  static const List<String> _keywordTokens = [
    'bank',
    'upi',
    'pay',
    'wallet',
    'netbank',
    'netbanking',
    'finance',
    'yono',
    'loan',
    'paisa',
    'cred',
    'paytm',
    'phonepe',
    'bhim',
    'gpay',
    'bhimupi',
    'imobile',
    'payzapp',
    'mobikwik',
    'freecharge',
    'bharatpe',
    'razorpay',
    'neft',
    'rtgs',
    'imps',
    'demat',
    'mutualfund',
    'creditcard',
    'debitcard',
  ];

  static final RegExp _tokenSplitRegex = RegExp(r'[._\-\s/]+');
  static final RegExp _shortSensitiveBoundary = RegExp(
    r'\b(otp|cvv|cvc|mpin|ifsc)\b',
    caseSensitive: false,
  );
  static final RegExp _ifscCodeRegex = RegExp(r'\b[A-Z]{4}0[A-Z0-9]{6}\b');

  static const List<MapEntry<String, String>> _sensitivePhrases = [
    MapEntry('upi pin', 'UPI_PIN'),
    MapEntry('enter pin', 'PIN_PROMPT'),
    MapEntry('enter your pin', 'PIN_PROMPT'),
    MapEntry('mpin', 'MPIN'),
    MapEntry('m-pin', 'MPIN'),
    MapEntry('atm pin', 'ATM_PIN'),
    MapEntry('card pin', 'CARD_PIN'),
    MapEntry('one time password', 'OTP'),
    MapEntry('one-time password', 'OTP'),
    MapEntry('verification code', 'OTP'),
    MapEntry('security code', 'CVV'),
    MapEntry('account password', 'PASSWORD'),
    MapEntry('netbanking password', 'PASSWORD'),
    MapEntry('transaction password', 'PASSWORD'),
    MapEntry('login password', 'PASSWORD'),
    MapEntry('ifsc', 'IFSC'),
    MapEntry('cvv', 'CVV'),
    MapEntry('cvc', 'CVV'),
    MapEntry('otp', 'OTP'),
  ];

  static BankingBlockResult checkPackage(String? packageName, {String? appLabel}) {
    final pkg = (packageName ?? '').trim().toLowerCase();
    if (pkg.isEmpty || pkg == 'com.myagent') {
      return const BankingBlockResult(blocked: false);
    }

    if (blockedPackages.any((item) => item.toLowerCase() == pkg)) {
      return const BankingBlockResult(
        blocked: true,
        reason: 'Hardcoded banking/UPI/wallet package block',
      );
    }

    final normalizedLabel = (appLabel ?? '').trim().toLowerCase();
    if (normalizedLabel.contains('amazon pay') ||
        normalizedLabel.contains('google pay') ||
        normalizedLabel.contains('apple pay') ||
        normalizedLabel.contains('samsung pay') ||
        normalizedLabel.contains('mi pay')) {
      return const BankingBlockResult(
        blocked: true,
        reason: 'Payment/Wallet label blocked',
      );
    }

    final tokens = <String>{
      ...pkg.split(_tokenSplitRegex).where((t) => t.isNotEmpty),
      if (normalizedLabel.isNotEmpty)
        ...normalizedLabel.split(_tokenSplitRegex).where((t) => t.isNotEmpty),
    };

    for (final keyword in _keywordTokens) {
      if (tokens.contains(keyword)) {
        return BankingBlockResult(
          blocked: true,
          reason: 'Finance keyword blocked: $keyword',
        );
      }
      if (keyword.length >= 4 &&
          (pkg.contains(keyword) || normalizedLabel.contains(keyword))) {
        return BankingBlockResult(
          blocked: true,
          reason: 'Finance term blocked: $keyword',
        );
      }
    }

    return const BankingBlockResult(blocked: false);
  }

  static bool isPackageBlocked(String? packageName, {String? appLabel}) {
    return checkPackage(packageName, appLabel: appLabel).blocked;
  }

  static SensitiveTextResult containsSensitiveText(String? text) {
    if (text == null || text.trim().isEmpty) {
      return const SensitiveTextResult(sensitive: false);
    }
    final lower = text.toLowerCase();

    for (final entry in _sensitivePhrases) {
      if (entry.key.length <= 4) {
        if (_shortSensitiveBoundary.hasMatch(lower)) {
          return SensitiveTextResult(
            sensitive: true,
            matchedCategory: entry.value,
          );
        }
      } else if (lower.contains(entry.key)) {
        return SensitiveTextResult(
          sensitive: true,
          matchedCategory: entry.value,
        );
      }
    }

    if (_ifscCodeRegex.hasMatch(text)) {
      return const SensitiveTextResult(sensitive: true, matchedCategory: 'IFSC');
    }

    return const SensitiveTextResult(sensitive: false);
  }
}
