import 'package:material_ui/material_ui.dart';

import '../core/app_controller.dart';
import '../core/device_tier_manager.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _inputController = TextEditingController();

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _sendText() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    _inputController.clear();
    await widget.controller.submitCommand(text);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.strings;
    final theme = Theme.of(context);
    final batt = c.batterySnapshot;
    final profile = c.tierManager.profile;
    final battRatio = (batt.rollingDropPercent / batt.thresholdPercent).clamp(0.0, 1.0);

    final quickChips = [
      s.pick(bn: 'আজকের ইমেইল', hi: 'आज का ईमेल', en: 'Today email'),
      s.pick(bn: 'আজকের SMS', hi: 'आज के SMS', en: 'Today SMS'),
      s.pick(bn: 'মিসড কল', hi: 'मिस कॉल', en: 'Missed calls'),
      s.pick(bn: 'নোট দেখাও', hi: 'नोट दिखाओ', en: 'Show notes'),
      s.pick(bn: 'গান চালাও', hi: 'गाना चलाओ', en: 'Play music'),
      s.pick(bn: 'YouTube Bengali song', hi: 'YouTube Hindi song', en: 'YouTube relaxing music'),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        if (batt.isKilled) ...[
          Card(
            color: theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.battery_alert, color: theme.colorScheme.onErrorContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.batteryKillBannerTitle,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.onErrorContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.batteryKillBannerBody,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: c.manualRestartAfterKillSwitch,
                    icon: const Icon(Icons.restart_alt),
                    label: Text(s.manualRestartBtn),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (c.lastAlert != null) ...[
          Card(
            color: theme.colorScheme.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.shield_outlined, color: theme.colorScheme.onTertiaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      c.lastAlert!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Service & Battery Safety Status Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    s.screenOffServiceTitle,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Wake: "${c.wakePhrase}" • ${c.serviceRunning ? "ON" : "OFF"}',
                    style: theme.textTheme.bodySmall,
                  ),
                  value: c.serviceRunning,
                  onChanged: batt.isKilled ? null : (val) => c.toggleWakeService(val),
                ),
                Text(
                  s.screenOffLimitNote,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Divider(height: 20),
                Row(
                  children: [
                    const Icon(Icons.battery_charging_full, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Battery Guard (24h): ${batt.rollingDropPercent}% / ${batt.thresholdPercent}%'
                        '${batt.currentBatteryPercent >= 0 ? " • Now ${batt.currentBatteryPercent}%" : ""}',
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: battRatio,
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(4),
                  color: battRatio >= 0.75 ? theme.colorScheme.error : theme.colorScheme.primary,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Chip(
                      avatar: Icon(
                        profile.effectiveTier == DeviceTier.high
                            ? Icons.rocket_launch
                            : profile.effectiveTier == DeviceTier.mid
                                ? Icons.memory
                                : Icons.eco,
                        size: 16,
                      ),
                      label: Text('${profile.effectiveTier.label} (${profile.totalRamMb} MB)'),
                      visualDensity: VisualDensity.compact,
                    ),
                    if (profile.isDowngraded)
                      Chip(
                        avatar: const Icon(Icons.thermostat, size: 16),
                        label: Text(profile.downgradeReason ?? 'Downgraded'),
                        visualDensity: VisualDensity.compact,
                      ),
                    Chip(
                      avatar: const Icon(Icons.security, size: 16),
                      label: const Text('Banking Guard: ON'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Confirmation card (Duplicate Guard / Send SMS / Delete)
        if (c.pendingConfirmation != null) ...[
          Card(
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded),
                      const SizedBox(width: 8),
                      Text(
                        s.confirmTitle,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(c.pendingConfirmation!.description),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: c.confirmPendingAction,
                        icon: const Icon(Icons.check),
                        label: Text(s.confirmYes),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: c.cancelPendingAction,
                        icon: const Icon(Icons.close),
                        label: Text(s.confirmNo),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Quick Action Chips
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: quickChips.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, idx) => ActionChip(
              label: Text(quickChips[idx]),
              onPressed: () => c.submitCommand(quickChips[idx]),
            ),
          ),
        ),

        const SizedBox(height: 12),

        // RAM-only session header
        Row(
          children: [
            const Icon(Icons.memory, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${s.ramMemoryBadge} (${c.memory.turnCount}/${c.memory.maxTurns})',
                style: theme.textTheme.labelMedium,
              ),
            ),
            TextButton.icon(
              onPressed: c.memory.turnCount == 0 ? null : c.wipeSessionMemory,
              icon: const Icon(Icons.cleaning_services_outlined, size: 16),
              label: Text(s.resetSession),
            ),
          ],
        ),

        // Conversation Feed (volatile RAM only)
        Container(
          constraints: const BoxConstraints(minHeight: 160, maxHeight: 280),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: c.memory.turns.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      s.pick(
                        bn: 'ভয়েস বা টেক্সটে বলুন—যেমন "আজকের ইমেইল দেখাও", "নোট লিখো বাজার", বা "হ্যালো, কেমন আছো?"',
                        hi: 'बोलें या लिखें—जैसे "आज का ईमेल दिखाओ", "नोट लिखो बाज़ार", या "नमस्ते, कैसे हो?"',
                        en: 'Speak or type—e.g. "Today email", "Note buy groceries", or "Hello, how are you?"',
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: c.memory.turns.length,
                  itemBuilder: (_, idx) {
                    final turn = c.memory.turns[idx];
                    final isUser = turn.role == 'user';
                    return Align(
                      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: isUser
                              ? theme.colorScheme.primaryContainer
                              : theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          turn.text,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: isUser
                                ? theme.colorScheme.onPrimaryContainer
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),

        if (c.isListening && c.liveTranscript.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            '🎙️ ${c.liveTranscript}',
            style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic),
          ),
        ],

        const SizedBox(height: 12),

        // Voice Mic + Text Input
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendText(),
                decoration: InputDecoration(
                  hintText: s.typeCommandHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              onPressed: c.isProcessing ? null : _sendText,
              icon: const Icon(Icons.send),
              tooltip: s.send,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Center(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(220, 52),
              backgroundColor: c.isListening ? theme.colorScheme.error : theme.colorScheme.primary,
            ),
            onPressed: c.isProcessing
                ? null
                : (c.isListening ? c.stopVoiceCommand : c.startVoiceCommand),
            icon: Icon(c.isListening ? Icons.stop : Icons.mic),
            label: Text(c.isListening ? s.stopListening : s.startListening),
          ),
        ),
      ],
    );
  }
}
