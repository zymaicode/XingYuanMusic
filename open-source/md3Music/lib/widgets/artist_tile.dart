import 'package:material_ui/material_ui.dart';

import '../data/models/artist.dart';
import 'smart_artwork_image.dart';

class ArtistTile extends StatelessWidget {
  final Artist artist;
  final VoidCallback? onTap;

  const ArtistTile({
    super.key,
    required this.artist,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: SizedBox(
        width: 48,
        height: 48,
        child: SmartArtworkImage(
          artworkUri: artist.artworkUri,
          size: 48,
          borderRadius: 24,
        ),
      ),
      title: Text(
        artist.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      // [XY] v0.1.46：两个计数都为 0 时**不显示副标题**。
      //
      // 起因：搜索页「歌手」TAB 改用酷狗 `searchArtists()` 拿真实结果，
      // 而那个接口只返回 id/name/avatar，**不含曲目数与专辑数**。
      // 于是每条都渲染成「0 首歌曲 · 0 张专辑」—— 看起来像数据缺失。
      //
      // 用「都为 0 就不显示」而不是「传 -1 表示未知」，是因为：
      // · 真实为 0 的歌手（新艺人）显示 0 也无意义；
      // · 不引入新的哨兵值，调用方无需额外约定。
      subtitle: (artist.songCount == 0 && artist.albumCount == 0)
          ? null
          : Text(
              [
                if (artist.songCount > 0) '${artist.songCount} 首歌曲',
                if (artist.albumCount > 0) '${artist.albumCount} 张专辑',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
      onTap: onTap,
    );
  }
}
