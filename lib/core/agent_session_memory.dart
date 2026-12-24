/// Single conversation turn kept strictly in volatile RAM.
class ConversationTurn {
  const ConversationTurn({
    required this.role,
    required this.text,
    required this.timestamp,
  });

  final String role; // 'user' | 'assistant'
  final String text;
  final DateTime timestamp;
}

/// Short in-RAM record of a recently executed action for duplicate guarding.
class RecentActionRecord {
  const RecentActionRecord({
    required this.actionName,
    required this.target,
    required this.timestamp,
  });

  final String actionName;
  final String target;
  final DateTime timestamp;
}

/// Ephemeral RAM-only session memory + duplicate/repeat action guard.
///
/// Design invariant: Never writes chat transcripts or action history to SQLite,
/// SharedPreferences, files, or cloud storage. Wiped cleanly on reset, app
/// termination, or BatteryGuard kill-switch shutdown.
class AgentSessionMemory {
  AgentSessionMemory({
    this.maxTurns = 12,
    this.duplicateWindow = const Duration(minutes: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final int maxTurns;
  final Duration duplicateWindow;
  final DateTime Function() _clock;

  final List<ConversationTurn> _turns = [];
  final List<RecentActionRecord> _recentActions = [];

  List<ConversationTurn> get turns => List.unmodifiable(_turns);

  int get turnCount => _turns.length;

  void addTurn({required String role, required String text}) {
    final clean = text.trim();
    if (clean.isEmpty) return;

    _turns.add(
      ConversationTurn(role: role, text: clean, timestamp: _clock()),
    );
    while (_turns.length > maxTurns) {
      _turns.removeAt(0);
    }
  }

  /// Records an executed action (`actionName + normalized target + timestamp`).
  void recordAction({required String actionName, required String target}) {
    final now = _clock();
    _pruneExpiredActions(now);
    _recentActions.add(
      RecentActionRecord(
        actionName: _normalize(actionName),
        target: _normalize(target),
        timestamp: now,
      ),
    );
  }

  /// Returns `true` if the exact same action+target ran within [duplicateWindow].
  bool isDuplicateAction({
    required String actionName,
    required String target,
  }) {
    final now = _clock();
    _pruneExpiredActions(now);
    final normAction = _normalize(actionName);
    final normTarget = _normalize(target);
    return _recentActions.any(
      (record) =>
          record.actionName == normAction && record.target == normTarget,
    );
  }

  /// Returns the most recent matching action timestamp if duplicate.
  DateTime? lastExecutionTime({
    required String actionName,
    required String target,
  }) {
    final now = _clock();
    _pruneExpiredActions(now);
    final normAction = _normalize(actionName);
    final normTarget = _normalize(target);
    for (var i = _recentActions.length - 1; i >= 0; i--) {
      final record = _recentActions[i];
      if (record.actionName == normAction && record.target == normTarget) {
        return record.timestamp;
      }
    }
    return null;
  }

  /// Wipes ALL volatile session conversation turns and duplicate-action records.
  void wipeAll() {
    _turns.clear();
    _recentActions.clear();
  }

  void _pruneExpiredActions(DateTime now) {
    _recentActions.removeWhere(
      (record) => now.difference(record.timestamp) >= duplicateWindow,
    );
  }

  String _normalize(String value) => value.trim().toLowerCase();
}
