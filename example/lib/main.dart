import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  NlWcdbDatabase? _db;
  final List<String> _log = <String>[];
  final String _dir = Directory.systemTemp.createTempSync('nl_wcdb_demo').path;

  void _append(String line) {
    setState(() {
      _log.add(line);
    });
  }

  Future<void> _run(String label, Future<void> Function() action) async {
    try {
      await action();
      _append('$label: OK');
    } catch (e) {
      _append('$label: FAILED $e');
    }
  }

  NlWcdbDatabase get _requireDb {
    final NlWcdbDatabase? db = _db;
    if (db == null) {
      throw StateError('open a database first');
    }
    return db;
  }

  Future<void> _open({String? cipherKey}) async {
    await _run('open${cipherKey == null ? '' : ' (cipher)'}', () async {
      await _db?.close();
      final String name = cipherKey == null ? 'plain.db' : 'cipher.db';
      _db = await NlWcdb.open('$_dir/$name', cipherKey: cipherKey);
    });
  }

  Future<void> _createTable() async {
    await _run('create table', () async {
      await _requireDb.execute(
        'CREATE TABLE IF NOT EXISTS demo '
        '(id INTEGER PRIMARY KEY, name TEXT, score REAL, data BLOB)',
      );
    });
  }

  Future<void> _insert() async {
    await _run('insert', () async {
      final int id = DateTime.now().millisecondsSinceEpoch;
      await _requireDb.execute(
        'INSERT INTO demo VALUES (?, ?, ?, ?)',
        <Object?>[id, 'alice', 9.5, Uint8List.fromList(<int>[1, 2, 3])],
      );
    });
  }

  Future<void> _insertNull() async {
    await _run('insert null', () async {
      final int id = DateTime.now().millisecondsSinceEpoch;
      await _requireDb.execute(
        'INSERT INTO demo VALUES (?, ?, ?, ?)',
        <Object?>[id, null, null, null],
      );
    });
  }

  Future<void> _query() async {
    await _run('query', () async {
      final List<Map<String, Object?>> rows = await _requireDb.query(
        'SELECT * FROM demo ORDER BY id',
      );
      for (final Map<String, Object?> row in rows) {
        final Object? data = row['data'];
        final String blob = data is Uint8List ? 'blob(${data.length})' : '$data';
        _append(
          '  row: id=${row['id']} name=${row['name']} '
          'score=${row['score']} data=$blob',
        );
      }
      _append('  ${rows.length} row(s)');
    });
  }

  Future<void> _transactionCommit() async {
    await _run('transaction commit', () async {
      final int id = DateTime.now().millisecondsSinceEpoch;
      await _requireDb.runInTransaction<void>(() async {
        await _requireDb.execute(
          'INSERT INTO demo VALUES (?, ?, ?, ?)',
          <Object?>[id, 'tx', 1.0, null],
        );
      });
    });
  }

  Future<void> _transactionRollback() async {
    await _run('transaction rollback', () async {
      final int id = DateTime.now().millisecondsSinceEpoch;
      try {
        await _requireDb.runInTransaction<void>(() async {
          await _requireDb.execute(
            'INSERT INTO demo VALUES (?, ?, ?, ?)',
            <Object?>[id, 'rollback', 2.0, null],
          );
          throw StateError('deliberate failure');
        });
      } on StateError {
        _append('  action error rethrown as expected');
      }
      final List<Map<String, Object?>> rows = await _requireDb.query(
        'SELECT * FROM demo WHERE id = ?',
        <Object?>[id],
      );
      if (rows.isNotEmpty) {
        throw StateError('rollback did not remove the row');
      }
    });
  }

  Future<void> _repair() async {
    await _run('repair', () => _requireDb.repair());
  }

  Future<void> _backup() async {
    await _run('backup', () => _requireDb.backup());
  }

  Future<void> _close() async {
    await _run('close', () async {
      await _requireDb.close();
      _db = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<(String, VoidCallback)> actions = <(String, VoidCallback)>[
      ('Open', () => _open()),
      ('Open encrypted', () => _open(cipherKey: 'demo-key')),
      ('Create table', _createTable),
      ('Insert', _insert),
      ('Insert null', _insertNull),
      ('Query', _query),
      ('Tx commit', _transactionCommit),
      ('Tx rollback', _transactionRollback),
      ('Repair', _repair),
      ('Backup', _backup),
      ('Close', _close),
    ];
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('nl_wcdb_dart example')),
        body: Column(
          children: <Widget>[
            Wrap(
              spacing: 8,
              children: <Widget>[
                for (final (String label, VoidCallback action) in actions)
                  TextButton(onPressed: action, child: Text(label)),
              ],
            ),
            Expanded(
              child: ListView(
                reverse: true,
                children: <Widget>[
                  for (final String line in _log.reversed)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(line),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
