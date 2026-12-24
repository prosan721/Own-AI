import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../security/app_allowlist_manager.dart';
import '../tools/call_sms_service.dart';
import '../tools/email_service.dart';
import '../tools/media_control_service.dart';
import '../tools/notes_service.dart';
import 'agent_brain_router.dart';
import 'agent_session_memory.dart';
import 'battery_guard_model.dart';
import 'device_tier_manager.dart';
import 'llm_provider.dart';
import 'native_bridge.dart';
import 'voice_service.dart';

/// Central in-memory application controller coordinating UI, tools,
/// native bridge events, RAM-only session memory, and BatteryGuard safety.
class AppController extends ChangeNotifier {
  AppController() {
    allowlistManager = AppAllowlistManager();
    memory = AgentSessionMemory(maxTurns: 12);
    tierManager = DeviceTierManager();
    notesService = NotesService();
    callSmsService = CallSmsService();
    mediaService = MediaControlService(allowlistManager);
    emailService = EmailService();
    llmConfigStore = LlmConfigStore();
    cloudLlm = UserCloudLlmProvider(configStore: llmConfigStore);
    voiceService = VoiceService();
    router = AgentBrainRouter(
      memory: memory,
      tierManager: tierManager,
      notesService: notesService,
      callSmsService: callSmsService,
      mediaService: mediaService,
      emailService: emailService,
      cloudLlm: cloudLlm,
    );
  }

  static const _prefLanguage = 'own_ai_ui_language';
  static const _prefWakePhrase = 'own_ai_wake_phrase';

  late final AppAllowlistManager allowlistManager;
  late final AgentSessionMemory memory;
  late final DeviceTierManager tierManager;
  late final NotesService notesService;
  late final CallSmsService callSmsService;
  late final MediaControlService mediaService;
  late final EmailService emailService;
  late final LlmConfigStore llmConfigStore;
  late final UserCloudLlmProvider cloudLlm;
  late final VoiceService voiceService;
  late final AgentBrainRouter router;

  AppLanguage language = AppLanguage.bengali;
  String wakePhrase = 'Own AI';
  bool serviceRunning = false;
  bool isProcessing = false;
  bool isListening = false;
  String liveTranscript = '';
  Map<String, dynamic> serviceStatus = const {};
  BatteryGuardSnapshot batterySnapshot = BatteryGuardSnapshot.empty();
  List<LocalNote> notes = [];
  List<InstalledAppInfo> installedApps = [];
  PendingConfirmationAction? pendingConfirmation;
  String? lastAlert;

  StreamSubscription<Map<String, dynamic>>? _eventSub;

  AppStrings get strings => AppStrings(language);

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    language = AppLanguage.fromCode(prefs.getString(_prefLanguage));
    wakePhrase = prefs.getString(_prefWakePhrase) ?? 'Own AI';

    await Future.wait([
      allowlistManager.loadAndSync(),
      tierManager.detect(),
      emailService.loadPreferences(),
      refreshStatus(),
      refreshNotes(),
    ]);

    _eventSub?.cancel();
    _eventSub = NativeBridge.events.listen(_onNativeEvent);
    notifyListeners();
  }

  void _onNativeEvent(Map<String, dynamic> event) {
    final type = event['type']?.toString();
    switch (type) {
      case 'wake_word_detected':
        startVoiceCommand();
        break;
      case 'battery_kill_switch':
        // Mandatory safety action: wipe volatile RAM memory immediately.
        memory.wipeAll();
        pendingConfirmation = null;
        serviceRunning = false;
        lastAlert = strings.batteryKillBannerBody;
        refreshStatus();
        break;
      case 'service_state_changed':
        serviceRunning = event['running'] == true;
        refreshStatus();
        break;
      case 'thermal_state_changed':
        final status = (event['thermalStatus'] as num?)?.toInt() ?? 0;
        final label = (event['thermalLabel'] ?? 'unknown').toString();
        tierManager.updateThermalState(thermalStatus: status, label: label);
        notifyListeners();
        break;
    }
  }

  Future<void> setLanguage(AppLanguage newLang) async {
    language = newLang;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefLanguage, newLang.code);
    await voiceService.configureTts(newLang);
    notifyListeners();
  }

  Future<void> setWakePhrase(String phrase) async {
    final clean = phrase.trim();
    if (clean.isEmpty) return;
    wakePhrase = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefWakePhrase, clean);
    notifyListeners();
  }

  Future<void> refreshStatus() async {
    final statusMap = await NativeBridge.getServiceStatus();
    final battMap = await NativeBridge.getBatteryGuardStatus();
    serviceStatus = statusMap;
    serviceRunning = statusMap['running'] == true;
    if (battMap.isNotEmpty && !battMap.containsKey('error')) {
      batterySnapshot = BatteryGuardSnapshot.fromMap(battMap);
      if (batterySnapshot.isKilled) {
        memory.wipeAll();
        serviceRunning = false;
      }
    }
    notifyListeners();
  }

  Future<void> toggleWakeService(bool enable) async {
    if (enable) {
      await Permission.microphone.request();
      await Permission.notification.request();
      final res = await NativeBridge.startWakeService(
        language: language.sttLocale,
        wakePhrase: wakePhrase,
      );
      if (res['reason'] == 'BATTERY_GUARD_KILLED') {
        lastAlert = strings.batteryKillBannerBody;
      }
    } else {
      await NativeBridge.stopWakeService();
    }
    await refreshStatus();
  }

  Future<void> manualRestartAfterKillSwitch() async {
    await NativeBridge.resetBatteryGuardAfterManualRestart();
    lastAlert = null;
    await toggleWakeService(true);
  }

  Future<void> startVoiceCommand() async {
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) {
      lastAlert = strings.pick(
        bn: 'ভয়েস কমান্ডের জন্য মাইক্রোফোন পারমিশন দিন।',
        hi: 'वॉइस कमांड के लिए माइक्रोफोन अनुमति दें।',
        en: 'Please grant microphone permission for voice commands.',
      );
      notifyListeners();
      return;
    }

    isListening = true;
    liveTranscript = '';
    notifyListeners();

    await voiceService.startListening(
      language: language,
      onResult: (words, isFinal) async {
        liveTranscript = words;
        notifyListeners();
        if (isFinal && words.trim().isNotEmpty) {
          isListening = false;
          await submitCommand(words);
        }
      },
    );
  }

  Future<void> stopVoiceCommand() async {
    await voiceService.stopListening();
    isListening = false;
    notifyListeners();
  }

  Future<void> submitCommand(String text) async {
    isProcessing = true;
    lastAlert = null;
    notifyListeners();

    final response = await router.handleInput(text, language: language);
    pendingConfirmation = response.pendingConfirmation;
    if (response.wasSensitiveDropped) {
      lastAlert = response.reply;
    } else {
      await voiceService.speak(response.reply, language: language);
    }

    // Refresh local notes if a note command ran.
    await refreshNotes();
    isProcessing = false;
    liveTranscript = '';
    notifyListeners();
  }

  Future<void> confirmPendingAction() async {
    final action = pendingConfirmation;
    if (action == null) return;
    pendingConfirmation = null;
    isProcessing = true;
    notifyListeners();

    final resultMsg = await action.execute();
    memory.addTurn(role: 'assistant', text: resultMsg);
    await voiceService.speak(resultMsg, language: language);
    await refreshNotes();
    isProcessing = false;
    notifyListeners();
  }

  void cancelPendingAction() {
    pendingConfirmation = null;
    final msg = strings.pick(
      bn: 'কাজটি বাতিল করা হয়েছে।',
      hi: 'काम रद्द कर दिया गया।',
      en: 'Action cancelled.',
    );
    memory.addTurn(role: 'assistant', text: msg);
    notifyListeners();
  }

  void wipeSessionMemory() {
    memory.wipeAll();
    pendingConfirmation = null;
    lastAlert = null;
    notifyListeners();
  }

  Future<void> refreshNotes({String? query}) async {
    notes = await notesService.listNotes(query: query);
    notifyListeners();
  }

  Future<void> loadInstalledApps() async {
    installedApps = await NativeBridge.getInstalledApps();
    notifyListeners();
  }

  Future<bool> setAppAllowed(InstalledAppInfo app, bool allow) async {
    if (allow) {
      final ok = await allowlistManager.allowApp(
        app.packageName,
        appLabel: app.appName,
      );
      notifyListeners();
      return ok;
    }
    await allowlistManager.removeApp(app.packageName);
    notifyListeners();
    return true;
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    memory.wipeAll(); // Wipe volatile RAM memory on teardown.
    voiceService.stopSpeaking();
    voiceService.stopListening();
    notesService.close();
    super.dispose();
  }
}
