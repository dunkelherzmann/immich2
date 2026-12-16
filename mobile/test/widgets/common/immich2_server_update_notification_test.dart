import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/models/server_info/server_info.model.dart';
import 'package:immich_mobile/providers/server_info.provider.dart';
import 'package:immich_mobile/widgets/common/app_bar_dialog/server_update_notification.dart';

import '../../service.mocks.dart';
import '../../widget_tester_extensions.dart';

/// Immich²'s update banner (bugs.md, 2026-12-06): Immich² has no store page, so an "App update is available"
/// banner offers no link (upstream's opened the official app's Play Store page); an out-of-date server still links
/// to the Immich server's releases.
class _Status extends ServerInfoNotifier {
  _Status(VersionStatus status) : super(MockServerInfoService()) {
    state = state.copyWith(versionStatus: status);
  }
}

void main() {
  Future<void> pump(WidgetTester tester, VersionStatus status) => tester.pumpConsumerWidget(
    const ServerUpdateNotification(),
    overrides: [serverInfoProvider.overrideWith((ref) => _Status(status))],
  );

  testWidgets('an app update offers no store link', (tester) async {
    await pump(tester, VersionStatus.clientOutOfDate);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('a server update still links to the server releases', (tester) async {
    await pump(tester, VersionStatus.serverOutOfDate);
    expect(find.byType(TextButton), findsOneWidget);
  });
}
