import 'package:immich_mobile/immich2/server_to_phone/missing_asset.model.dart';

class ServerAlbum {
  final String id;
  final String name;
  final int count;

  const ServerAlbum({required this.id, required this.name, required this.count});
}

class AlbumPlan {
  final List<ServerAlbum> albums;
  final List<MissingAsset> missing;
  final int total;

  const AlbumPlan({required this.albums, required this.missing, required this.total});
}
