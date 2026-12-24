import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Persistent local note model (strictly separated from RAM chat memory).
class LocalNote {
  const LocalNote({
    this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final String title;
  final String content;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'title': title,
        'content': content,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory LocalNote.fromMap(Map<String, Object?> map) => LocalNote(
        id: (map['id'] as num?)?.toInt(),
        title: (map['title'] ?? '').toString(),
        content: (map['content'] ?? '').toString(),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

/// Persistent local Notes CRUD using SQLite (`own_ai_notes.db`).
/// Never stores AI conversation transcripts or session history.
class NotesService {
  static const String _dbName = 'own_ai_notes.db';
  static const String _table = 'notes';

  Database? _db;

  Future<Database> _getDb() async {
    if (_db != null && _db!.isOpen) return _db!;
    final dir = await getDatabasesPath();
    final dbPath = p.join(dir, _dbName);
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_table (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<LocalNote> createNote({
    required String title,
    required String content,
  }) async {
    final db = await _getDb();
    final now = DateTime.now();
    final note = LocalNote(
      title: title.trim().isEmpty ? 'Note' : title.trim(),
      content: content.trim(),
      createdAt: now,
      updatedAt: now,
    );
    final id = await db.insert(_table, note.toMap());
    return LocalNote(
      id: id,
      title: note.title,
      content: note.content,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt,
    );
  }

  Future<List<LocalNote>> listNotes({String? query}) async {
    final db = await _getDb();
    final clean = (query ?? '').trim();
    final rows = clean.isEmpty
        ? await db.query(_table, orderBy: 'updated_at DESC')
        : await db.query(
            _table,
            where: 'title LIKE ? OR content LIKE ?',
            whereArgs: ['%$clean%', '%$clean%'],
            orderBy: 'updated_at DESC',
          );
    return rows.map(LocalNote.fromMap).toList();
  }

  Future<LocalNote?> getNoteById(int id) async {
    final db = await _getDb();
    final rows = await db.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LocalNote.fromMap(rows.first);
  }

  Future<int> updateNote({
    required int id,
    required String title,
    required String content,
  }) async {
    final db = await _getDb();
    return db.update(
      _table,
      {
        'title': title.trim().isEmpty ? 'Note' : title.trim(),
        'content': content.trim(),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteNote(int id) async {
    final db = await _getDb();
    return db.delete(_table, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
