import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/immich2/utilities/media_scan.dart';
import '../repository_context.dart';

void main() {
  test('scan includes external originals on my timeline and excludes private or removed rows', () async {
    final ctx = MediumRepositoryContext();
    addTearDown(ctx.dispose);
    final me = (await ctx.newUser()).id;
    final other = (await ctx.newUser()).id;
    final external = await ctx.newRemoteAsset(ownerId: me, libraryId: 'external');
    final alias = await ctx.newRemoteAsset(ownerId: me, libraryId: 'other', checksum: external.checksum);
    expect(alias.checksum, external.checksum);
    expect(scanContentHash(external), isNull);
    expect(scanContentHash(alias), isNull);
    final video = await ctx.newRemoteAsset(ownerId: me, type: .video);
    await ctx.newRemoteAsset(ownerId: me, deletedAt: DateTime.now());
    await ctx.newRemoteAsset(ownerId: me, visibility: .locked);
    await ctx.newRemoteAsset(ownerId: me, visibility: .archive);
    await ctx.newRemoteAsset(ownerId: other);
    expect((await scanTimeline(ctx.db, me)).map((r) => r.id), unorderedEquals([external.id, alias.id, video.id]));
  });
}
