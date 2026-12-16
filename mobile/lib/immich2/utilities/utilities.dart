import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/utilities/duplicates.dart';
import 'package:immich_mobile/immich2/utilities/server_assets.dart';

class UtilitiesPage extends StatelessWidget {
  const UtilitiesPage({super.key});

  static const route = 'UtilitiesRoute';
  static const _duplicates = 'UtilitiesDuplicatesRoute';
  static const _large = 'UtilitiesLargeRoute';
  static const _location = 'UtilitiesLocationRoute';
  static List<AutoRoute> routes(List<AutoRouteGuard> guards) => [
    NamedRouteDef(name: route, guards: guards, builder: (_, _) => const UtilitiesPage()),
    NamedRouteDef(name: _duplicates, guards: guards, builder: (_, _) => const DuplicatesPage()),
    NamedRouteDef(name: _large, guards: guards, builder: (_, _) => const ServerAssetsPage(location: false)),
    NamedRouteDef(name: _location, guards: guards, builder: (_, _) => const ServerAssetsPage(location: true)),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final tools = [
      (Icons.copy_all_outlined, t.review_duplicates, _duplicates),
      (Icons.photo_size_select_large_outlined, t.review_large_files, _large),
      (Icons.my_location_outlined, t.manage_geolocation, _location),
    ];
    return Scaffold(
      appBar: AppBar(centerTitle: false, title: Text(t.utilities)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          children: [
            Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  children: [
                    for (final (icon, label, page) in tools)
                      ListTile(
                        minTileHeight: 66,
                        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
                        title: Text(label),
                        onTap: () => context.pushRoute(NamedRoute(page)),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
