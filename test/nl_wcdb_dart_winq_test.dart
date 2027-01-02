import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

void main() {
  group('NlWinqSelect', () {
    test('builds full select with join, where, order, limit and offset', () {
      final NlWinqSelect select = NlWinqSelect('demo')
          .columns(<String>['id', 'name'])
          .join('other', on: 'demo.id = other.demo_id')
          .where('score > ?', <Object?>[60])
          .orderBy('id', descending: true)
          .limit(10, offset: 20);

      expect(
        select.sql,
        'SELECT id, name FROM demo '
        'INNER JOIN other ON demo.id = other.demo_id '
        'WHERE score > ? ORDER BY id DESC LIMIT 10 OFFSET 20',
      );
      expect(select.arguments, <Object?>[60]);
    });

    test('defaults to all columns and no clauses', () {
      final NlWinqSelect select = NlWinqSelect('demo');
      expect(select.sql, 'SELECT * FROM demo');
      expect(select.arguments, isEmpty);
    });

    test('where replaces the previous condition', () {
      final NlWinqSelect select = NlWinqSelect('demo')
          .where('a = ?', <Object?>[1])
          .where('b = ?', <Object?>[2]);
      expect(select.sql, 'SELECT * FROM demo WHERE b = ?');
      expect(select.arguments, <Object?>[2]);
    });

    test('supports left join and multiple order terms', () {
      final NlWinqSelect select = NlWinqSelect('demo')
          .join('other', on: 'demo.id = other.id', type: 'LEFT')
          .orderBy('name')
          .orderBy('id', descending: true);
      expect(
        select.sql,
        'SELECT * FROM demo LEFT JOIN other ON demo.id = other.id '
        'ORDER BY name ASC, id DESC',
      );
    });
  });

  group('NlWinqInsert', () {
    test('builds insert with placeholders in map order', () {
      final NlWinqInsert insert = NlWinqInsert('demo', <String, Object?>{
        'id': 3,
        'name': 'carol',
        'data': null,
      });
      expect(insert.sql, 'INSERT INTO demo (id, name, data) VALUES (?, ?, ?)');
      expect(insert.arguments, <Object?>[3, 'carol', null]);
    });

    test('rejects an empty row', () {
      expect(
        () => NlWinqInsert('demo', <String, Object?>{}),
        throwsArgumentError,
      );
    });
  });

  group('NlWinqUpdate', () {
    test('binds set values before where arguments', () {
      final NlWinqUpdate update = NlWinqUpdate('demo', <String, Object?>{
        'name': 'x',
        'score': 1.5,
      }).where('id = ?', <Object?>[1]);
      expect(update.sql, 'UPDATE demo SET name = ?, score = ? WHERE id = ?');
      expect(update.arguments, <Object?>['x', 1.5, 1]);
    });

    test('rejects empty values', () {
      expect(
        () => NlWinqUpdate('demo', <String, Object?>{}),
        throwsArgumentError,
      );
    });
  });

  group('NlWinqDelete', () {
    test('builds delete with where', () {
      final NlWinqDelete delete = NlWinqDelete('demo').where(
        'id = ?',
        <Object?>[2],
      );
      expect(delete.sql, 'DELETE FROM demo WHERE id = ?');
      expect(delete.arguments, <Object?>[2]);
    });

    test('builds delete without where', () {
      expect(NlWinqDelete('demo').sql, 'DELETE FROM demo');
    });
  });

  group('NlWinqCreateTable', () {
    test('renders column constraints and defaults', () {
      final NlWinqCreateTable create = NlWinqCreateTable(
        'demo',
        <NlWinqColumn>[
          const NlWinqColumn(
            'id',
            NlWinqType.integer,
            primaryKey: true,
            autoIncrement: true,
          ),
          const NlWinqColumn('name', NlWinqType.text, notNull: true),
          const NlWinqColumn('score', NlWinqType.real, defaultValue: 0.0),
          const NlWinqColumn('tag', NlWinqType.text, unique: true),
          const NlWinqColumn('note', NlWinqType.text, defaultValue: "it's"),
          NlWinqColumn(
            'data',
            NlWinqType.blob,
            defaultValue: Uint8List.fromList(<int>[0, 15, 255]),
          ),
        ],
        ifNotExists: true,
      );
      expect(
        create.sql,
        'CREATE TABLE IF NOT EXISTS demo ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'name TEXT NOT NULL, '
        'score REAL DEFAULT 0.0, '
        'tag TEXT UNIQUE, '
        "note TEXT DEFAULT 'it''s', "
        "data BLOB DEFAULT X'000fff')",
      );
      expect(create.arguments, isEmpty);
    });

    test('rejects empty column list', () {
      expect(
        () => NlWinqCreateTable('demo', <NlWinqColumn>[]),
        throwsArgumentError,
      );
    });

    test('renders column-level references with actions', () {
      final NlWinqCreateTable create = NlWinqCreateTable(
        'child',
        <NlWinqColumn>[
          const NlWinqColumn('id', NlWinqType.integer, primaryKey: true),
          const NlWinqColumn(
            'parent_id',
            NlWinqType.integer,
            notNull: true,
            references: NlWinqReference(
              'parent',
              'id',
              onDelete: NlWinqFkAction.cascade,
              onUpdate: NlWinqFkAction.noAction,
            ),
          ),
        ],
      );
      expect(
        create.sql,
        'CREATE TABLE child ('
        'id INTEGER PRIMARY KEY, '
        'parent_id INTEGER NOT NULL REFERENCES parent(id) '
        'ON DELETE CASCADE ON UPDATE NO ACTION)',
      );
    });

    test('renders composite primary key and table-level foreign key', () {
      final NlWinqCreateTable create = NlWinqCreateTable(
        'sample',
        <NlWinqColumn>[
          const NlWinqColumn('track_id', NlWinqType.integer, notNull: true),
          const NlWinqColumn('seq', NlWinqType.integer, notNull: true),
          const NlWinqColumn('x', NlWinqType.real, notNull: true),
          const NlWinqColumn('w', NlWinqType.real),
        ],
        primaryKey: <String>['track_id', 'seq'],
        foreignKeys: <NlWinqForeignKey>[
          const NlWinqForeignKey(
            <String>['track_id'],
            'track',
            <String>['id'],
            onDelete: NlWinqFkAction.cascade,
          ),
        ],
        ifNotExists: true,
      );
      expect(
        create.sql,
        'CREATE TABLE IF NOT EXISTS sample ('
        'track_id INTEGER NOT NULL, '
        'seq INTEGER NOT NULL, '
        'x REAL NOT NULL, '
        'w REAL, '
        'PRIMARY KEY (track_id, seq), '
        'FOREIGN KEY (track_id) REFERENCES track(id) ON DELETE CASCADE)',
      );
    });

    test('rejects mixing column-level and table-level primary keys', () {
      expect(
        () => NlWinqCreateTable(
          'demo',
          <NlWinqColumn>[
            const NlWinqColumn('id', NlWinqType.integer, primaryKey: true),
          ],
          primaryKey: <String>['id'],
        ),
        throwsArgumentError,
      );
    });
  });

  group('NlWinqCreateIndex and NlWinqDropIndex', () {
    test('builds plain, unique and if-not-exists indexes', () {
      expect(
        NlWinqCreateIndex('idx_demo_seq', 'demo', <String>['seq']).sql,
        'CREATE INDEX idx_demo_seq ON demo(seq)',
      );
      expect(
        NlWinqCreateIndex(
          'idx_demo_pair',
          'demo',
          <String>['a', 'b'],
          unique: true,
          ifNotExists: true,
        ).sql,
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_demo_pair ON demo(a, b)',
      );
    });

    test('rejects an empty column list', () {
      expect(
        () => NlWinqCreateIndex('idx_demo', 'demo', <String>[]),
        throwsArgumentError,
      );
    });

    test('builds drop with if exists', () {
      expect(
        NlWinqDropIndex('idx_demo', ifExists: true).sql,
        'DROP INDEX IF EXISTS idx_demo',
      );
      expect(NlWinqDropIndex('idx_demo').sql, 'DROP INDEX idx_demo');
    });
  });

  group('NlWinqDropTable', () {
    test('builds drop with if exists', () {
      expect(
        NlWinqDropTable('demo', ifExists: true).sql,
        'DROP TABLE IF EXISTS demo',
      );
      expect(NlWinqDropTable('demo').sql, 'DROP TABLE demo');
    });
  });
}
