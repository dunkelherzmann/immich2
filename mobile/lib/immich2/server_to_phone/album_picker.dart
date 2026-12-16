import 'package:flutter/material.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/immich2/server_to_phone/album_plan.dart';

/// Keep edits local until Save, especially when automatic downloads are already enabled.
class ServerAlbumPicker extends StatefulWidget {
  final List<ServerAlbum> albums;
  final Set<String> selected;

  const ServerAlbumPicker({super.key, required this.albums, required this.selected});

  @override
  State<ServerAlbumPicker> createState() => _ServerAlbumPickerState();
}

class _ServerAlbumPickerState extends State<ServerAlbumPicker> {
  late final _selected = widget.albums.map((a) => a.id).where(widget.selected.contains).toSet();

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Scaffold(
      appBar: AppBar(title: Text(t.immich2_server_albums)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: widget.albums.isEmpty
                  ? Center(child: Text(t.no_albums_found))
                  : ListView.builder(
                      itemCount: widget.albums.length + 1,
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              t.backup_album_selection_page_select_albums,
                              style: context.textTheme.titleMedium,
                            ),
                          );
                        }
                        final album = widget.albums[index - 1];
                        return CheckboxListTile(
                          key: ValueKey(album.id),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(album.name),
                          subtitle: Text(t.assets_count(count: album.count)),
                          value: _selected.contains(album.id),
                          onChanged: (value) => setState(() {
                            if (value == true) {
                              _selected.add(album.id);
                            } else {
                              _selected.remove(album.id);
                            }
                          }),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ElevatedButton(onPressed: () => Navigator.pop(context, _selected), child: Text(t.save)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
