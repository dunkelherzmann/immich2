import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/immich2/server_to_phone/settings.dart';
import '../repository_context.dart';

void main() {
  test('album choices persist per user, empty selection cannot run, switching off remembers albums', () async {
    final ctx = MediumRepositoryContext();
    addTearDown(ctx.dispose);
    final settings = Immich2ServerToPhoneSettings(ctx.db);
    expect((await settings.albumChoice('A')).enabled, isFalse);
    await settings.saveAlbumChoice('A', {'two', 'one'}, true);
    final reopened = Immich2ServerToPhoneSettings(ctx.db);
    expect((await reopened.albumChoice('A')).enabled, isTrue);
    expect((await reopened.albumChoice('B')).selected, isEmpty);
    await reopened.saveAlbumChoice('A', {'two', 'one'}, false);
    expect((await settings.albumChoice('A')).selected, {'one', 'two'});
    expect((await settings.albumChoice('A')).enabled, isFalse);
    await settings.saveAlbumChoice('A', {}, true);
    expect((await settings.albumChoice('A')).enabled, isFalse);
  });
}
