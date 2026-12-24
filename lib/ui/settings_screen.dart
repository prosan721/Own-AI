import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/app_controller.dart';
import '../core/native_bridge.dart';
import '../l10n/app_strings.dart';
import '../tools/email_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _wakePhraseCtrl = TextEditingController();
  final TextEditingController _imapEmailCtrl = TextEditingController();
  final TextEditingController _imapPassCtrl = TextEditingController();
  final TextEditingController _imapHostCtrl = TextEditingController(text: 'imap.gmail.com');
  final TextEditingController _smtpHostCtrl = TextEditingController(text: 'smtp.gmail.com');
  final TextEditingController _llmKeyCtrl = TextEditingController();
  final TextEditingController _llmEndpointCtrl = TextEditingController();
  final TextEditingController _llmModelCtrl = TextEditingController();
  final TextEditingController _localGgufCtrl = TextEditingController();
  String _llmMode = 'auto';

  @override
  void initState() {
    super.initState();
    _loadConfigs();
  }

  Future<void> _loadConfigs() async {
    _wakePhraseCtrl.text = widget.controller.wakePhrase;
    try {
      final imap = await widget.controller.emailService.loadImapConfig();
      if (imap != null) {
        _imapEmailCtrl.text = imap.email;
        _imapHostCtrl.text = imap.imapHost;
        _smtpHostCtrl.text = imap.smtpHost;
        // Never prefill password into plaintext field for hygiene.
      }
      final llm = await widget.controller.llmConfigStore.loadConfig();
      if (mounted) {
        setState(() {
          _llmEndpointCtrl.text = llm['endpoint'] ?? '';
          _llmModelCtrl.text = llm['model'] ?? '';
          _localGgufCtrl.text = llm['localModelPath'] ?? '';
          _llmMode = llm['mode'] ?? 'auto';
        });
      }
    } catch (_) {
      // Secure storage unavailable in some headless test environments.
    }
  }

  @override
  void dispose() {
    _wakePhraseCtrl.dispose();
    _imapEmailCtrl.dispose();
    _imapPassCtrl.dispose();
    _imapHostCtrl.dispose();
    _smtpHostCtrl.dispose();
    _llmKeyCtrl.dispose();
    _llmEndpointCtrl.dispose();
    _llmModelCtrl.dispose();
    _localGgufCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _showRestrictedGuide() async {
    final s = widget.controller.strings;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.restrictedSettingsBtn),
        content: Text(s.restrictedSettingsSteps),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              NativeBridge.openAppSettings();
            },
            child: Text(s.pick(bn: 'App Info খুলুন', hi: 'App Info खोलें', en: 'Open App Info')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.strings;
    final theme = Theme.of(context);
    final profile = c.tierManager.profile;
    final status = c.serviceStatus;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Language Selector (BN / HI / EN)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.languageSetting, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                SegmentedButton<AppLanguage>(
                  segments: AppLanguage.values
                      .map(
                        (lang) => ButtonSegment<AppLanguage>(
                          value: lang,
                          label: Text(lang.displayName),
                        ),
                      )
                      .toList(),
                  selected: {c.language},
                  onSelectionChanged: (sel) => c.setLanguage(sel.first),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Wake Word & Android Permissions Guidance
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.screenOffServiceTitle,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'Engine: ${status['wakeEngineName'] ?? 'BuildSafeStandbyEngine'}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _wakePhraseCtrl,
                        decoration: InputDecoration(
                          labelText: s.pick(bn: 'Wake Phrase', hi: 'Wake Phrase', en: 'Wake Phrase'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () async {
                        await c.setWakePhrase(_wakePhraseCtrl.text);
                        _toast('Saved: ${_wakePhraseCtrl.text.trim()}');
                      },
                      child: Text(s.save),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => NativeBridge.requestBatteryOptimizationExemption(),
                      icon: const Icon(Icons.battery_saver),
                      label: Text(s.batteryOptBtn),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showRestrictedGuide,
                      icon: const Icon(Icons.admin_panel_settings_outlined),
                      label: Text(s.restrictedSettingsBtn),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => NativeBridge.openNotificationListenerSettings(),
                      icon: const Icon(Icons.music_note_outlined),
                      label: Text(s.openNotifListenerBtn),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => NativeBridge.openAccessibilitySettings(),
                      icon: const Icon(Icons.accessibility_new),
                      label: Text(s.openAccessibilityBtn),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await [
                          Permission.microphone,
                          Permission.notification,
                          Permission.sms,
                          Permission.phone,
                          Permission.contacts,
                        ].request();
                        await c.refreshStatus();
                        _toast(s.pick(
                          bn: 'পারমিশন স্ট্যাটাস আপডেট হয়েছে।',
                          hi: 'अनुमति स्थिति अपडेट हुई।',
                          en: 'Permission status refreshed.',
                        ));
                      },
                      icon: const Icon(Icons.security),
                      label: Text(s.pick(
                        bn: 'SMS/Call/Mic পারমিশন চান',
                        hi: 'SMS/Call/Mic अनुमति माँगें',
                        en: 'Request SMS/Call/Mic Permissions',
                      )),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Device Tier Info Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Adaptive Device Tier',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text('Tier: ${profile.effectiveTier.label} • ${profile.effectiveTier.strategySummary}'),
                Text(
                  'RAM: ${profile.totalRamMb} MB • CPU: ${profile.cpuCores} cores • ABI: ${profile.primaryAbi} • Thermal: ${profile.thermalLabel}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Direct Email Setup (Gmail REST OAuth2 OR IMAP/SMTP)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.emailConfigTitle, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                SegmentedButton<EmailProviderMode>(
                  segments: const [
                    ButtonSegment(value: EmailProviderMode.gmailApi, label: Text('Gmail OAuth2')),
                    ButtonSegment(value: EmailProviderMode.imapSmtp, label: Text('IMAP / SMTP')),
                  ],
                  selected: {c.emailService.activeMode},
                  onSelectionChanged: (sel) async {
                    await c.emailService.setMode(sel.first);
                    setState(() {});
                  },
                ),
                const SizedBox(height: 10),
                if (c.emailService.activeMode == EmailProviderMode.gmailApi) ...[
                  Text(
                    s.pick(
                      bn: 'কোনো সার্ভার ছাড়াই সরাসরি ফোন থেকে Gmail REST API (২+ বছর ডেট সার্চ সহ)। Google Cloud Android OAuth Client ID (SHA-1) প্রোজেক্টে যোগ থাকতে হবে।',
                      hi: 'बिना सर्वर के सीधे फोन से Gmail REST API (2+ साल की खोज)। Google Cloud Android OAuth Client ID (SHA-1) आवश्यक है।',
                      en: 'Direct on-device Gmail REST API (2+ year search). Requires Android OAuth Client ID (SHA-1) in Google Cloud.',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () async {
                          try {
                            final acc = await c.emailService.signInGmail();
                            _toast('Connected: ${acc.email}');
                          } catch (e) {
                            _toast('Gmail sign-in error: $e');
                          }
                        },
                        icon: const Icon(Icons.login),
                        label: const Text('Google Sign-In'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await c.emailService.signOutGmail();
                          _toast('Signed out');
                        },
                        icon: const Icon(Icons.logout),
                        label: const Text('Sign Out'),
                      ),
                    ],
                  ),
                ] else ...[
                  TextField(
                    controller: _imapEmailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _imapPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'App Password (stored in Secure Storage)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _imapHostCtrl,
                          decoration: const InputDecoration(
                            labelText: 'IMAP Host',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _smtpHostCtrl,
                          decoration: const InputDecoration(
                            labelText: 'SMTP Host',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () async {
                      if (_imapEmailCtrl.text.trim().isEmpty || _imapPassCtrl.text.isEmpty) {
                        _toast('Email and App Password required.');
                        return;
                      }
                      await c.emailService.saveImapConfig(
                        ImapConfig(
                          email: _imapEmailCtrl.text.trim(),
                          appPassword: _imapPassCtrl.text,
                          imapHost: _imapHostCtrl.text.trim(),
                          smtpHost: _smtpHostCtrl.text.trim(),
                        ),
                      );
                      _imapPassCtrl.clear();
                      _toast('IMAP/SMTP credentials saved securely.');
                    },
                    child: Text(s.save),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Optional User-Supplied Cloud LLM API Key + Local GGUF Path
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.llmConfigTitle, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(
                  s.pick(
                    bn: 'API কী শুধু flutter_secure_storage-এ সেভ হয়। কোনো কী না দিলেও সব লোকাল কমান্ড কাজ করবে।',
                    hi: 'API कुंजी केवल flutter_secure_storage में सेव होती है। बिना कुंजी के भी लोकल कमांड चलेंगे।',
                    en: 'API keys are stored only in flutter_secure_storage. Local commands work without any key.',
                  ),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _llmMode,
                  decoration: const InputDecoration(
                    labelText: 'Provider Mode',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'auto', child: Text('Auto (Gemini default)')),
                    DropdownMenuItem(value: 'gemini', child: Text('Gemini REST API')),
                    DropdownMenuItem(value: 'openai', child: Text('OpenAI-Compatible')),
                  ],
                  onChanged: (v) => setState(() => _llmMode = v ?? 'auto'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _llmKeyCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API Key (leave blank to keep unchanged)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _llmModelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Model (e.g. gemini-2.5-flash / gpt-4o-mini)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _llmEndpointCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Custom OpenAI-compatible Endpoint (optional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _localGgufCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Local GGUF Model Path (Mid/High slot hook)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () async {
                        final existing = await c.llmConfigStore.loadConfig();
                        await c.llmConfigStore.saveConfig(
                          apiKey: _llmKeyCtrl.text.isNotEmpty ? _llmKeyCtrl.text : (existing['apiKey'] ?? ''),
                          endpoint: _llmEndpointCtrl.text,
                          model: _llmModelCtrl.text,
                          mode: _llmMode,
                          localModelPath: _localGgufCtrl.text,
                        );
                        _llmKeyCtrl.clear();
                        _toast('LLM settings saved securely.');
                      },
                      child: Text(s.save),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        await c.llmConfigStore.clearApiKey();
                        _toast('API key cleared.');
                      },
                      child: const Text('Clear API Key'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
