import 'dart:io';

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:nl_wcdb_dart_generator/builder.dart';
import 'package:test/test.dart';

const String _trackModel = r'''
import 'package:nl_wcdb_dart/annotations.dart';

part 'model.nlwcdb.dart';

@NlWcdbEntity(name: 'track')
@NlWcdbIndex('idx_track_seq', ['seq'])
class TrackModel extends _$TrackModel {
  @primaryKey
  @autoIncrement
  int id = 0;

  @notNull
  int seq = 0;

  @notNull
  double width = 0;

  @notNull
  bool active = false;

  @notNull
  DateTime startedAt = DateTime.fromMillisecondsSinceEpoch(0);

  DateTime? endedAt;

  String? label;

  @ignore
  int scratch = 0;
}
''';

const String _sampleModel = r'''
import 'package:nl_wcdb_dart/annotations.dart';

part 'model.nlwcdb.dart';

@NlWcdbEntity(name: 'sample')
class SampleModel extends _$SampleModel {
  @primaryKey
  @NlWcdbReference('track', 'id', onDelete: NlWinqFkAction.cascade)
  int trackId = 0;

  @primaryKey
  int seq = 0;

  @notNull
  double x = 0;

  double? w;

  @NlWcdbColumnName('extra_name')
  String? extra;
}
''';

Map<String, String> _assets(String modelSource) {
  final String packageRoot = Platform.environment['PLUGIN_ROOT'] ?? '..';
  return <String, String>{
    'nl_wcdb_dart|lib/annotations.dart':
        File('$packageRoot/lib/annotations.dart').readAsStringSync(),
    'nl_wcdb_dart|lib/src/nl_wcdb_dart_annotations.dart':
        File('$packageRoot/lib/src/nl_wcdb_dart_annotations.dart')
            .readAsStringSync(),
    'nl_wcdb_dart|lib/src/nl_wcdb_dart_types.dart':
        File('$packageRoot/lib/src/nl_wcdb_dart_types.dart').readAsStringSync(),
    'a|lib/model.dart': modelSource,
  };
}

String _normalize(String source) {
  return source
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll('( ', '(')
      .replaceAll(' )', ')')
      .replaceAll(',)', ')');
}

Matcher _containsAll(List<String> fragments) {
  return decodedMatches(
    predicate<String>((String content) {
      final String flat = _normalize(content);
      return fragments.every((String f) => flat.contains(_normalize(f)));
    }, 'contains all fragments (formatting-normalized)'),
  );
}

void main() {
  test('generates schema, mapping and typed props for a full model', () async {
    await testBuilder(
      nlWcdbModelBuilder(BuilderOptions.empty),
      _assets(_trackModel),
      outputs: {
        'a|lib/model.nlwcdb.dart': _containsAll(<String>[
          'abstract class _\$TrackModel implements NlWcdbModel',
          'final class TrackModelProps',
          "String get tableName => 'track';",
          "NlWcdbColumn('id', NlWinqType.integer, primaryKey: true, autoIncrement: true)",
          "NlWcdbColumn('seq', NlWinqType.integer, notNull: true)",
          "NlWcdbColumn('width', NlWinqType.real, notNull: true)",
          "NlWcdbColumn('active', NlWinqType.integer, notNull: true)",
          "NlWcdbColumn('started_at', NlWinqType.integer, notNull: true)",
          "NlWcdbColumn('ended_at', NlWinqType.integer)",
          "NlWcdbColumn('label', NlWinqType.text)",
          "NlWinqCreateIndex('idx_track_seq', 'track', <String>['seq'])",
          "if (model.id != 0) 'id': model.id,",
          "'active': model.active ? 1 : 0,",
          "'started_at': model.startedAt.millisecondsSinceEpoch,",
          "'ended_at': model.endedAt?.millisecondsSinceEpoch,",
          "..id = (row['id'] as num).toInt()",
          "..active = (row['active'] as num).toInt() != 0",
          "..startedAt = DateTime.fromMillisecondsSinceEpoch((row['started_at'] as num).toInt())",
          "..endedAt = row['ended_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch((row['ended_at'] as num).toInt())",
          "..label = row['label'] as String?",
          "static NlWcdbNumColumnRef<int> get id => const NlWcdbNumColumnRef<int>('id');",
          'static NlWcdbNumColumnRef<double> get width',
          'static NlWcdbColumnRef<bool> get active',
          'static NlWcdbDateTimeColumnRef get startedAt',
          'static NlWcdbTextColumnRef get label',
          'class TrackModelDefinition extends NlWcdbModelDefinition<TrackModel>',
        ]),
      },
    );
  });

  test('generated output never includes ignored fields', () async {
    await testBuilder(
      nlWcdbModelBuilder(BuilderOptions.empty),
      _assets(_trackModel),
      outputs: {
        'a|lib/model.nlwcdb.dart': decodedMatches(isNot(contains('scratch'))),
      },
    );
  });

  test('generates composite primary key and foreign key reference', () async {
    await testBuilder(
      nlWcdbModelBuilder(BuilderOptions.empty),
      _assets(_sampleModel),
      outputs: {
        'a|lib/model.nlwcdb.dart': _containsAll(<String>[
          "NlWcdbColumn('track_id', NlWinqType.integer, "
              "references: NlWinqReference('track', 'id', onDelete: NlWinqFkAction.cascade))",
          "NlWcdbColumn('seq', NlWinqType.integer)",
          "List<String> get primaryKey => const <String>['track_id', 'seq'];",
          "NlWcdbColumn('extra_name', NlWinqType.text)",
          "..trackId = (row['track_id'] as num).toInt()",
          "..w = (row['w'] as num?)?.toDouble()",
        ]),
      },
    );
  });

  test('rejects unsupported field types', () async {
    final TestBuilderResult result = await testBuilder(
      nlWcdbModelBuilder(BuilderOptions.empty),
      _assets(r'''
import 'package:nl_wcdb_dart/annotations.dart';

part 'model.nlwcdb.dart';

@NlWcdbEntity()
class BadModel extends _$BadModel {
  List<int> values = [];
}
'''),
      outputs: {},
    );
    expect(result.succeeded, isFalse);
    expect(result.errors.join('\n'), contains('unsupported field type'));
  });

  test('rejects autoIncrement outside a single integer primary key', () async {
    final TestBuilderResult result = await testBuilder(
      nlWcdbModelBuilder(BuilderOptions.empty),
      _assets(r'''
import 'package:nl_wcdb_dart/annotations.dart';

part 'model.nlwcdb.dart';

@NlWcdbEntity()
class BadModel extends _$BadModel {
  @autoIncrement
  int value = 0;
}
'''),
      outputs: {},
    );
    expect(result.succeeded, isFalse);
    expect(result.errors.join('\n'), contains('@autoIncrement is only valid'));
  });
}
