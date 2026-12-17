// Immich²: Server → phone. A photo or video of the user's own on the server whose fingerprint matches no photo or
// video on this phone (SPECIFICATION.md §3.3, docs/design/two-way-sync.md §2-3).
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';

/// A server album the asset belongs to.
class MissingAssetAlbum {
  final String id;
  final String name;

  const MissingAssetAlbum({required this.id, required this.name});

  @override
  bool operator ==(Object other) => other is MissingAssetAlbum && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'MissingAssetAlbum($id, $name)';
}

class MissingAsset {
  final String id;
  final String checksum;

  /// The server's original file name: shown only, never compared.
  final String name;
  final AssetType type;

  /// Taken date (the server's fileCreatedAt). The list is newest first.
  final DateTime createdAt;

  /// Taken date in the photo's own time zone.
  final DateTime? localDateTime;

  /// Bytes, from the server's EXIF; null when unknown.
  final int? fileSize;
  final int? durationMs;

  /// Edited on the server: the original (unedited) file is what gets downloaded.
  final bool isEdited;

  /// The motion part of a live photo, downloaded with the still.
  final String? livePhotoVideoId;
  final bool originalOnPhone;
  final bool? needsMotion;
  final String? stackId;

  /// Its server albums, oldest first (by the album's createdAt, then id).
  final List<MissingAssetAlbum> albums;

  const MissingAsset({
    required this.id,
    required this.checksum,
    required this.name,
    required this.type,
    required this.createdAt,
    this.localDateTime,
    this.fileSize,
    this.durationMs,
    this.isEdited = false,
    this.livePhotoVideoId,
    this.stackId,
    this.originalOnPhone = false,
    this.needsMotion,
    this.albums = const [],
  });

  /// The album it is saved into (`DCIM/<album>`); null means DCIM itself.
  MissingAssetAlbum? get firstAlbum => albums.isEmpty ? null : albums.first;

  @override
  String toString() => 'MissingAsset($id, $name, albums: $albums)';
}
