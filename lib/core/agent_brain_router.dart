import 'package:intl/intl.dart';

import '../l10n/app_strings.dart';
import '../security/banking_blocker.dart';
import '../tools/call_sms_service.dart';
import '../tools/email_service.dart';
import '../tools/media_control_service.dart';
import '../tools/notes_service.dart';
import 'agent_session_memory.dart';
import 'device_tier_manager.dart';
import 'llm_provider.dart';

class PendingConfirmationAction {
  const PendingConfirmationAction({
    required this.actionName,
    required this.target,
    required this.description,
    required this.isDuplicateWarning,
    required this.execute,
  });

  final String actionName;
  final String target;
  final String description;
  final bool isDuplicateWarning;
  final Future<String> Function() execute;
}

class AgentRouteResponse {
  const AgentRouteResponse({
    required this.reply,
    this.pendingConfirmation,
    this.wasSensitiveDropped = false,
  });

  final String reply;
  final PendingConfirmationAction? pendingConfirmation;
  final bool wasSensitiveDropped;
}

/// Deterministic BN / HI / EN / Banglish / Hinglish command router with:
/// - Sensitive OTP/PIN/CVV/MPIN drop guard
/// - Duplicate / repeat action guard (10-minute RAM window)
/// - Mandatory confirmation before sending SMS/Email or deleting Email/Note
/// - Adaptive device-tier LLM routing (cloud fallback when configured)
class AgentBrainRouter {
  AgentBrainRouter({
    required this.memory,
    required this.tierManager,
    required this.notesService,
    required this.callSmsService,
    required this.mediaService,
    required this.emailService,
    required this.cloudLlm,
    this.localFallback = const LocalRuleFallbackProvider(),
  });

  final AgentSessionMemory memory;
  final DeviceTierManager tierManager;
  final NotesService notesService;
  final CallSmsService callSmsService;
  final MediaControlService mediaService;
  final EmailService emailService;
  final UserCloudLlmProvider cloudLlm;
  final LlmProvider localFallback;

  static final RegExp _phoneRegex = RegExp(r'(\+?\d[\d\s\-]{6,14}\d)');
  static final RegExp _isoDateRegex = RegExp(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})');

  Future<AgentRouteResponse> handleInput(
    String rawInput, {
    required AppLanguage language,
  }) async {
    final s = AppStrings(language);
    final input = rawInput.trim();
    if (input.isEmpty) {
      return AgentRouteResponse(
        reply: s.pick(
          bn: 'কিছু বলুন বা লিখুন, আমি শুনছি।',
          hi: 'कुछ बोलिए या लिखिए, मैं सुन रहा हूँ।',
          en: 'Say or type something, I am listening.',
        ),
      );
    }

    // Hard security rule: never store, log, or speak OTP/PIN/CVV/MPIN/IFSC.
    if (BankingBlocker.containsSensitiveText(input).sensitive) {
      return AgentRouteResponse(
        reply: s.sensitiveDroppedWarning,
        wasSensitiveDropped: true,
      );
    }

    final lower = input.toLowerCase();

    // Refuse banking/UPI/wallet control intents explicitly.
    if (_isBankingIntent(lower)) {
      return AgentRouteResponse(reply: s.bankingRefusedToast);
    }

    memory.addTurn(role: 'user', text: input);

    // 1. Casual "adda" / greetings (instant low-latency reply)
    final greeting = _tryCasualGreeting(lower, s);
    if (greeting != null) {
      memory.addTurn(role: 'assistant', text: greeting);
      return AgentRouteResponse(reply: greeting);
    }

    // 2. YouTube search / open
    if (_matchesAny(lower, ['youtube', 'ইউটিউব', 'यूट्यूब', 'yt '])) {
      final query = input
          .replaceAll(
            RegExp(
              r'(youtube|ইউটিউবে|ইউটিউব|यूट्यूब पर|यूट्यूब|yt|search|খোঁজো|খুজো|চালাও|खोजो|चलाओ|open|খোলো|खोलो)',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      final finalQuery = query.isEmpty ? 'trending music' : query;
      if (memory.isDuplicateAction(actionName: 'youtube_search', target: finalQuery)) {
        return _askDuplicate(
          s: s,
          actionName: 'youtube_search',
          target: finalQuery,
          description: s.duplicateActionPrompt,
          execute: () async {
            final res = await mediaService.openYouTubeSearch(finalQuery);
            memory.recordAction(actionName: 'youtube_search', target: finalQuery);
            return res['ok'] == true
                ? s.pick(
                    bn: 'YouTube-এ "$finalQuery" খুলে দিলাম।',
                    hi: 'YouTube पर "$finalQuery" खोल दिया।',
                    en: 'Opened "$finalQuery" on YouTube.',
                  )
                : s.pick(
                    bn: 'YouTube খোলা যায়নি।',
                    hi: 'YouTube नहीं खुल सका।',
                    en: 'Could not open YouTube.',
                  );
          },
        );
      }
      final res = await mediaService.openYouTubeSearch(finalQuery);
      if (res['ok'] == true) {
        memory.recordAction(actionName: 'youtube_search', target: finalQuery);
      }
      final reply = res['ok'] == true
          ? s.pick(
              bn: 'YouTube-এ "$finalQuery" খুলে দিলাম।',
              hi: 'YouTube पर "$finalQuery" खोल दिया।',
              en: 'Opened "$finalQuery" on YouTube.',
            )
          : s.pick(
              bn: 'YouTube খোলা যায়নি: ${res['reason'] ?? ''}',
              hi: 'YouTube नहीं खुल सका: ${res['reason'] ?? ''}',
              en: 'Could not open YouTube: ${res['reason'] ?? ''}',
            );
      memory.addTurn(role: 'assistant', text: reply);
      return AgentRouteResponse(reply: reply);
    }

    // 3. Volume controls
    if (_matchesAny(lower, ['volume', 'ভলিউম', 'সাউন্ড', 'आवाज', 'आवाज़', 'mute', 'unmute', 'মিউট'])) {
      String dir = 'up';
      if (_matchesAny(lower, ['unmute', 'আনমিউট', 'अनम्यूट'])) {
        dir = 'unmute';
      } else if (_matchesAny(lower, ['mute', 'মিউট', 'म्यूट'])) {
        dir = 'mute';
      } else if (_matchesAny(lower, ['down', 'কমাও', 'কম', 'low', 'कम', 'घटाओ'])) {
        dir = 'down';
      }
      final res = await mediaService.adjustVolume(dir);
      final pct = res['currentPercent'] ?? 0;
      final reply = s.pick(
        bn: 'মিডিয়া ভলিউম এখন $pct%।',
        hi: 'मीडिया वॉल्यूम अब $pct% है।',
        en: 'Media volume is now $pct%.',
      );
      memory.addTurn(role: 'assistant', text: reply);
      return AgentRouteResponse(reply: reply);
    }

    // 4. Music playback controls (MediaSession / MediaController)
    final mediaAction = _parseMediaAction(lower);
    if (mediaAction != null) {
      if (mediaAction == 'now_playing') {
        final info = await mediaService.getNowPlaying();
        final reply = info['available'] == true
            ? s.pick(
                bn: 'এখন চলছে: ${info['title'] ?? 'অজানা গান'} ${info['artist'] != null ? '- ${info['artist']}' : ''}।',
                hi: 'अभी चल रहा है: ${info['title'] ?? 'अज्ञात गाना'} ${info['artist'] != null ? '- ${info['artist']}' : ''}।',
                en: 'Now playing: ${info['title'] ?? 'Unknown track'} ${info['artist'] != null ? 'by ${info['artist']}' : ''}.',
              )
            : s.pick(
                bn: 'এখন কোনো অনুমোদিত মিউজিক অ্যাপ চলছে না। Allowlist ও Notification Access চালু আছে কি না দেখুন।',
                hi: 'अभी कोई अनुमत म्यूजिक ऐप नहीं चल रहा है। Allowlist और Notification Access जाँचें।',
                en: 'No allowed music session active. Check Allowlist and Notification Access.',
              );
        memory.addTurn(role: 'assistant', text: reply);
        return AgentRouteResponse(reply: reply);
      }

      final res = await mediaService.sendMediaAction(mediaAction);
      final reply = res['ok'] == true
          ? s.pick(
              bn: 'মিডিয়া কমান্ড ($mediaAction) সম্পন্ন হয়েছে।',
              hi: 'मीडिया कमांड ($mediaAction) हो गया।',
              en: 'Media command ($mediaAction) done.',
            )
          : s.pick(
              bn: 'মিডিয়া কন্ট্রোল করা যায়নি। অ্যাপটি Allowlist-এ আছে কি না দেখুন।',
              hi: 'मीडिया कंट्रोल नहीं हो सका। ऐप को Allowlist में जोड़ें।',
              en: 'Could not control media. Ensure the app is in Allowlist.',
            );
      memory.addTurn(role: 'assistant', text: reply);
      return AgentRouteResponse(reply: reply);
    }

    // 5. Local Notes CRUD
    if (_matchesAny(lower, ['note', 'নোট', 'नोट', 'note likho', 'note add', 'note banao'])) {
      if (_matchesAny(lower, ['list', 'show', 'দেখাও', 'পড়ো', 'পড়ো', 'दिखाओ', 'पढ़ो', 'সব'])) {
        final notes = await notesService.listNotes();
        final reply = notes.isEmpty
            ? s.notesEmpty
            : s.pick(
                bn: 'আপনার ${notes.length}টি নোট আছে। সর্বশেষটি: "${notes.first.title}"।',
                hi: 'आपके पास ${notes.length} नोट हैं। सबसे नया: "${notes.first.title}"।',
                en: 'You have ${notes.length} notes. Latest: "${notes.first.title}".',
              );
        memory.addTurn(role: 'assistant', text: reply);
        return AgentRouteResponse(reply: reply);
      }

      final content = input
          .replaceAll(
            RegExp(
              r'(create|add|save|write|note|নোট|লিখো|লেখো|বানাও|সেভ|রাখো|नोट|लिखो|बनाओ|सेव|करो|likho|banao|rakho|:)',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      final noteText = content.isEmpty ? input : content;
      if (memory.isDuplicateAction(actionName: 'create_note', target: noteText)) {
        return _askDuplicate(
          s: s,
          actionName: 'create_note',
          target: noteText,
          description: s.duplicateActionPrompt,
          execute: () async {
            await notesService.createNote(
              title: _shortTitle(noteText),
              content: noteText,
            );
            memory.recordAction(actionName: 'create_note', target: noteText);
            return s.pick(
              bn: 'নোট সেভ করা হয়েছে: "${_shortTitle(noteText)}"।',
              hi: 'नोट सेव हो गया: "${_shortTitle(noteText)}"।',
              en: 'Saved note: "${_shortTitle(noteText)}".',
            );
          },
        );
      }
      await notesService.createNote(
        title: _shortTitle(noteText),
        content: noteText,
      );
      memory.recordAction(actionName: 'create_note', target: noteText);
      final reply = s.pick(
        bn: 'নোট সেভ করা হয়েছে: "${_shortTitle(noteText)}"।',
        hi: 'नोट सेव हो गया: "${_shortTitle(noteText)}"।',
        en: 'Saved note: "${_shortTitle(noteText)}".',
      );
      memory.addTurn(role: 'assistant', text: reply);
      return AgentRouteResponse(reply: reply);
    }

    // 6. Phone Call controls
    if (_matchesAny(lower, ['missed call', 'মিসড কল', 'मिस कॉल', 'call log', 'কল লগ', 'कॉल लॉग'])) {
      final logs = await callSmsService.getCallLogs(
        missedOnly: _matchesAny(lower, ['missed', 'মিসড', 'मिस']),
        limit: 5,
      );
      final reply = logs.isEmpty
          ? s.pick(
              bn: 'কোনো সাম্প্রতিক কল লগ পাওয়া যায়নি (পারমিশন চেক করুন)।',
              hi: 'कोई हालिया कॉल लॉग नहीं मिला (अनुमति जाँचें)।',
              en: 'No recent call logs found (check Call Log permission).',
            )
          : s.pick(
              bn: 'মোট ${logs.length}টি কল পাওয়া গেছে। সর্বশেষ: ${logs.first.name.isNotEmpty ? logs.first.name : logs.first.number} (${logs.first.type})।',
              hi: 'कुल ${logs.length} कॉल मिले। आखिरी: ${logs.first.name.isNotEmpty ? logs.first.name : logs.first.number} (${logs.first.type})।',
              en: 'Found ${logs.length} calls. Latest: ${logs.first.name.isNotEmpty ? logs.first.name : logs.first.number} (${logs.first.type}).',
            );
      memory.addTurn(role: 'assistant', text: reply);
      return AgentRouteResponse(reply: reply);
    }

    if (_matchesAny(lower, ['answer call', 'কল ধরো', 'কল রিসিভ', 'कॉल उठाओ'])) {
      final res = await callSmsService.answerCall();
      final reply = res['ok'] == true
          ? s.pick(bn: 'কল রিসিভ করা হয়েছে।', hi: 'कॉल उठा लिया गया।', en: 'Call answered.')
          : s.pick(
              bn: 'কল রিসিভ করা যায়নি: ${res['reason'] ?? ''}',
              hi: 'कॉल नहीं उठ सका: ${res['reason'] ?? ''}',
              en: 'Could not answer call: ${res['reason'] ?? ''}',
            );
      memory.addTurn(role: 'assistant', text: reply);
      return AgentRouteResponse(reply: reply);
    }

    if (_matchesAny(lower, ['end call', 'cut call', 'কল কাটো', 'कॉल काटो'])) {
      final res = await callSmsService.endCall();
      final reply = res['ok'] == true
          ? s.pick(bn: 'কল কেটে দেওয়া হয়েছে।', hi: 'कॉल काट दिया गया।', en: 'Call ended.')
          : s.pick(
              bn: 'কল কাটা যায়নি: ${res['reason'] ?? ''}',
              hi: 'कॉल नहीं कट सका: ${res['reason'] ?? ''}',
              en: 'Could not end call: ${res['reason'] ?? ''}',
            );
      memory.addTurn(role: 'assistant', text: reply);
      return AgentRouteResponse(reply: reply);
    }

    if (_matchesAny(lower, ['call ', 'কল ', 'phone koro', 'কॉल', 'कॉल ', 'call koro'])) {
      final match = _phoneRegex.firstMatch(input);
      if (match != null) {
        final number = match.group(0)!.replaceAll(RegExp(r'\s+'), '');
        if (memory.isDuplicateAction(actionName: 'place_call', target: number)) {
          return _askDuplicate(
            s: s,
            actionName: 'place_call',
            target: number,
            description: s.duplicateActionPrompt,
            execute: () async {
              final res = await callSmsService.placeCall(number);
              memory.recordAction(actionName: 'place_call', target: number);
              return res['placed'] == true
                  ? s.pick(bn: '$number-এ কল করা হচ্ছে।', hi: '$number पर कॉल किया जा रहा है।', en: 'Calling $number.')
                  : s.pick(bn: 'ডায়ালার খোলা হয়েছে ($number)।', hi: 'डायलर खोला गया ($number)।', en: 'Opened dialer for $number.');
            },
          );
        }
        final res = await callSmsService.placeCall(number);
        memory.recordAction(actionName: 'place_call', target: number);
        final reply = res['placed'] == true
            ? s.pick(bn: '$number-এ কল করা হচ্ছে।', hi: '$number पर कॉल किया जा रहा है।', en: 'Calling $number.')
            : s.pick(bn: 'সরাসরি কল অনুমোদিত নয়, ডায়ালার খোলা হয়েছে ($number)।', hi: 'डायलर खोला गया ($number)।', en: 'Opened dialer for $number (check CALL_PHONE permission).');
        memory.addTurn(role: 'assistant', text: reply);
        return AgentRouteResponse(reply: reply);
      }
    }

    // 7. SMS read / send (ALWAYS confirm before sending!)
    if (_matchesAny(lower, ['sms', 'মেসেজ', 'এসএমএস', 'मैसेज', 'एसएमएस'])) {
      if (_matchesAny(lower, ['send', 'পাঠাও', 'pathao', 'भेजो', 'bhejo'])) {
        final phoneMatch = _phoneRegex.firstMatch(input);
        final number = phoneMatch?.group(0)?.replaceAll(RegExp(r'\s+'), '') ?? '';
        final parts = input.split(':');
        final body = parts.length > 1 ? parts.sublist(1).join(':').trim() : '';
        if (number.isEmpty || body.isEmpty) {
          return AgentRouteResponse(
            reply: s.pick(
              bn: 'SMS পাঠাতে লিখুন: "sms +919876543210: আপনার বার্তা"',
              hi: 'SMS भेजने के लिए लिखें: "sms +919876543210: आपका संदेश"',
              en: 'To send SMS, format as: "sms +919876543210: your message"',
            ),
          );
        }
        final isDup = memory.isDuplicateAction(actionName: 'send_sms', target: '$number|$body');
        final desc = isDup
            ? s.duplicateActionPrompt
            : s.pick(
                bn: '$number নম্বরে এই SMS পাঠাতে চান?\n"$body"',
                hi: 'क्या $number पर यह SMS भेजें?\n"$body"',
                en: 'Send this SMS to $number?\n"$body"',
              );
        return AgentRouteResponse(
          reply: desc,
          pendingConfirmation: PendingConfirmationAction(
            actionName: 'send_sms',
            target: '$number|$body',
            description: desc,
            isDuplicateWarning: isDup,
            execute: () async {
              final res = await callSmsService.sendSms(address: number, body: body);
              if (res['sent'] == true) {
                memory.recordAction(actionName: 'send_sms', target: '$number|$body');
                return s.pick(bn: 'SMS পাঠানো হয়েছে।', hi: 'SMS भेज दिया गया।', en: 'SMS sent.');
              }
              return s.pick(
                bn: 'SMS পাঠানো যায়নি: ${res['reason'] ?? ''}',
                hi: 'SMS नहीं भेजा जा सका: ${res['reason'] ?? ''}',
                en: 'SMS failed: ${res['reason'] ?? ''}',
              );
            },
          ),
        );
      }

      final smsList = await callSmsService.getTodaySms(limit: 10);
      final reply = smsList.isEmpty
          ? s.pick(
              bn: 'আজকের কোনো নিরাপদ SMS পাওয়া যায়নি (OTP/PIN মেসেজ স্বয়ংক্রিয়ভাবে বাদ দেওয়া হয়েছে)।',
              hi: 'आज का कोई सुरक्षित SMS नहीं मिला (OTP/PIN संदेश हटा दिए गए)।',
              en: 'No non-sensitive SMS found today (OTP/PIN messages are auto-dropped).',
            )
          : s.pick(
              bn: 'আজকের ${smsList.length}টি SMS আছে। সর্বশেষটি ${smsList.first.address} থেকে: "${_shortTitle(smsList.first.body)}"।',
              hi: 'आज के ${smsList.length} SMS हैं। आखिरी ${smsList.first.address} से: "${_shortTitle(smsList.first.body)}"।',
              en: 'You have ${smsList.length} SMS today. Latest from ${smsList.first.address}: "${_shortTitle(smsList.first.body)}".',
            );
      memory.addTurn(role: 'assistant', text: reply);
      return AgentRouteResponse(reply: reply);
    }

    // 8. Email inbox / 2+ year search (Send/Delete always confirmed via UI/method)
    if (_matchesAny(lower, ['email', 'mail', 'gmail', 'ইমেইল', 'মেল', 'ঈমেল', 'ईमेल', 'मेल'])) {
      try {
        DateTime? afterDate;
        DateTime? beforeDate;
        final dateMatches = _isoDateRegex.allMatches(input).toList();
        if (dateMatches.isNotEmpty) {
          afterDate = _parseDateMatch(dateMatches.first);
          if (dateMatches.length >= 2) {
            beforeDate = _parseDateMatch(dateMatches[1]);
          }
        } else if (_matchesAny(lower, ['2 year', 'two year', '২ বছর', '2 साल', '২ বছরের'])) {
          afterDate = DateTime.now().subtract(const Duration(days: 730));
        } else if (_matchesAny(lower, ['today', 'আজ', 'আজকের', 'आज', 'inbox', 'ইনবক্স'])) {
          final now = DateTime.now();
          afterDate = DateTime(now.year, now.month, now.day);
        }

        final emails = await emailService.searchEmails(
          afterDate: afterDate,
          beforeDate: beforeDate,
          maxResults: 10,
        );
        final dateLabel = afterDate != null ? DateFormat('yyyy/MM/dd').format(afterDate) : '';
        final reply = emails.isEmpty
            ? s.pick(
                bn: 'এই সময়ের কোনো ইমেইল পাওয়া যায়নি।',
                hi: 'इस अवधि में कोई ईमेल नहीं मिला।',
                en: 'No emails found for this query.',
              )
            : s.pick(
                bn: '${dateLabel.isNotEmpty ? "$dateLabel থেকে " : ""}${emails.length}টি ইমেইল পাওয়া গেছে। সর্বশেষ: "${emails.first.subject}" (${emails.first.from})।',
                hi: '${dateLabel.isNotEmpty ? "$dateLabel से " : ""}${emails.length} ईमेल मिले। सबसे नया: "${emails.first.subject}" (${emails.first.from})।',
                en: 'Found ${emails.length} emails${dateLabel.isNotEmpty ? " since $dateLabel" : ""}. Latest: "${emails.first.subject}" from ${emails.first.from}.',
              );
        memory.addTurn(role: 'assistant', text: reply);
        return AgentRouteResponse(reply: reply);
      } catch (e) {
        final reply = s.pick(
          bn: 'ইমেইল সিঙ্ক হয়নি—সেটিংস থেকে Gmail OAuth বা IMAP/App Password সেটআপ করুন।',
          hi: 'ईमेल कनेक्ट नहीं है—सेटिंग्स से Gmail OAuth या IMAP/App Password सेट करें।',
          en: 'Email not configured yet. Connect Gmail OAuth or IMAP/App Password in Settings.',
        );
        memory.addTurn(role: 'assistant', text: reply);
        return AgentRouteResponse(reply: reply);
      }
    }

    // 9. Open conversation ("adda") via optional user Cloud LLM, else local fallback
    final effectiveTier = tierManager.profile.effectiveTier;
    try {
      final aiReply = await cloudLlm.generateReply(
        prompt: input,
        language: language,
        recentTurns: memory.turns,
        effectiveTier: effectiveTier,
      );
      if (aiReply.isNotEmpty && !BankingBlocker.containsSensitiveText(aiReply).sensitive) {
        memory.addTurn(role: 'assistant', text: aiReply);
        return AgentRouteResponse(reply: aiReply);
      }
    } catch (_) {
      // Gracefully fall back offline when no API key or network error.
    }

    final fallback = await localFallback.generateReply(
      prompt: input,
      language: language,
      recentTurns: memory.turns,
      effectiveTier: effectiveTier,
    );
    memory.addTurn(role: 'assistant', text: fallback);
    return AgentRouteResponse(reply: fallback);
  }

  AgentRouteResponse _askDuplicate({
    required AppStrings s,
    required String actionName,
    required String target,
    required String description,
    required Future<String> Function() execute,
  }) {
    return AgentRouteResponse(
      reply: description,
      pendingConfirmation: PendingConfirmationAction(
        actionName: actionName,
        target: target,
        description: description,
        isDuplicateWarning: true,
        execute: execute,
      ),
    );
  }

  String? _tryCasualGreeting(String lower, AppStrings s) {
    if (_matchesAny(lower, [
      'hello',
      'hi',
      'hey',
      'হ্যালো',
      'নমস্কার',
      'আসসালামু',
      'কেমন আছো',
      'kemon acho',
      'नमस्ते',
      'हेलो',
      'कैसे हो',
      'kaise ho',
      'adda',
      'আড্ডা',
    ])) {
      return s.pick(
        bn: 'হ্যালো! আমি ভালো আছি। বলুন—কল, SMS, নোটস, ইমেইল, গান চালাবো নাকি একটু আড্ডা দেবো?',
        hi: 'नमस्ते! मैं ठीक हूँ। बताइए—कॉल, SMS, नोट्स, ईमेल, गाना चलाऊँ या थोड़ी बातचीत करें?',
        en: 'Hi! I am doing great. Want to make a call, check SMS/email, add a note, play music, or just chat?',
      );
    }
    return null;
  }

  String? _parseMediaAction(String lower) {
    if (_matchesAny(lower, ['now playing', 'কি বাজছে', 'কোন গান', 'कौन सा गाना', 'क्या चल रहा'])) {
      return 'now_playing';
    }
    if (_matchesAny(lower, ['next song', 'next track', 'পরের গান', 'अगला गाना', 'skip song'])) {
      return 'next';
    }
    if (_matchesAny(lower, ['previous song', 'prev song', 'আগের গান', 'पिछला गाना'])) {
      return 'previous';
    }
    if (_matchesAny(lower, ['pause music', 'pause song', 'গান থামাও', 'পজ', 'गाना रोको', 'music stop', 'গান বন্ধ'])) {
      return 'pause';
    }
    if (_matchesAny(lower, ['play music', 'play song', 'গান চালাও', 'মিউজিক চালাও', 'गाना चलाओ', 'म्यूजिक चलाओ'])) {
      return 'play';
    }
    return null;
  }

  bool _isBankingIntent(String lower) {
    return _matchesAny(lower, [
      'phonepe',
      'paytm',
      'gpay',
      'google pay',
      'bhim',
      'upi transfer',
      'send money',
      'টাকা পাঠাও',
      'पैसे भेजो',
      'yono',
      'hdfc bank',
      'icici bank',
      'axis bank',
      'kotak bank',
      'amazon pay',
      'cred pay',
    ]);
  }

  bool _matchesAny(String haystack, List<String> needles) {
    return needles.any(haystack.contains);
  }

  String _shortTitle(String text) {
    final clean = text.trim();
    if (clean.length <= 36) return clean;
    return '${clean.substring(0, 36)}...';
  }

  DateTime? _parseDateMatch(RegExpMatch match) {
    final y = int.tryParse(match.group(1) ?? '');
    final m = int.tryParse(match.group(2) ?? '');
    final d = int.tryParse(match.group(3) ?? '');
    if (y == null || m == null || d == null) return null;
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    return DateTime(y, m, d);
  }
}
