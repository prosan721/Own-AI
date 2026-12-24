import 'package:flutter_test/flutter_test.dart';
import 'package:own_ai/core/agent_session_memory.dart';

void main() {
  group('AgentSessionMemory RAM-only & cap', () {
    test('caps turns to maxTurns (12) keeping most recent turns', () {
      final memory = AgentSessionMemory(maxTurns: 12);
      for (var i = 1; i <= 16; i++) {
        memory.addTurn(role: 'user', text: 'Turn $i');
      }
      expect(memory.turnCount, 12);
      expect(memory.turns.first.text, 'Turn 5');
      expect(memory.turns.last.text, 'Turn 16');
    });

    test('ignores blank messages and wipes all RAM state cleanly', () {
      final memory = AgentSessionMemory();
      memory.addTurn(role: 'user', text: '   ');
      memory.addTurn(role: 'user', text: 'Hello Own AI');
      memory.recordAction(actionName: 'call', target: '+919876543210');

      expect(memory.turnCount, 1);
      expect(memory.isDuplicateAction(actionName: 'call', target: '+919876543210'), isTrue);

      memory.wipeAll();

      expect(memory.turnCount, 0);
      expect(memory.isDuplicateAction(actionName: 'call', target: '+919876543210'), isFalse);
    });
  });

  group('AgentSessionMemory duplicate action guard', () {
    test('flags repeat action inside 10-minute window and expires afterwards', () {
      var now = DateTime(2026, 12, 24, 10, 0);
      final memory = AgentSessionMemory(
        duplicateWindow: const Duration(minutes: 10),
        clock: () => now,
      );

      memory.recordAction(actionName: 'send_sms', target: ' +919999999999 ');

      now = now.add(const Duration(minutes: 5));
      expect(
        memory.isDuplicateAction(actionName: 'SEND_SMS', target: '+919999999999'),
        isTrue,
      );
      expect(
        memory.isDuplicateAction(actionName: 'send_sms', target: '+918888888888'),
        isFalse,
      );
      expect(
        memory.isDuplicateAction(actionName: 'place_call', target: '+919999999999'),
        isFalse,
      );

      now = now.add(const Duration(minutes: 6)); // Total 11 minutes
      expect(
        memory.isDuplicateAction(actionName: 'send_sms', target: '+919999999999'),
        isFalse,
      );
    });
  });
}
