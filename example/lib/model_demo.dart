import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

part 'model_demo.nlwcdb.dart';

@NlWcdbEntity(name: 'track')
@NlWcdbIndex('idx_track_seq', ['seq'])
class TrackModel extends _$TrackModel {
  @primaryKey
  @autoIncrement
  int id = 0;

  @notNull
  int seq = 0;

  @notNull
  int kind = 0;

  @notNull
  double width = 0;

  @notNull
  DateTime startedAt = DateTime.fromMillisecondsSinceEpoch(0);

  DateTime? endedAt;
}

@NlWcdbEntity(name: 'sample')
class SampleModel extends _$SampleModel {
  @primaryKey
  @NlWcdbReference('track', 'id', onDelete: NlWinqFkAction.cascade)
  int trackId = 0;

  @primaryKey
  int seq = 0;

  @notNull
  double x = 0;

  @notNull
  double y = 0;

  double? w;
}
