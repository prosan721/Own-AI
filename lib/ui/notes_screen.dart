import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_controller.dart';
import '../tools/notes_service.dart';

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showNoteEditor({LocalNote? existing}) async {
    final s = widget.controller.strings;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final contentCtrl = TextEditingController(text: existing?.content ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? s.newNote : s.editNote),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: InputDecoration(
                labelText: s.noteTitleHint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: contentCtrl,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: s.noteContentHint,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.confirmNo),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.save),
          ),
        ],
      ),
    );

    if (saved == true) {
      if (existing?.id != null) {
        await widget.controller.notesService.updateNote(
          id: existing!.id!,
          title: titleCtrl.text,
          content: contentCtrl.text,
        );
      } else {
        await widget.controller.notesService.createNote(
          title: titleCtrl.text,
          content: contentCtrl.text,
        );
      }
      await widget.controller.refreshNotes(query: _searchController.text);
    }

    titleCtrl.dispose();
    contentCtrl.dispose();
  }

  Future<void> _confirmDelete(LocalNote note) async {
    final s = widget.controller.strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.confirmTitle),
        content: Text('${s.delete}: "${note.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.confirmNo),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (ok == true && note.id != null) {
      await widget.controller.notesService.deleteNote(note.id!);
      await widget.controller.refreshNotes(query: _searchController.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.strings;
    final dateFmt = DateFormat('yyyy-MM-dd HH:mm');

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (q) => c.refreshNotes(query: q),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: s.searchNotesHint,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: c.notes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(s.notesEmpty, textAlign: TextAlign.center),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    itemCount: c.notes.length,
                    itemBuilder: (_, idx) {
                      final note = c.notes[idx];
                      return Card(
                        child: ListTile(
                          title: Text(note.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (note.content.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(note.content, maxLines: 2, overflow: TextOverflow.ellipsis),
                              ],
                              const SizedBox(height: 4),
                              Text(
                                dateFmt.format(note.updatedAt),
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ],
                          ),
                          onTap: () => _showNoteEditor(existing: note),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _confirmDelete(note),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showNoteEditor(),
        icon: const Icon(Icons.add),
        label: Text(s.newNote),
      ),
    );
  }
}
