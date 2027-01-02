import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

import 'model_demo.dart';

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

  Future<void> _modelSetup() async {
    await _run('model setup', () async {
      NlWcdbModels.register(const TrackModelDefinition());
      NlWcdbModels.register(const SampleModelDefinition());
      await _db?.close();
      _db = await NlWcdb.open('$_dir/model.db');
      await _requireDb.execute('PRAGMA foreign_keys = ON');
      await _requireDb.createTableOf<TrackModel>();
      await _requireDb.createTableOf<SampleModel>();
    });
  }

  Future<void> _modelBatch() async {
    await _run('model batch insert', () async {
      final NlWcdbDatabase db = _requireDb;
      final int seq = DateTime.now().millisecondsSinceEpoch;
      final TrackModel track = TrackModel()
        ..seq = seq
        ..kind = 2
        ..width = 3.5
        ..startedAt = DateTime.now();
      await db.insertModel(track);
      final TrackModel stored = (await db.objects<TrackModel>(
        where: TrackModelProps.seq.equals(seq),
      )).single;
      const int count = 5000;
      final Stopwatch watch = Stopwatch()..start();
      await db.insertAll(<SampleModel>[
        for (int i = 0; i < count; i++)
          SampleModel()
            ..trackId = stored.id
            ..seq = i
            ..x = i.toDouble()
            ..y = (i * 2).toDouble()
            ..w = i.isEven ? null : 0.5,
      ]);
      watch.stop();
      _append(
        '  track id=${stored.id}: $count samples in '
        '${watch.elapsedMilliseconds} ms (one channel call)',
      );
    });
  }

  Future<void> _modelQuery() async {
    await _run('model typed query', () async {
      final NlWcdbDatabase db = _requireDb;
      final List<TrackModel> tracks = await db.objects<TrackModel>(
        orderBy: <NlWcdbOrder>[TrackModelProps.seq.desc()],
        limit: 1,
      );
      if (tracks.isEmpty) {
        _append('  no tracks yet; run Model batch first');
        return;
      }
      final int id = tracks.first.id;
      final List<SampleModel> samples = await db.objects<SampleModel>(
        where: SampleModelProps.trackId.equals(id) & SampleModelProps.w.isNull(),
        orderBy: <NlWcdbOrder>[SampleModelProps.seq.asc()],
        limit: 5,
      );
      for (final SampleModel sample in samples) {
        _append(
          '  sample seq=${sample.seq} x=${sample.x} '
          'y=${sample.y} w=${sample.w}',
        );
      }
      final Object? total = (await db.query(
        'SELECT COUNT(*) AS c FROM sample WHERE track_id = ?',
        <Object?>[id],
      )).single['c'];
      _append('  track $id: $total samples, first null-width rows above');
    });
  }

  Future<void> _modelCascade() async {
    await _run('model cascade delete', () async {
      final NlWcdbDatabase db = _requireDb;
      final List<TrackModel> tracks = await db.objects<TrackModel>(
        orderBy: <NlWcdbOrder>[TrackModelProps.seq.desc()],
        limit: 1,
      );
      if (tracks.isEmpty) {
        _append('  no tracks yet; run Model batch first');
        return;
      }
      final int id = tracks.first.id;
      Future<Object?> count() async => (await db.query(
        'SELECT COUNT(*) AS c FROM sample WHERE track_id = ?',
        <Object?>[id],
      )).single['c'];
      final Object? before = await count();
      await db.deleteModel<TrackModel>(where: TrackModelProps.id.equals(id));
      final Object? after = await count();
      _append('  deleted track $id: samples $before -> $after (cascade)');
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
      ('Model setup', _modelSetup),
      ('Model batch', _modelBatch),
      ('Model query', _modelQuery),
      ('Model cascade', _modelCascade),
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
