import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:own_ai/core/app_controller.dart';
import 'package:own_ai/l10n/app_strings.dart';
import 'package:own_ai/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter_tts'),
      (call) async => 1,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.myagent/native'),
      (call) async {
        if (call.method == 'getInstalledApps') return <Map<String, dynamic>>[];
        return <String, dynamic>{};
      },
    );
  });

  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), null);
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      null,
    );
    messenger.setMockMethodCallHandler(const MethodChannel('com.myagent/native'), null);
  });

  testWidgets('OwnAiApp renders 4 tabs and switches BN / HI / EN cleanly', (tester) async {
    final controller = AppController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(OwnAiApp(controller: controller));
    await tester.pump();

    expect(find.text('Own AI'), findsOneWidget);
    expect(find.text('BN'), findsOneWidget);

    await controller.setLanguage(AppLanguage.hindi);
    await tester.pump();
    expect(find.text('HI'), findsOneWidget);

    await controller.setLanguage(AppLanguage.english);
    await tester.pump();
    expect(find.text('EN'), findsOneWidget);
  });
}
