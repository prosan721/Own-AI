import 'package:material_ui/material_ui.dart';

import '../core/app_controller.dart';
import '../security/banking_blocker.dart';

class AllowlistScreen extends StatefulWidget {
  const AllowlistScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<AllowlistScreen> createState() => _AllowlistScreenState();
}

class _AllowlistScreenState extends State<AllowlistScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller.installedApps.isEmpty) {
      _refreshApps();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshApps() async {
    setState(() => _loading = true);
    await widget.controller.loadInstalledApps();
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.strings;
    final theme = Theme.of(context);
    final query = _searchController.text.trim().toLowerCase();

    final apps = c.installedApps.where((app) {
      if (query.isEmpty) return true;
      return app.appName.toLowerCase().contains(query) ||
          app.packageName.toLowerCase().contains(query);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Card(
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(s.allowlistHeader, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: s.pick(
                      bn: 'অ্যাপ খুঁজুন...',
                      hi: 'ऐप खोजें...',
                      en: 'Search apps...',
                    ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: _loading ? null : _refreshApps,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : apps.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          s.pick(
                            bn: 'কোনো অ্যাপ তালিকাভুক্ত হয়নি। Android ফোনে ইনস্টল করে Refresh চাপুন।',
                            hi: 'कोई ऐप नहीं मिला। Android फोन पर Refresh दबाएँ।',
                            en: 'No installed apps returned. Tap Refresh on an Android device.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: apps.length,
                      itemBuilder: (_, idx) {
                        final app = apps[idx];
                        // Dual-layer check: Kotlin flag OR Dart BankingBlocker.
                        final isBlocked = app.isBlockedByBankingGuard ||
                            BankingBlocker.isPackageBlocked(
                              app.packageName,
                              appLabel: app.appName,
                            );
                        final isAllowed =
                            !isBlocked && c.allowlistManager.isAllowed(app.packageName);

                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: isBlocked
                                  ? theme.colorScheme.errorContainer
                                  : app.isMusicLikely
                                      ? theme.colorScheme.primaryContainer
                                      : theme.colorScheme.surfaceContainerHighest,
                              child: Icon(
                                isBlocked
                                    ? Icons.lock
                                    : app.isMusicLikely
                                        ? Icons.music_note
                                        : Icons.apps,
                                color: isBlocked
                                    ? theme.colorScheme.onErrorContainer
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            title: Text(app.appName),
                            subtitle: Text(
                              isBlocked ? s.blockedByBankingGuard : app.packageName,
                              style: TextStyle(
                                color: isBlocked ? theme.colorScheme.error : null,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Switch(
                              value: isAllowed,
                              onChanged: isBlocked
                                  ? (_) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text(s.bankingRefusedToast)),
                                      );
                                    }
                                  : (val) async {
                                      final ok = await c.setAppAllowed(app, val);
                                      if (!ok && context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text(s.bankingRefusedToast)),
                                        );
                                      }
                                    },
                            ),
                            onTap: isBlocked
                                ? () {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(s.bankingRefusedToast)),
                                    );
                                  }
                                : null,
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
