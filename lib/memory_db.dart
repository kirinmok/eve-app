import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class MemoryEntry {
  final int? id;
  final String fact;
  final String category;
  final DateTime createdAt;

  const MemoryEntry({
    this.id,
    required this.fact,
    required this.category,
    required this.createdAt,
  });

  factory MemoryEntry.fromMap(Map<String, dynamic> m) => MemoryEntry(
        id: m['id'] as int?,
        fact: m['fact'] as String,
        category: m['category'] as String? ?? 'other',
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
      );

  String get categoryLabel => switch (category) {
        'person'     => '個人',
        'preference' => '喜好',
        'plan'       => '計劃',
        'event'      => '事件',
        'feeling'    => '情緒',
        _            => '其他',
      };
}

class MemoryDB {
  MemoryDB._();
  static final MemoryDB instance = MemoryDB._();
  Database? _db;

  Future<Database> get _database async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'xiaomi_memory.db');
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE memories (
            id         INTEGER PRIMARY KEY AUTOINCREMENT,
            fact       TEXT    NOT NULL,
            category   TEXT    NOT NULL DEFAULT 'other',
            created_at INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  Future<void> save(String fact, {String category = 'other'}) async {
    fact = fact.trim();
    if (fact.isEmpty) return;
    final db = await _database;
    // 避免完全重複的記憶
    final dups = await db.rawQuery(
        'SELECT id FROM memories WHERE fact = ?', [fact]);
    if (dups.isNotEmpty) return;
    await db.insert('memories', {
      'fact': fact,
      'category': category,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  // 關鍵字搜尋（OR LIKE）
  Future<List<MemoryEntry>> search(String query, {int limit = 5}) async {
    final db = await _database;
    final words = query
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 1)
        .toList();
    if (words.isEmpty) return getRecent(limit: limit);
    final where = words.map((_) => 'fact LIKE ?').join(' OR ');
    final args = words.map((w) => '%$w%').toList();
    final rows = await db.query(
      'memories',
      where: where,
      whereArgs: args,
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(MemoryEntry.fromMap).toList();
  }

  Future<List<MemoryEntry>> getRecent({int limit = 5}) async {
    final db = await _database;
    final rows = await db.query(
        'memories', orderBy: 'created_at DESC', limit: limit);
    return rows.map(MemoryEntry.fromMap).toList();
  }

  Future<List<MemoryEntry>> getAll() async {
    final db = await _database;
    final rows =
        await db.query('memories', orderBy: 'created_at DESC');
    return rows.map(MemoryEntry.fromMap).toList();
  }

  Future<void> delete(int id) async {
    final db = await _database;
    await db.delete('memories', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAll() async {
    final db = await _database;
    await db.delete('memories');
  }

  Future<int> count() async {
    final db = await _database;
    final result =
        await db.rawQuery('SELECT COUNT(*) AS c FROM memories');
    return (result.first['c'] as int?) ?? 0;
  }
}
