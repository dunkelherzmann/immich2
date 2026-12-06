// Immich²: Server → phone. Where a downloaded photo or video lands: DCIM/Immich2/<first server album>, or DCIM/Immich2
// itself for one in no album (SPECIFICATION.md §3.5, docs/design/two-way-sync.md §4).

/// The folder every download goes under: a plain name, without the "²" some file managers show badly.
const String kImmich2DownloadRoot = 'DCIM/Immich2';

/// A server album, as the folder mapping needs it.
class Immich2AlbumRef {
  final String id;
  final String name;
  final DateTime createdAt;

  const Immich2AlbumRef({required this.id, required this.name, required this.createdAt});
}

// Characters MediaStore or FAT refuse in a folder name, and control characters.
final _refused = RegExp(r'[/\\:*?"<>|\x00-\x1F\x7F]');
final _leadingDots = RegExp(r'^\.+');
final _trailingSpacesDots = RegExp(r'[ .]+$');

/// A server album name made safe as one folder name: refused characters become `_`, leading dots and trailing spaces
/// and dots go, and an empty result becomes "Album".
String immich2FolderName(String albumName) {
  var name = albumName.replaceAll(_refused, '_').trim();
  name = name.replaceFirst(_leadingDots, '').replaceFirst(_trailingSpacesDots, '').trim();
  return name.isEmpty ? 'Album' : name;
}

/// Folder name for every album: albums whose cleaned names match (case-insensitively, as FAT compares) get " (2)",
/// " (3)"… in the order they were made on the server (createdAt, then id), so the numbering is the same on every check.
Map<String, String> immich2AlbumFolders(Iterable<Immich2AlbumRef> albums) {
  final ordered = albums.toList()
    ..sort((a, b) {
      final byDate = a.createdAt.compareTo(b.createdAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });
  final taken = <String>{};
  final folders = <String, String>{};
  for (final album in ordered) {
    final base = immich2FolderName(album.name);
    var folder = base;
    for (var n = 2; taken.contains(folder.toLowerCase()); n++) {
      folder = '$base ($n)';
    }
    taken.add(folder.toLowerCase());
    folders[album.id] = folder;
  }
  return folders;
}

/// MediaStore relative path for an asset whose first server album is [firstAlbumId] (null: in no album).
String immich2RelativePath(String? firstAlbumId, Map<String, String> folders) {
  final folder = firstAlbumId == null ? null : folders[firstAlbumId];
  return folder == null ? kImmich2DownloadRoot : '$kImmich2DownloadRoot/$folder';
}
