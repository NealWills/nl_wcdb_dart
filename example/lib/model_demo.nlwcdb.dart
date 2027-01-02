// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'model_demo.dart';

// **************************************************************************
// NlWcdbModelGenerator
// **************************************************************************

abstract class _$TrackModel implements NlWcdbModel {}

final class TrackModelProps {
  const TrackModelProps._();
  static NlWcdbNumColumnRef<int> get id => const NlWcdbNumColumnRef<int>('id');
  static NlWcdbNumColumnRef<int> get seq =>
      const NlWcdbNumColumnRef<int>('seq');
  static NlWcdbNumColumnRef<int> get kind =>
      const NlWcdbNumColumnRef<int>('kind');
  static NlWcdbNumColumnRef<double> get width =>
      const NlWcdbNumColumnRef<double>('width');
  static NlWcdbDateTimeColumnRef get startedAt =>
      const NlWcdbDateTimeColumnRef('started_at');
  static NlWcdbDateTimeColumnRef get endedAt =>
      const NlWcdbDateTimeColumnRef('ended_at');
}

class TrackModelDefinition extends NlWcdbModelDefinition<TrackModel> {
  const TrackModelDefinition();

  @override
  String get tableName => 'track';

  @override
  List<NlWcdbColumn> get columns => const <NlWcdbColumn>[
    NlWcdbColumn(
      'id',
      NlWinqType.integer,
      primaryKey: true,
      autoIncrement: true,
    ),
    NlWcdbColumn('seq', NlWinqType.integer, notNull: true),
    NlWcdbColumn('kind', NlWinqType.integer, notNull: true),
    NlWcdbColumn('width', NlWinqType.real, notNull: true),
    NlWcdbColumn('started_at', NlWinqType.integer, notNull: true),
    NlWcdbColumn('ended_at', NlWinqType.integer),
  ];

  @override
  List<NlWinqCreateIndex> get indexes => <NlWinqCreateIndex>[
    NlWinqCreateIndex('idx_track_seq', 'track', <String>['seq']),
  ];

  @override
  Map<String, Object?> toMap(TrackModel model) => <String, Object?>{
    if (model.id != 0) 'id': model.id,
    'seq': model.seq,
    'kind': model.kind,
    'width': model.width,
    'started_at': model.startedAt.millisecondsSinceEpoch,
    'ended_at': model.endedAt?.millisecondsSinceEpoch,
  };

  @override
  TrackModel fromMap(Map<String, Object?> row) => TrackModel()
    ..id = (row['id'] as num).toInt()
    ..seq = (row['seq'] as num).toInt()
    ..kind = (row['kind'] as num).toInt()
    ..width = (row['width'] as num).toDouble()
    ..startedAt = DateTime.fromMillisecondsSinceEpoch(
      (row['started_at'] as num).toInt(),
    )
    ..endedAt = row['ended_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((row['ended_at'] as num).toInt());
}

abstract class _$SampleModel implements NlWcdbModel {}

final class SampleModelProps {
  const SampleModelProps._();
  static NlWcdbNumColumnRef<int> get trackId =>
      const NlWcdbNumColumnRef<int>('track_id');
  static NlWcdbNumColumnRef<int> get seq =>
      const NlWcdbNumColumnRef<int>('seq');
  static NlWcdbNumColumnRef<double> get x =>
      const NlWcdbNumColumnRef<double>('x');
  static NlWcdbNumColumnRef<double> get y =>
      const NlWcdbNumColumnRef<double>('y');
  static NlWcdbNumColumnRef<double> get w =>
      const NlWcdbNumColumnRef<double>('w');
}

class SampleModelDefinition extends NlWcdbModelDefinition<SampleModel> {
  const SampleModelDefinition();

  @override
  String get tableName => 'sample';

  @override
  List<NlWcdbColumn> get columns => const <NlWcdbColumn>[
    NlWcdbColumn(
      'track_id',
      NlWinqType.integer,
      references: NlWinqReference(
        'track',
        'id',
        onDelete: NlWinqFkAction.cascade,
      ),
    ),
    NlWcdbColumn('seq', NlWinqType.integer),
    NlWcdbColumn('x', NlWinqType.real, notNull: true),
    NlWcdbColumn('y', NlWinqType.real, notNull: true),
    NlWcdbColumn('w', NlWinqType.real),
  ];

  @override
  List<String> get primaryKey => const <String>['track_id', 'seq'];

  @override
  Map<String, Object?> toMap(SampleModel model) => <String, Object?>{
    'track_id': model.trackId,
    'seq': model.seq,
    'x': model.x,
    'y': model.y,
    'w': model.w,
  };

  @override
  SampleModel fromMap(Map<String, Object?> row) => SampleModel()
    ..trackId = (row['track_id'] as num).toInt()
    ..seq = (row['seq'] as num).toInt()
    ..x = (row['x'] as num).toDouble()
    ..y = (row['y'] as num).toDouble()
    ..w = (row['w'] as num?)?.toDouble();
}
