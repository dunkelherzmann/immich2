// Immich²: Server → phone settings, kept in upstream's settings table (`settingsEntity`) under `immich2*` keys.
// Upstream's SettingsRepository reads only the keys of its own SettingsKey enum and skips any other row, so these
// live beside its settings without an edit to upstream's files (docs/design/two-way-sync.md §2).
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/app/settings.drift.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';

final immich2ServerToPhoneSettingsProvider = Provider<Immich2ServerToPhoneSettings>(
  (ref) => Immich2ServerToPhoneSettings(ref.watch(driftProvider)),
);

class Immich2ServerToPhoneSettings {
  static const includeArchivedKey = 'immich2IncludeArchived';
  static const lastScanAtKey = 'immich2LastScanAt';
  static const lastUnreadableKey = 'immich2LastUnreadable';

  final Drift _db;

  const Immich2ServerToPhoneSettings(this._db);

  // Keep the switch and its scope atomic, including when a worker reads during a change.
  Future<({Set<String> selected, bool enabled})> albumChoice(String userId) async {
    final raw = await _read('immich2Albums:$userId');
    if (raw != null) {
      final value = jsonDecode(raw) as Map<String, dynamic>;
      final ids = Set<String>.unmodifiable((value['albums'] as List).cast<String>());
      return (selected: ids, enabled: ids.isNotEmpty && value['enabled'] == true);
    }
    return (selected: <String>{}, enabled: false);
  }

  Future<void> saveAlbumChoice(String userId, Set<String> ids, bool enabled) =>
      _write('immich2Albums:$userId', ids.isEmpty ? null : jsonEncode({'albums': ids.toList(), 'enabled': enabled}));

  /// Include archived photos in the scan; off unless switched on.
  Future<bool> includeArchived() async => (await _read(includeArchivedKey)) == 'true';

  Future<void> setIncludeArchived(bool value) => _write(includeArchivedKey, value ? 'true' : null);

  /// When the last scan finished; null when the page was never scanned.
  Future<DateTime?> lastScanAt() async {
    final raw = await _read(lastScanAtKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> setLastScanAt(DateTime value) => _write(lastScanAtKey, value.toUtc().toIso8601String());

  /// How many phone photos the last scan could not read; they stay without a fingerprint, so a later count of the
  /// photos without one tells them apart from photos taken since.
  Future<int> lastUnreadable() async => int.tryParse(await _read(lastUnreadableKey) ?? '') ?? 0;

  Future<void> setLastUnreadable(int value) => _write(lastUnreadableKey, value > 0 ? '$value' : null);

  Future<String?> _read(String key) async {
    final row = await (_db.select(_db.settingsEntity)..where((r) => r.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> _write(String key, String? value) async {
    if (value == null) {
      await (_db.delete(_db.settingsEntity)..where((r) => r.key.equals(key))).go();
      return;
    }
    await _db
        .into(_db.settingsEntity)
        .insertOnConflictUpdate(
          SettingsEntityCompanion.insert(key: key, value: Value(value), updatedAt: Value(DateTime.now())),
        );
  }
}
