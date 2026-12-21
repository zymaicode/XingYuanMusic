import 'package:md3music/data/models/playlist.dart';
import 'package:md3music/data/models/song.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_models.dart';

Song testSong(
  String id, {
  String title = '歌曲',
  String artist = '歌手',
  String album = '',
  String? sourceTag,
  Duration duration = const Duration(seconds: 200),
}) => Song(
  id: id,
  title: title,
  artist: artist,
  album: album,
  duration: duration,
  sourceTag: sourceTag,
  isOnline: true,
);

Playlist testPlaylist(
  String id,
  String name,
  List<Song> songs, {
  int sort = 0,
  String ownerAccount = Playlist.guestAccount,
}) => Playlist(
  id: id,
  name: name,
  songCount: songs.length,
  songs: songs,
  isLocal: true,
  sort: sort,
  ownerAccount: ownerAccount,
);

XyPlaylistSnapshot testSnapshot(
  List<Playlist> playlists, {
  String fingerprint = 'fp-base',
  String currentAccount = Playlist.guestAccount,
  List<Song> favoriteSongs = const <Song>[],
}) => XyPlaylistSnapshot(
  fingerprint: fingerprint,
  playlists: playlists,
  currentAccount: currentAccount,
  protectedIds: const <String>{'sys:favorite'},
  favoriteSongs: favoriteSongs,
);
