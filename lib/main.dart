import 'package:material_ui/material_ui.dart';

import 'core/app_controller.dart';
import 'ui/allowlist_screen.dart';
import 'ui/home_screen.dart';
import 'ui/notes_screen.dart';
import 'ui/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OwnAiApp());
}

class OwnAiApp extends StatefulWidget {
  const OwnAiApp({super.key, this.controller});

  final AppController? controller;

  @override
  State<OwnAiApp> createState() => _OwnAiAppState();
}

class _OwnAiAppState extends State<OwnAiApp> with WidgetsBindingObserver {
  late final AppController _controller;
  late final bool _ownsController;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? AppController();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_onStateChanged);
    if (_ownsController) {
      _controller.initialize();
    }
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      // Ephemeral memory rule: wipe RAM conversation memory on termination.
      _controller.memory.wipeAll();
    } else if (state == AppLifecycleState.resumed) {
      _controller.refreshStatus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onStateChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _controller.strings;

    final pages = [
      HomeScreen(controller: _controller),
      NotesScreen(controller: _controller),
      AllowlistScreen(controller: _controller),
      SettingsScreen(controller: _controller),
    ];

    return MaterialApp(
      title: s.appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F766E),
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF14B8A6),
          brightness: Brightness.dark,
        ),
      ),
      home: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.appTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(
                s.appSubtitle,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.normal),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Chip(
                  label: Text(
                    _controller.language.code.toUpperCase(),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          ],
        ),
        body: IndexedStack(
          index: _selectedIndex,
          children: pages,
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedIndex,
          onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.mic_none),
              selectedIcon: const Icon(Icons.mic),
              label: s.navHome,
            ),
            NavigationDestination(
              icon: const Icon(Icons.note_outlined),
              selectedIcon: const Icon(Icons.note),
              label: s.navNotes,
            ),
            NavigationDestination(
              icon: const Icon(Icons.shield_outlined),
              selectedIcon: const Icon(Icons.shield),
              label: s.navAllowlist,
            ),
            NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: const Icon(Icons.settings),
              label: s.navSettings,
            ),
          ],
        ),
      ),
    );
  }
}
