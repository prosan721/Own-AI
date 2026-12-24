# Own AI — Personal Voice AI Agent (Android)

**Own AI** হলো একটি সম্পূর্ণ স্ট্যান্ডঅ্যালোন, লোকাল-ফার্স্ট **Personal Voice AI Agent** Android অ্যাপ (`com.myagent`)—যা **Flutter (Dart)** এবং একটি পাতলা **Kotlin Native Bridge** দিয়ে তৈরি। এখানে কোনো কাস্টম ব্যাকএন্ড সার্ভার বা বাধ্যতামূলক সাইনআপ/লগইন নেই; আপনার ফোনটিই লোকাল হাব ও রাউটার হিসেবে কাজ করে।

- **সমর্থিত ভাষা:** **বাংলা (`bn-IN`)**, **हिन्दी (`hi-IN`)**, এবং **English (`en-IN`)** — সাথে Banglish ও Hinglish ভয়েস/টেক্সট কমান্ড সাপোর্ট।

---

## মূল ফিচারসমূহ

1. **স্ক্রিন-অফ ভয়েস সার্ভিস (`WakeWordService.kt`):** স্ক্রিন বন্ধ বা লক থাকলেও লো-পাওয়ার Foreground Service + partial `WakeLock`-এর মাধ্যমে সক্রিয় থাকে।
   - *গুরুত্বপূর্ণ সীমাবদ্ধতা:* Android অপারেটিং সিস্টেম সম্পূর্ণ বন্ধ (Powered-off) ফোনকে ভয়েস দিয়ে চালু করতে পারে না।
   - ডিফল্টভাবে একটি বিল্ড-সেফ `BuildSafeDefaultWakeEngine` যুক্ত আছে (কোনো পেইড API কী ছাড়াই GitHub Actions-এ বিল্ড হয়)। `WakeWordEngine` ইন্টারফেস ইমপ্লিমেন্ট করে সহজেই **Vosk / openWakeWord / Porcupine** যুক্ত করা যাবে।
2. **সরাসরি ফোন থেকে Email কন্ট্রোল (২+ বছর ডেট সার্চ):**
   - **Gmail REST API** (OAuth2, `google_sign_in` + `http`) এবং **IMAP/SMTP** (`enough_mail`)—দুটোই সাপোর্ট করে।
   - আজকের ইনবক্স, সেন্ডার/সাবজেক্ট/কিওয়ার্ড সার্চ, নির্দিষ্ট তারিখ বা গত ২+ বছরের রেঞ্জ সার্চ (`after:YYYY/MM/DD before:YYYY/MM/DD`), ড্রাফট, রিপ্লাই, সেন্ড, আর্কাইভ ও ডিলিট।
   - **Send / Delete** করার আগে অবশ্যই ইউজার কনফার্মেশন নেওয়া হয়।
3. **SMS ও Phone Call কন্ট্রোল (`CallSmsHandler.kt`):** আজকের ও পুরনো SMS পড়া, কনফার্মেশনসহ SMS পাঠানো, সরাসরি কল (`ACTION_CALL`), কল লগ/মিসড কল এবং Android ভার্সন অনুমোদিত হলে `TelecomManager` দিয়ে কল ধরা/কাটা।
4. **লোকাল Notes CRUD (`sqflite`):** স্থায়ী নোটস (`own_ai_notes.db`)—চ্যাট মেমোরি থেকে সম্পূর্ণ আলাদা।
5. **YouTube ও Music কন্ট্রোল (`MediaAppHandler.kt`):** Allowlist-এ থাকা মিউজিক অ্যাপে `MediaSession`/`MediaController` ও `AudioManager` কন্ট্রোল, YouTube Intent/deep link সার্চ এবং ঐচ্ছিক Allowlist-গেটেড `AccessibilityService`।
6. **এফেমেরাল (RAM-Only) মেমোরি:** কথোপকথন কখনো SQLite, SharedPreferences, ফাইল বা ক্লাউডে সেভ হয় না। সর্বোচ্চ **১২টি টার্ন** RAM-এ থাকে; রিসেট, অ্যাপ বন্ধ বা `BatteryGuard` শাটডাউনে সম্পূর্ণ মুছে যায়।
7. **ডুপ্লিকেট / রিপিট অ্যাকশন গার্ড:** ১০ মিনিটের মধ্যে একই কাজ আবার চাইলে পজ করে বাংলা/हिन्दी/English-এ কনফার্মেশন চায়।
8. **User Allowlist + Dual-Layer Banking Blocker:** Dart এবং Kotlin **উভয় স্তরে** প্রধান ভারতীয় ব্যাঙ্ক/UPI/ওয়ালেট প্যাকেজ (GPay, PhonePe, Paytm, BHIM, YONO SBI, HDFC, ICICI, Axis, Kotak, CRED, Amazon Pay ইত্যাদি) এবং কিওয়ার্ড স্থায়ীভাবে ব্লকড। পাশাপাশি SMS, নোটিফিকেশন ও অ্যাক্সেসিবিলিটি টেক্সটে `OTP`, `UPI PIN`, `MPIN`, `CVV`, `IFSC`, `password` পাওয়া গেলে তৎক্ষণাৎ ড্রপ করা হয়।
9. **Adaptive Device Tier:** Startup-এ RAM, CPU cores, ABI (`arm64-v8a` / `armeabi-v7a`), Thermal status ও Battery Saver ডিটেক্ট করে **Low (≤4 GB)**, **Mid (6–8 GB)**, **High (≥8 GB)** মোড নির্বাচন ও থার্মাল ডাউনগ্রেড। বড় GGUF মডেল ফাইল APK-তে বান্ডেল করা হয়নি; `OnDeviceLlmStubProvider`-এ `llama.cpp`/`LiteRT` হুক রাখা আছে।
10. **24-Hour 40% Battery Safety Kill-Switch (`BatteryGuard.kt`):** Android যেহেতু সাধারণ অ্যাপকে সরাসরি exact per-app mAh দেয় না, তাই সার্ভিস চালু ও ফোন আনচার্জড থাকা অবস্থায় রোলিং ২৪ ঘণ্টার ব্যাটারি ড্রপ ও অ্যাক্টিভ মাইক/CPU আপটাইম ট্র্যাক করা হয়। ৪০% স্পর্শ করলে তৎক্ষণাৎ সার্ভিস বন্ধ, WakeLock/mic রিলিজ, RAM মেমোরি ওয়াইপ ও লোকাল নোটিফিকেশন পাঠানো হয়—পুনরায় চালু করতে **Manual Restart** চাপতে হয়।

---

## ১. GitHub Actions থেকে APK ডাউনলোড করবেন কীভাবে

1. GitHub রিপোজিটরির **Actions** ট্যাবে যান।
2. **Build Own AI Release APKs** ওয়ার্কফ্লো সিলেক্ট করে **Run workflow** চাপুন (অথবা `main` ব্রাঞ্চে `lib/**`, `android/**`, বা `pubspec.*` পুশ করলে অটোমেটিক চলবে)।
3. বিল্ড সফল হলে নিচের **Artifacts** সেকশন থেকে `own-ai-release-apks` ডাউনলোড ও আনজিপ করুন:
   - আধুনিক/৬৪-বিট ফোনের জন্য: `app-arm64-v8a-release.apk`
   - পুরনো/৩২-বিট ফোনের জন্য: `app-armeabi-v7a-release.apk`

> **নিরাপত্তা:** কখনোই API Key, OAuth Client Secret বা IMAP App Password গিটহাব রিপোজিটরি বা YAML-এ আপলোড করবেন না।

---

## ২. Android 13+ "Allow restricted settings" সেটআপ (সাইডলোডেড APK)

Android 13 বা তার পরের ভার্সনে সরাসরি APK ইনস্টল করলে SMS, Call Log ও Accessibility পারমিশন প্রাথমিকভাবে লক থাকতে পারে:

1. ফোনের **Settings → Apps → Own AI** (বা অ্যাপের Settings থেকে **Open App Info** বাটন)।
2. উপরে ডানদিকের ৩টি ডট (**⋮**) মেনুতে ট্যাপ করুন।
3. **Allow restricted settings** অপশনটি অন করুন।
4. এরপর Own AI-তে ফিরে **SMS / Call / Mic**, **Media Notification Access** এবং (চাইলে) **Accessibility** চালু করুন।

---

## ৩. ব্যাটারি অপ্টিমাইজেশন ছাড়

স্ক্রিন-অফ ভয়েস সার্ভিস যেন Android হঠাৎ বন্ধ না করে, তাই অ্যাপের **Settings** থেকে **ব্যাটারি অপ্টিমাইজেশন ছাড় দিন** বাটনে চাপ দিয়ে Own AI-কে **Unrestricted / Don't optimize** করে নিন। (সুরক্ষার জন্য `BatteryGuard` ২৪ ঘণ্টায় ৪০% লিমিট চালু রাখে।)

---

## ৪. Email সেটআপ (সার্ভার ছাড়া সরাসরি ফোন থেকে)

### অপশন A: Gmail REST API (OAuth2)
1. Google Cloud Console-এ একটি নতুন প্রোজেক্ট তৈরি করে **Gmail API** Enable করুন।
2. **Android OAuth Client ID** তৈরি করুন—প্যাকেজ নাম দিন `com.myagent` এবং আপনার সাইনিং কী-এর **SHA-1** fingerprint দিন।
3. অ্যাপের **Settings → Email Setup → Gmail OAuth2 → Google Sign-In** চাপুন।

### অপশন B: IMAP / SMTP (Gmail App Password সহ সবচেয়ে সহজ)
1. আপনার Google Account-এ **2-Step Verification** চালু করে একটি **App Password** তৈরি করুন।
2. অ্যাপের **Settings → Email Setup → IMAP / SMTP** বেছে নিন।
3. Email ও App Password দিয়ে **Save** চাপুন (পাসওয়ার্ড শুধু `flutter_secure_storage`-এ এনক্রিপ্টেড অবস্থায় থাকবে)।
   - Default Gmail Hosts: `imap.gmail.com:993` এবং `smtp.gmail.com:465`।

---

## ৫. ঐচ্ছিক Cloud LLM API Key সেটআপ

কোনো API Key না দিলেও সব লোকাল কমান্ড (Call, SMS, Notes, Music, YouTube, Gmail/IMAP) সম্পূর্ণ কাজ করবে। খোলামেলা আড্ডা বা স্মার্ট উত্তরের জন্য:
1. **Settings → Optional Cloud LLM API Key** অংশে যান।
2. **Gemini REST API** অথবা যেকোনো **OpenAI-Compatible** endpoint বেছে আপনার নিজের API Key দিন।
3. Key শুধু ফোনের `flutter_secure_storage`-এ থাকে এবং সরাসরি ফোন থেকে API-তে কল যায়।

---

## ৬. লোকাল ডেভেলপমেন্ট ও টেস্ট কমান্ড

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

APK ইনস্টল করার পর প্রথম দিনই **Allowlist** স্ক্রিনে আপনার ফোনের কোনো ব্যাঙ্ক/UPI অ্যাপ (যেমন PhonePe বা Google Pay) টগল করার চেষ্টা করে যাচাই করে নিন যে অ্যাপটি নিজেই সেটিকে স্থায়ীভাবে লক/ব্লক করছে কি না।

---

## ৭. এক্সটেনশন হুক (Wake-Word ও On-Device LLM)

- **অফলাইন Wake-Word:** `android/app/src/main/kotlin/com/myagent/WakeWordService.kt`-এ `WakeWordEngine` ইমপ্লিমেন্ট করে `WakeWordService.setCustomEngineFactory(...)` কল করুন (Vosk / openWakeWord / Porcupine)।
- **অন-ডিভাইস LLM (Mid/High টিয়ার):** `lib/core/llm_provider.dart`-এর `OnDeviceLlmStubProvider`-এ আপনার `llama.cpp` FFI বা `LiteRT` রানটাইম যুক্ত করে লোকাল `.gguf` মডেল পাথ দিন।