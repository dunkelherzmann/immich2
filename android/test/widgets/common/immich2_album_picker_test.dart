import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_picker.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_plan.dart';

import '../../widget_tester_extensions.dart';

void main() {
  testWidgets('Save returns album IDs and Back discards changes, even for albums with identical names', (tester) async {
    final original = {'first', 'deleted'};
    Set<String>? saved;
    await tester.pumpConsumerWidget(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            saved = await Navigator.of(context).push<Set<String>>(
              MaterialPageRoute(
                builder: (_) => ServerAlbumPicker(
                  selected: original,
                  albums: const [
                    ServerAlbum(id: 'first', name: 'Travel', count: 2),
                    ServerAlbum(id: 'second', name: 'Travel', count: 4),
                  ],
                ),
              ),
            );
          },
          child: const Text('Open picker'),
        ),
      ),
    );

    Future<void> edit() async {
      await tester.tap(find.text('Open picker'));
      await tester.pumpAndSettle();
      expect(find.text('Travel'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('first')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('second')));
      await tester.pumpAndSettle();
      expect(original, {'first', 'deleted'});
    }

    await edit();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await edit();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(saved, {'second'});
  });
}
