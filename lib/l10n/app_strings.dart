/// Lightweight 3-language localization for Own AI (Bengali, Hindi, English).
enum AppLanguage {
  bengali('bn', 'bn-IN', 'বাংলা'),
  hindi('hi', 'hi-IN', 'हिन्दी'),
  english('en', 'en-IN', 'English');

  const AppLanguage(this.code, this.sttLocale, this.displayName);
  final String code;
  final String sttLocale;
  final String displayName;

  static AppLanguage fromCode(String? code) {
    return switch (code?.toLowerCase()) {
      'hi' || 'hi-in' => AppLanguage.hindi,
      'en' || 'en-in' || 'en-us' => AppLanguage.english,
      _ => AppLanguage.bengali,
    };
  }
}

class AppStrings {
  AppStrings(this.language);

  final AppLanguage language;

  bool get isBn => language == AppLanguage.bengali;
  bool get isHi => language == AppLanguage.hindi;
  bool get isEn => language == AppLanguage.english;

  String pick({required String bn, required String hi, required String en}) {
    return switch (language) {
      AppLanguage.bengali => bn,
      AppLanguage.hindi => hi,
      AppLanguage.english => en,
    };
  }

  String get appTitle => 'Own AI';
  String get appSubtitle => pick(
        bn: 'ব্যক্তিগত ভয়েস এআই এজেন্ট (লোকাল হাব)',
        hi: 'व्यक्तिगत वॉइस एआई एजेंट (लोकल हब)',
        en: 'Personal Voice AI Agent (Local Hub)',
      );

  // Navigation
  String get navHome => pick(bn: 'হোম', hi: 'होम', en: 'Home');
  String get navNotes => pick(bn: 'নোটস', hi: 'नोट्स', en: 'Notes');
  String get navAllowlist => pick(bn: 'অ্যাপ লিস্ট', hi: 'ऐप सूची', en: 'Allowlist');
  String get navSettings => pick(bn: 'সেটিংস', hi: 'सेटिंग्स', en: 'Settings');

  // Home / Voice
  String get startListening => pick(
        bn: 'শোনা শুরু করুন',
        hi: 'सुनना शुरू करें',
        en: 'Start Listening',
      );
  String get stopListening => pick(
        bn: 'থামান',
        hi: 'रोकें',
        en: 'Stop Listening',
      );
  String get typeCommandHint => pick(
        bn: 'কমান্ড লিখুন (বাংলা / हिन्दी / English / Banglish / Hinglish)...',
        hi: 'कमांड लिखें (हिन्दी / বাংলা / English / Hinglish / Banglish)...',
        en: 'Type a command (EN / BN / HI / Banglish / Hinglish)...',
      );
  String get send => pick(bn: 'পাঠান', hi: 'भेजें', en: 'Send');
  String get resetSession => pick(
        bn: 'মেমোরি মুছুন',
        hi: 'मेमोरी साफ करें',
        en: 'Clear RAM Session',
      );
  String get ramMemoryBadge => pick(
        bn: 'শুধু RAM মেমোরি (সংরক্ষিত হয় না)',
        hi: 'केवल RAM मेमोरी (सेव नहीं होती)',
        en: 'RAM-Only Memory (Not Saved)',
      );
  String get screenOffServiceTitle => pick(
        bn: 'স্ক্রিন-অফ ভয়েস সার্ভিস',
        hi: 'स्क्रीन-ऑफ वॉइस सर्विस',
        en: 'Screen-Off Voice Service',
      );
  String get screenOffLimitNote => pick(
        bn: 'মনে রাখবেন: স্ক্রিন অফ/লক থাকলে কাজ করবে, কিন্তু সম্পূর্ণ বন্ধ (Power Off) ফোন Android চালু করতে পারে না।',
        hi: 'ध्यान दें: स्क्रीन ऑफ/लॉक होने पर काम करेगा, लेकिन पूरी तरह बंद (Power Off) फोन Android चालू नहीं कर सकता।',
        en: 'Note: Works when screen is off/locked, but Android cannot wake a completely powered-off phone.',
      );
  String get batteryKillBannerTitle => pick(
        bn: 'Battery Guard দ্বারা বন্ধ হয়েছে',
        hi: 'Battery Guard द्वारा बंद किया गया',
        en: 'Stopped by Battery Guard',
      );
  String get batteryKillBannerBody => pick(
        bn: 'গত ২৪ ঘণ্টায় আনচার্জড অবস্থায় ব্যাটারি ব্যবহার ৪০% ছুঁয়েছে। নিরাপত্তা কারণে এজেন্ট বন্ধ আছে এবং RAM মেমোরি মুছে ফেলা হয়েছে।',
        hi: 'पिछले 24 घंटों में अनचार्ज्ड स्थिति में बैटरी उपयोग 40% तक पहुँच गया। सुरक्षा के लिए एजेंट बंद है और RAM मेमोरी साफ कर दी गई है।',
        en: 'Rolling 24h uncharged battery drop hit 40%. Agent stopped safely and RAM session memory was wiped.',
      );
  String get manualRestartBtn => pick(
        bn: 'ম্যানুয়ালি আবার চালু করুন',
        hi: 'मैन्युअली फिर चालू करें',
        en: 'Manual Restart',
      );

  // Confirmations & Guard
  String get duplicateActionPrompt => pick(
        bn: 'এই কাজটি একটু আগেই করা হয়েছে। আপনি কি আবার করতে চান?',
        hi: 'यह काम अभी थोड़ी देर पहले ही किया गया है। क्या आप इसे फिर से करना चाहते हैं?',
        en: 'This action was just performed recently. Do you want to do it again?',
      );
  String get confirmTitle => pick(
        bn: 'নিশ্চিত করুন',
        hi: 'पुष्टि करें',
        en: 'Confirm Action',
      );
  String get confirmYes => pick(bn: 'হ্যাঁ, করুন', hi: 'हाँ, करें', en: 'Yes, Proceed');
  String get confirmNo => pick(bn: 'না, বাতিল', hi: 'नहीं, रद्द करें', en: 'No, Cancel');

  // Allowlist & Banking Blocker
  String get allowlistHeader => pick(
        bn: 'কোন অ্যাপে Own AI কাজ করবে তা বেছে নিন। ব্যাঙ্কিং/UPI/ওয়ালেট অ্যাপ স্থায়ীভাবে ব্লক করা।',
        hi: 'चुनें कि Own AI किन ऐप्स को एक्सेस करे। बैंकिंग/UPI/वॉलेट ऐप स्थायी रूप से ब्लॉक हैं।',
        en: 'Choose which apps Own AI can access. Banking/UPI/Wallet apps are permanently blocked.',
      );
  String get blockedByBankingGuard => pick(
        bn: 'ব্যাঙ্কিং গার্ডে লকড (কখনো খোলা যাবে না)',
        hi: 'बैंकिंग गार्ड में लॉक्ड (कभी नहीं खुलेगा)',
        en: 'Locked by Banking Guard (Always Blocked)',
      );
  String get bankingRefusedToast => pick(
        bn: 'নিরাপত্তার কারণে ব্যাঙ্কিং/UPI/ওয়ালেট অ্যাপে অ্যাক্সেস স্থায়ীভাবে নিষিদ্ধ।',
        hi: 'सुरक्षा कारणों से बैंकिंग/UPI/वॉलेट ऐप की अनुमति स्थायी रूप से बंद है।',
        en: 'Access to banking/UPI/wallet apps is permanently refused for your safety.',
      );
  String get sensitiveDroppedWarning => pick(
        bn: 'OTP/PIN/CVV/MPIN জাতীয় গোপন তথ্য পাওয়া গেছে—নিরাপত্তার জন্য এটি সাথে সাথে বাদ দেওয়া হয়েছে।',
        hi: 'OTP/PIN/CVV/MPIN जैसी संवेदनशील जानकारी मिली—सुरक्षा के लिए इसे तुरंत हटा दिया गया।',
        en: 'Sensitive OTP/PIN/CVV/MPIN content detected and immediately dropped.',
      );

  // Notes
  String get notesEmpty => pick(
        bn: 'এখনো কোনো নোট নেই। ভয়েস দিয়ে বলুন বা + বাটনে চাপুন।',
        hi: 'अभी कोई नोट नहीं है। बोलकर जोड़ें या + बटन दबाएँ।',
        en: 'No notes yet. Add one by voice or tap +.',
      );
  String get newNote => pick(bn: 'নতুন নোট', hi: 'नया नोट', en: 'New Note');
  String get editNote => pick(bn: 'নোট সম্পাদনা', hi: 'नोट संपादित करें', en: 'Edit Note');
  String get noteTitleHint => pick(bn: 'শিরোনাম', hi: 'शीर्षक', en: 'Title');
  String get noteContentHint => pick(bn: 'বিস্তারিত লিখুন...', hi: 'विवरण लिखें...', en: 'Write note details...');
  String get save => pick(bn: 'সেভ করুন', hi: 'सेव करें', en: 'Save');
  String get delete => pick(bn: 'মুছুন', hi: 'हटाएँ', en: 'Delete');
  String get searchNotesHint => pick(bn: 'নোট খুঁজুন...', hi: 'नोट खोजें...', en: 'Search notes...');

  // Settings
  String get languageSetting => pick(bn: 'ভাষা (UI ও ভয়েস)', hi: 'भाषा (UI और वॉइस)', en: 'Language (UI & Voice)');
  String get batteryOptBtn => pick(
        bn: 'ব্যাটারি অপ্টিমাইজেশন ছাড় দিন',
        hi: 'बैटरी ऑप्टिमाइज़ेशन छूट दें',
        en: 'Disable Battery Optimization',
      );
  String get restrictedSettingsBtn => pick(
        bn: 'Android 13+ Restricted Settings গাইড',
        hi: 'Android 13+ Restricted Settings गाइड',
        en: 'Android 13+ Restricted Settings Guide',
      );
  String get restrictedSettingsSteps => pick(
        bn: '১) App Info খুলুন\n২) উপরে ডানদিকের ৩টি ডট (⋮) মেনুতে ট্যাপ করুন\n৩) "Allow restricted settings" নির্বাচন করুন\n৪) এরপর SMS / Call Log / Accessibility পারমিশন দিন।',
        hi: '1) App Info खोलें\n2) ऊपर दाईं ओर 3 डॉट्स (⋮) मेनू पर टैप करें\n3) "Allow restricted settings" चुनें\n4) अब SMS / Call Log / Accessibility अनुमति दें।',
        en: '1) Open App Info\n2) Tap the top-right 3-dot (⋮) menu\n3) Select "Allow restricted settings"\n4) Then enable SMS / Call Log / Accessibility permissions.',
      );
  String get emailConfigTitle => pick(
        bn: 'ইমেইল সেটআপ (সরাসরি ফোন থেকে)',
        hi: 'ईमेल सेटअप (सीधे फोन से)',
        en: 'Email Setup (Direct from Phone)',
      );
  String get llmConfigTitle => pick(
        bn: 'ঐচ্ছিক Cloud LLM API কী',
        hi: 'वैकल्पिक Cloud LLM API कुंजी',
        en: 'Optional Cloud LLM API Key',
      );
  String get openAccessibilityBtn => pick(
        bn: 'Accessibility সেটিংস খুলুন (ঐচ্ছিক)',
        hi: 'Accessibility सेटिंग्स खोलें (वैकल्पिक)',
        en: 'Open Accessibility Settings (Optional)',
      );
  String get openNotifListenerBtn => pick(
        bn: 'Media Notification Access খুলুন',
        hi: 'Media Notification Access खोलें',
        en: 'Open Media Notification Access',
      );
}
