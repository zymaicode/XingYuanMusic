import 'dart:async';

import '../../core/layout/adaptive_navigator.dart';
import '../../core/services/xy_event.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dpad/dpad.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:m3e_core/m3e_core.dart';

import '../../data/models/album.dart';
import '../../data/models/playlist.dart';
import '../../data/models/artist.dart';
import '../../widgets/album_card.dart';
import '../../widgets/artist_tile.dart';
import '../../data/models/song.dart';
import '../../providers/kugou_provider.dart';
import '../../core/layout/adaptive_content_grid.dart';
import '../../core/remote/tv_card_focus.dart';
import '../../core/remote/tv_scroll_region.dart';
import '../../core/theme/app_dimens.dart';
import '../../core/utils/app_text_context_menu.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/tab_snap_physics.dart';
import '../../providers/theme_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/kugou_api/cloud_song_mapper.dart';
import '../../services/kugou_api/kugou_api_client.dart';
import '../../services/kugou_api/kugou_models.dart';
import '../../widgets/pinchable_grid_view.dart';
import '../../widgets/playlist_cover_hero.dart';
import '../../widgets/song_list_item.dart';
import '../album/album_detail_page.dart';
import '../artist/artist_detail_page.dart';
import '../playlist/playlist_page.dart';
import '../player/secondary_mini_player.dart';
import 'explore_sections.dart';
import 'hot_search_board_card.dart';
import 'search_section_header.dart';
import '../../services/lin/luolin_search_service.dart';
import '../../services/lin/luolin_source_service.dart';
import '../../services/lin/search_interaction_policy.dart'; // [Luolin] T-056
import '../../services/lin/unplayable_reason.dart'; // [Luolin] T-056 原因标签 // [Luolin] 双源并列搜索
import '../../services/xy_bridge/xy_playback_bridge.dart'; // [XY] v0.1.5 预演前等源就绪
import '../../services/lin/lin_runtime.dart'; // [Luolin] 搜索结果封面补取
import '../../services/xy_governance/xy_source_labels.dart';
import '../../services/musicdl/musicdl_bridge.dart';
import '../../services/musicdl/musicdl_models.dart';
import '../../data/repositories/settings_repository.dart'; // [Luolin] F-008 双源开关

/// 搜索页签单一来源:(接口 type, 展示文案)。
/// TabBar 标签、TabController 长度与 [_SearchPageState._onTabChanged]
/// 的类型切换都从这里取值,新增/删减页签只改这一处。
/// 「云盘」页签已于 2026-10-10 下线(入口在「我的 → 云盘」),恢复时在此追加。
const List<(String, String)> kSearchTabs = [
  ('song', '歌曲'),
  ('album', '专辑'),
  ('artist', '歌手'),
  ('special', '歌单'),
  ('lyric', '歌词'),
];

/// [Luolin] 类型页标识（供 TvScrollRegion memoryKey）。
class _PageKey {
  const _PageKey(this.key);
  final String key;
}

class SearchPage extends StatefulWidget {
  /// 打开时预填并立即执行的查询（桌面顶部工具栏搜索框提交时传入，见计划 4.3）。
  final String? initialQuery;

  const SearchPage({super.key, this.initialQuery});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  // [Luolin] 输入态边界：只在空↔非空切换时 setState 重建整页；
  // 建议态内连续输入不重建（SearchBar/结果列表避免每字符重建导致 IME/滚动卡顿）。
  bool _hadInput = false;
  String _lastInput = '';
  // [Luolin] 搜索提交防重：快速连点历史/热搜/键盘时忽略同词重复请求，
  // 避免多次并发落雪 WebView dispatch + 酷狗 API 造成卡顿。
  String? _searchInFlight;
  String? _currentLinQuery; // [Luolin] 落雪结果归属词，防快速切词时旧结果串入新词
  // [Luolin] 落雪歌单搜索结果（落雪 songList.search 归一）
  List<Map<String, dynamic>> _linPlaylists = const [];

  // [XY] v0.1.46：专辑/歌手改为**真实接口搜索**（原先靠歌曲结果聚合，只能拿到
  // 搜索命中的那几首，导致「叶惠美 1 首」这种残缺数据）。
  //
  // ## 为什么可以调酷狗接口
  //
  // CLAUDE.md §4 功能处置原则：「落雪接不上但酷狗有的 → 保持酷狗」，
  // 其中明确列出**歌手/专辑详情**。落雪 vendor 只暴露 musicUrl / lyric / pic
  // 与 songList.search，**没有 album.search / artist.search**，所以这两类必须走酷狗。
  //
  // ## 与「只做落雪源」的关系
  //
  // 「只做落雪源」约束的是**歌曲播放链路**（取链、歌词、封面），
  // 不约束「找不到就别给」的元数据检索。歌曲 TAB 仍然只有落雪结果，
  // 专辑/歌手 TAB 用酷狗元数据（不带播放地址），点进详情页也走酷狗。
  List<Album> _kugouAlbums = const <Album>[];
  List<Artist> _kugouArtists = const <Artist>[];
  bool _metaSearching = false;
  bool _openingPlaylist = false;
  late TabController _tabController;
  List<String> _searchHistory = [];
  String _query = '';
  String _currentSearchType = 'song';
  // [Luolin] 每页内双源分段：0=酷狗源，1=落雪源（两源同级，各自独立列表）。
  int _sourceTabIndex = 1;

  /// 搜索建议防抖:onChanged 里 250ms 内的连续输入只发最后一次建议请求。
  Timer? _suggestDebounce;

  /// 搜索框焦点节点:「换个关键词」按钮用它把焦点和键盘交还给搜索框。
  final FocusNode _searchFocusNode = FocusNode();

  // 云盘搜索 tab 的本地状态
  // 云盘不走通用 /search 接口，进入云盘 tab 时按需懒加载一次用户云盘歌单，
  // 之后用 [_query] 在内存中过滤。生命周期跟随 SearchPage。
  List<Song> _cloudSongs = [];
  bool _cloudLoaded = false;
  bool _cloudLoading = false;
  String? _cloudError;

  static const _historyKey = 'search_history';

  @override
  void initState() {
    super.initState();
    // 页签数必须与 [kSearchTabs] 长度一致,否则 TabController 索引与 children 错位。
    _tabController = TabController(length: kSearchTabs.length, vsync: this);
    _tabController.addListener(_onTabChanged);
    _loadSearchHistory();
    // [Luolin] F-008 加载双源展示开关
    SettingsRepository().getShowLinInSearch().then((v) {
      if (mounted) setState(() => _showLin = v);
    });
    // 热搜榜单:进页后台拉一次;失败不自动重试(卡内有「重试」),
    // 状态隔离在 KugouProvider.hotSearch,不影响结果区 loading/error。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<KugouProvider>().loadHotSearch();
    });
    // 桌面工具栏搜索框提交:预填查询并在首帧后立即执行搜索。
    // 这里同步把 _query 预置为 q,首帧三态派生即为「结果态」,
    // 避免首帧闪一下建议态(postFrame 里的 _performSearch 随后落地)。
    final q = widget.initialQuery?.trim() ?? '';
    if (q.isNotEmpty) {
      _searchController.text = q;
      _query = q;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _performSearch(q);
      });
    }
  }

  @override
  void dispose() {
    _suggestDebounce?.cancel();
    _searchFocusNode.dispose();
    _tabController.removeListener(_onTabChanged);
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    // 类型与 TabBar 标签同源于 [kSearchTabs](顺序必须一致)。
    final newType = kSearchTabs[_tabController.index].$1;
    if (newType != _currentSearchType && _query.isNotEmpty) {
      _currentSearchType = newType;
      // [XY] v0.1.49：TAB 切换埋点 —— 能看出用户最关心哪一类结果。
      XyEvent.log('search.tab', {'tab': newType, 'qh': _queryHash(_query)});
      // 云盘分支随「云盘」页签一并下线(2026-10-10):云盘是本地过滤,
      // 未加载过才触发懒加载。恢复页签时连同 TabBar/TabBarView 一起解开。
      // if (newType == 'cloud') {
      //   if (!_cloudLoaded && !_cloudLoading) {
      //     _loadCloudSongsForSearch();
      //   }
      //   return;
      // }
      final kugouProvider = context.read<KugouProvider>();
      if (kugouProvider.hasSearchResultForType(_query, newType)) {
        kugouProvider.restoreSearchResultFromCache(_query, newType);
      } else {
        _performSearchByType(_query, newType);
      }
    }
  }

  Future<void> _loadSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _searchHistory = prefs.getStringList(_historyKey) ?? [];
    });
  }

  Future<void> _saveSearchHistory(String query) async {
    final prefs = await SharedPreferences.getInstance();
    _searchHistory = [
      query,
      ..._searchHistory.where((h) => h != query),
    ].take(10).toList();
    await prefs.setStringList(_historyKey, _searchHistory);
    setState(() {});
  }

  Future<void> _clearSearchHistory({required bool confirmed}) async {
    if (!confirmed) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_historyKey);
    setState(() {
      _searchHistory = [];
    });
    showToast('已清空搜索历史');
  }

  /// 清空入口:先弹窗二次确认,确认后才执行清空。
  Future<void> _confirmClearSearchHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          backgroundColor: colorScheme.surface,
          surfaceTintColor: colorScheme.surfaceTint,
          title: Text('清空搜索历史', style: TextStyle(color: colorScheme.onSurface)),
          content: Text(
            '将删除全部 ${_searchHistory.length} 条搜索记录，此操作不可恢复。',
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(
                '取消',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text('清空', style: TextStyle(color: colorScheme.error)),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await _clearSearchHistory(confirmed: true);
    }
  }

  /// 长按单条历史词条:仅删除该条并持久化。
  /// 删空后整段(含清空按钮)由 _buildHistoryAndHotSearch 的非空派生自动隐藏。
  Future<void> _removeSearchHistoryItem(String query) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _searchHistory = _searchHistory.where((h) => h != query).toList();
    });
    await prefs.setStringList(_historyKey, _searchHistory);
    showToast('已删除该搜索记录');
  }

  /// 输入框 × 按钮:清空输入,回空态(历史+热搜)。三态派生见 build。
  void _clearSearchInput() {
    _suggestDebounce?.cancel();
    _searchController.clear();
    setState(() {});
  }

  /// 输入回调:刷新清除按钮可见性;非空输入防抖 250ms 拉搜索建议。
  void _onSearchInputChanged(String value) {
    final q = value.trim();
    final hasInput = q.isNotEmpty;
    // [Luolin] 只在三态边界 setState：连续输入建议态不重建整页（IME/滚动流畅）。
    // wasResult：上一次输入正好等于已提交词（结果态），本次改动需切回建议态。
    final wasResult = _lastInput.isNotEmpty && _lastInput == _query;
    if (hasInput != _hadInput || (wasResult && q != _query)) {
      setState(() {});
    }
    _hadInput = hasInput;
    _lastInput = q;
    _suggestDebounce?.cancel();
    if (q.isEmpty) return;
    _suggestDebounce = Timer(SearchInteractionPolicy.debounce, () {
      if (mounted) context.read<KugouProvider>().getSearchSuggest(q);
    });
  }

  /// [XY] 搜索词指纹：只用于日志关联，**不可反推原文**（R-5）。
  ///
  /// FNV-1a 取 6 位十六进制 —— 足够区分不同词，且碰撞对统计无影响。
  static String _queryHash(String q) {
    var h = 0x811C9DC5;
    for (final c in q.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16).padLeft(8, '0').substring(0, 6);
  }

  Future<void> _performSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    // [Luolin] 同词重复提交防重（极端连点）：正在搜同一词时直接返回。
    if (_searchInFlight == q) return;
    _searchInFlight = q;
    // 统一收键盘:键盘搜索键 / 历史 / 热搜 / 建议四条入口都汇到这里。
    FocusManager.instance.primaryFocus?.unfocus();
    _suggestDebounce?.cancel();
    // 输入框同步为修剪后的词,保证 text.trim() 与 _query 相等(结果态判定)。
    if (_searchController.text != q) {
      _searchController.text = q;
    }
    setState(() {
      _query = q;
      _currentSearchType = 'song';
    });
    _tabController.animateTo(0);
    _saveSearchHistory(_query);

    // [XY] v0.1.49：搜索埋点。**词只记 hash 与长度**（R-5：搜索词不得上报原文）。
    // 有了 hash 仍能判断「同一词被搜了几次」，只是还原不出原文。
    final searchSw = Stopwatch()..start();
    XyEvent.log('search.begin', {
      'qh': _queryHash(q),
      'len': q.length,
      'hist': 0,
    });

    // [Luolin] R35：落雪源与酷狗**并发**发起，晚到就追加，绝不阻塞酷狗首屏。
    // 两源同级，不 await 落雪的完成 —— 某源慢/失败只影响它自己那几条。
    unawaited(_searchLuolin(_query));
    // [Luolin] 歌单搜索（与歌曲搜索并发，落雪 songList.search 全平台支持）。
    unawaited(_searchLinPlaylists(_query));
    // [云渡] 云渡搜索结果与落雪并列，同样并发发起。
    unawaited(_searchYundu(_query));

    final kugouProvider = context.read<KugouProvider>();
    await kugouProvider.search(_query, type: 'song');
    if (_searchInFlight == q) _searchInFlight = null; // [Luolin] 允许下次同词重搜
    // 搜索结束：耗时 + 两源结果数（这是「搜索到底有没有工作」的唯一量化依据）
    searchSw.stop();
    XyEvent.log('search.end', {
      'qh': _queryHash(q),
      'ms': searchSw.elapsedMilliseconds,
      'kg': kugouProvider.searchResults?.songs.length ?? 0,
      'lin': _linResults.length,
      'yd': _yunduResults.length,
      'pl': _linPlaylists.length,
    });
  }

  Future<void> _performSearchByType(String query, String type) async {
    if (query.trim().isEmpty) return;
    // [XY] v0.1.46：专辑 / 歌手走**酷狗真实搜索**。
    //
    // 原先这个方法整个是空的（v0.1.x「只做落雪源」时清掉了酷狗搜索），
    // 于是专辑/歌手 TAB 只能拿歌曲结果聚合 —— 实测搜「jay」得到
    // 「叶惠美 1 首」「七里香 2 首」，全是搜索命中的碎片，不是真实专辑。
    //
    // 现在：这两个 TAB 调酷狗接口拿完整元数据；歌曲 TAB 仍然只来自落雪。
    if (type != 'album' && type != 'artist') return;
    if (_metaSearching) return;
    _metaSearching = true;
    try {
      final api = KugouApiClient();
      if (type == 'album') {
        final briefs = await api.searchAlbums(query, pagesize: 30);
        if (!mounted) return;
        setState(() {
          _kugouAlbums = (briefs ?? const <KugouAlbumBrief>[])
              .map(
                (b) => Album(
                  id: b.id,
                  name: b.name,
                  artist: b.artistName ?? '',
                  artworkUri: b.coverUrl,
                  // 搜索结果不含曲目数，用 0 表示「未知」，UI 不显示
                  songCount: 0,
                  year: b.year,
                  globalCollectionId: b.globalCollectionId,
                ),
              )
              .toList();
        });
      } else {
        final briefs = await api.searchArtists(query, pagesize: 30);
        if (!mounted) return;
        setState(() {
          _kugouArtists = (briefs ?? const <KugouArtistBrief>[])
              .map(
                (b) => Artist(
                  id: b.id,
                  name: b.name,
                  artworkUri: b.avatarUrl,
                  // 搜索接口不返回统计数，用 0 表示未知（UI 不显示）
                  songCount: 0,
                  albumCount: 0,
                ),
              )
              .toList();
        });
      }
    } catch (e) {
      debugPrint('[Search] 酷狗 $type 搜索失败: $e');
    } finally {
      _metaSearching = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final themeProvider = context.watch<ThemeProvider>();
    final useBackgroundImage = themeProvider.useBackgroundImage;
    // 三态派生(单一来源,不再有独立的 _hasSearched 标志):
    //   输入为空 → 空态(历史+热搜);输入词 ≠ 已提交 _query → 建议态;
    //   相等 → 结果态。_query 只在 _performSearch / initState 预填时写入。
    final query = _searchController.text.trim();
    final bool inResultState = query.isNotEmpty && query == _query;
    // 类型切换后台加载:provider 正忙、当前处于结果态、且当前类型还没有
    // 自己的缓存数据(首搜时整仓无数据,不满足,走各 tab 自己的整屏 loading)。
    final kugouProvider = context.watch<KugouProvider>();
    final bool typeSwitchLoading =
        kugouProvider.isLoading &&
        inResultState &&
        !kugouProvider.hasSearchResultForType(_query, _currentSearchType);
    return Scaffold(
      body: SecondaryMiniPlayerHost(
        child: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) {
            return [
              SliverAppBar(
                pinned: true,
                // 壁纸由页面底层统一绘制,顶栏不再重复裁剪一份图片。
                backgroundColor: useBackgroundImage
                    ? Colors.transparent
                    : colorScheme.surface,
                surfaceTintColor: Colors.transparent,
                // M3 SearchBar:高 48、全圆角、surfaceContainerHighest 填充。
                title: SearchBar(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    maxHeight: 48,
                  ),
                  elevation: const WidgetStatePropertyAll(0),
                  backgroundColor: WidgetStatePropertyAll(
                    colorScheme.surfaceContainerHighest,
                  ),
                  shape: const WidgetStatePropertyAll(StadiumBorder()),
                  hintText: '搜索歌曲、歌手、专辑',
                  hintStyle: WidgetStatePropertyAll(
                    Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  leading: Icon(
                    Icons.search,
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  trailing: [
                    if (_searchController.text.isNotEmpty)
                      IconButton(
                        icon: Icon(
                          Icons.clear,
                          size: 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        onPressed: _clearSearchInput,
                      ),

                    // [Luolin] T-056 用户主动「全源搜索」：只重试上次失败的平台，每会话 1 次。
                    // 用 IconButton + 条件可见，避免结果为空时给一个永远点不动的按钮。
                    if (_linFailedPlatforms.isNotEmpty)
                      IconButton(
                        tooltip: _fullSearchQuota.available
                            ? '重试失败的源（本次会话限 1 次）'
                            : '本次会话已用过全源搜索',
                        icon: Icon(
                          Icons.bolt_outlined,
                          size: 18,
                          color: _fullSearchQuota.available
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        onPressed: _fullSearchQuota.available
                            ? _retryFailedSources
                            : null,
                      ),

                    // [Luolin] 音源池入口（F-026 三入口之二：搜索页）

                    // 两源同级并列，用户需要能在搜索上下文里直接管理音源
                    IconButton(
                      tooltip: '洛林音源',
                      icon: Icon(
                        Icons.extension_outlined,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () => Navigator.of(
                        context,
                        rootNavigator: true,
                      ).pushNamed('/lin_sources'),
                    ),
                  ],
                  contextMenuBuilder: buildAppTextContextMenu,
                  textInputAction: TextInputAction.search,
                  onChanged: _onSearchInputChanged,
                  onSubmitted: _performSearch,
                ),
              ),
              if (inResultState)
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _TabBarDelegate(
                    // tv: 每个 Tab 一个单停点(OK = 切到该页),非 TV 构建
                    // TvCardFocus 原样透传。这里不包 TvScrollRegion:
                    // _TabBarDelegate 的字段类型是 TabBar,且 minExtent 要读
                    // 它的 preferredSize;5 个页签在 TV 宽度下不滚动,
                    // 左右换页签由同 scope 内的几何候选即可胜任。
                    tabBar: TabBar(
                      controller: _tabController,
                      dividerColor: Colors.transparent,
                      tabs: [
                        for (final (i, (_, label)) in kSearchTabs.indexed)
                          TvCardFocus(
                            onSelect: () => _tabController.animateTo(i),
                            debugLabel: 'search-tab-$label',
                            child: Tab(text: label),
                          ),
                      ],
                    ),
                    useBackgroundImage: useBackgroundImage,
                  ),
                ),
              // [云渡] 歌曲页双源分段 pinned：落雪源 / 云渡源同级切换。
              if (inResultState && _currentSearchType == 'song')
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _SourceSwitcherDelegate(
                    child: _buildSourceSwitcher(colorScheme),
                  ),
                ),
            ];
          },
          body: Column(
            children: [
              // 类型切换的加载反馈:TabBar 下的细进度条(仅切换且无缓存时),
              // 首搜仍由各 tab 自己的整屏 loading 负责。
              if (typeSwitchLoading)
                const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: inResultState
                    ? _buildSearchResults()
                    : query.isNotEmpty
                    ? _buildSuggestions(query)
                    : _buildEmptyState(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    // 未输入关键词:热搜榜单卡 + 搜索历史 + 音乐探索(从发现页迁移的内容模块)。
    // 热搜数据在进页时后台拉一次,失败只在卡内呈现(见 HotSearchBoardCard)。
    return TvScrollRegion(
      memoryKey: 'tv/search-empty',
      child: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        children: [
          ..._buildHistoryAndHotSearch(),
          // 热门搜索与下方「音乐探索」之间加大间距,形成明显分段(见改版计划补充三)。
          const Gap(AppSpacing.lg),
          // 音乐探索:主题歌单 / 场景音乐 / 热门歌单 / 排行榜 / 新碟上架,
          // 复用 KugouProvider 已有数据与缓存(内部数据为空时自动补拉)。
          const MusicExploreSections(),
        ],
      ),
    );
  }

  /// 「搜索历史 + 热搜榜单」段:空态与建议态回落共用。
  List<Widget> _buildHistoryAndHotSearch() {
    return [
      if (_searchHistory.isNotEmpty) ...[
        // 三段(历史/热搜/探索)统一段落头:同字号、同内边距、同规格动作按钮。
        SearchSectionHeader(
          title: '搜索历史',
          actions: [
            // tv: 清空按钮单停点;同形状仅换 error 色提示破坏性。
            // 点击先弹二次确认,确认后才真正清空。
            TvCardFocus(
              onSelect: _confirmClearSearchHistory,
              debugLabel: 'search-clear-history',
              child: SearchSectionAction(
                label: '清空',
                onTap: _confirmClearSearchHistory,
                destructive: true,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final history in _searchHistory)
                // tv: 历史词条单停点(OK = 以该词发起搜索)。
                // 长按删除单条:非 TV 触屏走 GestureDetector;
                // TV 遥控无长按手势,单条删除暂不覆盖 TV 端。
                TvCardFocus(
                  onSelect: () => _searchFromKeyword(history),
                  debugLabel: 'search-history-$history',
                  child: GestureDetector(
                    onLongPress: () => _removeSearchHistoryItem(history),
                    child: ActionChip(
                      label: Text(history),
                      onPressed: () => _searchFromKeyword(history),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      HotSearchBoardCard(onKeywordTap: _searchFromKeyword),
    ];
  }

  /// 点历史 / 热搜词发起搜索:回填输入框并走统一的 _performSearch。
  void _searchFromKeyword(String keyword) {
    _searchController.text = keyword;
    _performSearch(keyword);
  }

  Widget _buildSearchResults() {
    return TabBarView(
      controller: _tabController,
      physics: const TabSnapPhysics(),
      children: [
        _sourceWrapped(
          const _PageKey('tv/search-song'),
          0,
          _buildSongResults(),
        ),
        _sourceWrapped(
          const _PageKey('tv/search-album'),
          1,
          _buildAlbumResults(),
        ),
        _sourceWrapped(
          const _PageKey('tv/search-artist'),
          2,
          _buildArtistResults(),
        ),
        _sourceWrapped(
          const _PageKey('tv/search-playlist'),
          3,
          _buildPlaylistResults(),
        ),
        // 云盘结果页（随搜索页「云盘」tab 一并下线，入口仍在我的 → 云盘）：
        // TvScrollRegion(
        //   memoryKey: 'tv/search-cloud',
        //   horizontalEdge: DpadEdgeBehavior.leave,
        //   child: _buildCloudResults(),
        // ),
        _sourceWrapped(
          const _PageKey('tv/search-lyric'),
          4,
          _buildLyricResults(),
        ),
      ],
    );
  }

  Widget _buildSuggestions(String query) {
    final colorScheme = Theme.of(context).colorScheme;
    final kugouProvider = context.watch<KugouProvider>();
    final suggestions = kugouProvider.searchSuggest;

    if (suggestions.isEmpty) {
      // 建议未返回/为空时回落空态内容(历史+热搜),不留白屏。
      return TvScrollRegion(
        memoryKey: 'tv/search-suggest',
        horizontalEdge: DpadEdgeBehavior.leave,
        child: ListView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          children: _buildHistoryAndHotSearch(),
        ),
      );
    }

    return TvScrollRegion(
      memoryKey: 'tv/search-suggest',
      horizontalEdge: DpadEdgeBehavior.leave,
      child: ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        children: [
          // 固定首项:直接以当前输入词发起搜索(与下方补全项区分,用外发箭头)。
          TvCardFocus(
            onSelect: () => _searchFromKeyword(query),
            debugLabel: 'search-suggest-exact',
            child: ListTile(
              leading: Icon(
                Icons.arrow_outward,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              title: Text(
                '搜索 "$query"',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              dense: true,
              onTap: () => _searchFromKeyword(query),
            ),
          ),
          for (final suggestion in suggestions)
            // tv: 建议行单停点(OK = 以该词发起搜索)。
            TvCardFocus(
              onSelect: () => _searchFromKeyword(suggestion),
              debugLabel: 'search-suggest',
              child: ListTile(
                leading: Icon(
                  Icons.search,
                  size: 20,
                  color: colorScheme.onSurfaceVariant,
                ),
                title: Text(
                  suggestion,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                dense: true,
                onTap: () => _searchFromKeyword(suggestion),
              ),
            ),
        ],
      ),
    );
  }

  /// [Luolin] 落雪源的并列搜索结果（R35：与酷狗同级，追加展示，不替换）。
  List<Song> _linResults = const <Song>[];
  bool _linSearching = false;
  // [Luolin] F-008 是否并列展示落雪结果
  bool _showLin = true;
  // [Luolin] T-056 全源搜索配额（每会话 1 次）
  final FullSearchQuota _fullSearchQuota = FullSearchQuota();
  // [Luolin] T-056 着色：首屏探测出的不可播条目（songId -> 原因）
  final Map<String, String> _linUnavailable = <String, String>{};
  // [Luolin] T-056 上次搜索失败的平台（决定「重试失败的源」是否可点）
  List<String> _linFailedPlatforms = const <String>[];

  // [云渡] 与落雪并列的云渡搜索结果（musicdl 引擎返回的曲目）。
  List<Song> _yunduResults = const <Song>[];
  bool _yunduSearching = false;
  String? _currentYunduQuery;

  /// [Luolin] 发起落雪并列搜索。与酷狗**并发**，晚到就追加，不阻塞首屏。
  Future<void> _searchLuolin(String keywords) async {
    if (!mounted) return;
    _currentLinQuery = keywords; // [Luolin] 标记本次归属词
    setState(() {
      _linSearching = true;
      _linResults = const <Song>[];
    });
    try {
      var list = await LuolinSearchService.instance.searchAll(keywords);
      // [Luolin] 极端操作：旧词结果晚到时丢弃，防止串入新词结果。
      if (!mounted || _currentLinQuery != keywords) return;
      // [Luolin] 封面补取：落雪搜索结果常无 img，列表会显示单音符占位。
      // 对无封面的前 12 条并发 getPic（有进程缓存），补回真实封面；限流避免打爆 WebView。
      list = await _fillLinArtwork(list, keywords);
      if (!mounted || _currentLinQuery != keywords) return;
      setState(() {
        _linResults = SearchInteractionPolicy.dedupeWithinSource(list);
        _linUnavailable.clear();
        _linFailedPlatforms = LuolinSearchService.instance.lastErrors.keys
            .toList();
        _linSearching = false;
      });
      // [Luolin] T-056：只对首屏前 N 条做着色（预算内、后台、不阻塞）
      // [XY] v0.1.3：默认关闭（见 kPrescreenColorEnabled 说明：冷启动首次搜索
      // 时源未就绪 → 整屏误标「全源失联」）。
      if (kPrescreenColorEnabled) {
        unawaited(_prescreenLinResults(keywords));
      }
    } catch (e) {
      debugPrint('[LinSearch] 并列搜索异常: $e');
      if (!mounted || _currentLinQuery != keywords)
        return; // [Luolin] 旧词异常不覆盖新词
      setState(() {
        _linResults = const <Song>[];
        _linSearching = false;
      });
    }
  }

  /// [云渡] 与落雪并列的云渡搜索：结果独立保存，不阻塞落雪/酷狗首屏。
  Future<void> _searchYundu(String keywords) async {
    if (!mounted) return;
    _currentYunduQuery = keywords;
    setState(() {
      _yunduSearching = true;
      _yunduResults = const <Song>[];
    });
    final sw = Stopwatch()..start();
    try {
      final bridge = MusicDlBridge.instance;
      if (!bridge.isEnabled) {
        if (!mounted || _currentYunduQuery != keywords) return;
        XyEvent.log('search.yundu', {
          'ok': false,
          'n': 0,
          'ms': sw.elapsedMilliseconds,
          'qh': _queryHash(keywords),
          'reason': 'disabled',
        });
        setState(() => _yunduSearching = false);
        return;
      }
      final tracks = await bridge
          .search(keywords, limit: 20)
          .timeout(const Duration(seconds: 12));
      if (!mounted || _currentYunduQuery != keywords) return;
      final seen = <String>{};
      final out = <Song>[];
      for (final track in tracks) {
        final song = _yunduTrackToSong(track);
        final key = song.id + '|' + (song.sourceTag ?? '');
        if (seen.add(key)) out.add(song);
      }
      setState(() {
        _yunduResults = out;
        _yunduSearching = false;
      });
      XyEvent.log('search.yundu', {
        'ok': out.isNotEmpty,
        'n': out.length,
        'ms': sw.elapsedMilliseconds,
        'qh': _queryHash(keywords),
      });
    } catch (e) {
      if (!mounted || _currentYunduQuery != keywords) return;
      XyEvent.log('search.yundu', {
        'ok': false,
        'n': 0,
        'ms': sw.elapsedMilliseconds,
        'qh': _queryHash(keywords),
        'err': e.runtimeType.toString(),
      });
      setState(() {
        _yunduResults = const <Song>[];
        _yunduSearching = false;
      });
    }
  }

  Song _yunduTrackToSong(MusicDlTrack track) {
    final platform = track.platform.isEmpty
        ? MusicDlTrack.platformFromSource(track.source)
        : track.platform;
    return Song(
      id: track.identifier,
      title: track.title,
      artist: track.artist,
      album: track.album ?? '',
      duration: track.durationSec > 0
          ? Duration(seconds: track.durationSec)
          : Duration.zero,
      artworkUri: track.coverUrl,
      isOnline: true,
      quality: track.quality,
      sourceTag: 'yd:' + track.source + ':' + platform,
      yunduTrack: track.toJson(),
    );
  }

  /// [Luolin] T-056 用户主动「全源搜索」：重试上次失败的平台并与现有结果合并。
  /// 每会话限 1 次（配额在 UI 层把关），失败也照常提示，不做静默重试。
  Future<void> _retryFailedSources() async {
    if (!_fullSearchQuota.consume()) {
      showToast('本次会话已用过全源搜索');
      return;
    }
    final kw = _currentLinQuery;
    if (kw == null || kw.isEmpty) return;
    showToast('正在重试 ${_linFailedPlatforms.length} 个源…');
    try {
      final more = await LuolinSearchService.instance.retryFailed(kw);
      if (!mounted || _currentLinQuery != kw) return;
      if (more.isEmpty) {
        showToast('仍然没有结果，可稍后再试');
        return;
      }
      setState(() {
        _linResults = SearchInteractionPolicy.dedupeWithinSource(<Song>[
          ..._linResults,
          ...more,
        ]);
        _linFailedPlatforms = LuolinSearchService.instance.lastErrors.keys
            .toList();
      });
      showToast('已补入 ${more.length} 条');
    } catch (e) {
      debugPrint('[LinSearch] 重试失败源异常: $e');
      if (mounted) showToast('重试失败，请稍后再试');
    }
  }

  /// [XY] v0.1.3：搜索结果「可播性着色」总开关。
  ///
  /// ## 为什么默认关闭（真机证据）
  ///
  /// 冷启动后第一次搜索时，落雪源还在懒加载（`LuolinSourceBootstrap` 由首次
  /// `ensureReady()` 触发）。此时 `_prescreenLinResults` 对首屏前 N 条逐个
  /// `resolve(128k)` 必然全失败 —— 真机截图：**整屏 85 条全标红「全源失联」**。
  ///
  /// 用户看到 85 条全红，会以为整个曲库都播不了；而实际上点任何一条都能播
  /// （那时源已就绪）。这是**误报**，比不标更糟：它让「可播性提示」失去可信度。
  ///
  /// 现在的做法：搜索阶段**不预判**，只做后验 —— `PlayerProvider._markLinFailed`
  /// 在真正取链失败时标红，成功时清除（见 `_resolveUrlByXy`）。单一状态源，
  /// 不再有两套互相打架的标记。
  ///
  /// 若将来要恢复：先修「预演前 await ensureReady()」，再打开这个开关。
  /// v0.1.5：已修好根因（预演前等源就绪），重新打开。
  ///
  /// 关掉它的那一版（v0.1.4）是因为冷启动首次搜索会把整屏标红；现在
  /// `_prescreenLinResults` 开头会 `await ensureReady()`，拿不到源就直接放弃预演。
  static const bool kPrescreenColorEnabled = true;

  /// [Luolin] T-056 可播性着色：只探首屏前 N 条，总预算 6s，超出即停。
  /// 目的：让用户一眼看出哪几条点不动，而不是点一次等 10 秒才发现播不了。
  /// 约束：不得写源健康度（搜索阶段的失败不代表源故障），只做本地标注。
  Future<void> _prescreenLinResults(String keywords) async {
    // [XY] v0.1.5：先等落雪源就绪。
    //
    // v0.1.3/v0.1.4 的真机事故：冷启动后首次搜索时源还在懒加载，
    // 预演对首屏前 N 条逐个 resolve 必然全失败 → 整屏 85 条全标红「全源失联」。
    // 现在拿不到源就直接放弃预演：宁可不标，也不给用户「全都不能播」的错觉。
    final ready = await XyPlaybackBridge.instance.ensureReady();
    if (!ready) {
      debugPrint('[LinSearch] 源未就绪，跳过可播性预演（避免误标）');
      return;
    }
    if (!mounted || _currentLinQuery != keywords) return;
    final sw = Stopwatch()..start();
    final idx = SearchInteractionPolicy.prescreenIndexes(_linResults.length);
    for (final i in idx) {
      if (!mounted || _currentLinQuery != keywords) return;
      if (sw.elapsed > SearchInteractionPolicy.prescreenTotalBudget) break;
      if (i >= _linResults.length) break;
      final s = _linResults[i];
      final tag = s.sourceTag;
      final info = s.linMusicInfo;
      if (tag == null || info == null) continue;
      final parts = tag.split(':');
      if (parts.length < 2) continue;
      try {
        // 观测性调用：不改健康度、不写负反馈（否则浏览搜索结果就能把好源熔断）
        final res = await LuolinSourceService.instance.resolve(
          platform: parts[1],
          musicInfo: info,
          quality: '128k',
          songId: s.id,
          chargeFailure: false,
          chargeNegativeFeedback: false,
        );
        if (!mounted || _currentLinQuery != keywords) return;
        if (!res.ok) {
          setState(
            () => _linUnavailable[s.id] = UnplayableReason.fromFailKind(
              res.failure,
            ).label,
          );
        } else if (_linUnavailable.remove(s.id) != null) {
          setState(() {});
        }
      } catch (_) {
        // 着色失败不影响列表（宁可不着色，也不能让搜索页报错）
      }
    }
  }

  /// [XY] v0.1.48：打开落雪歌单的**详情页**（不是直接开播）。
  ///
  /// ## 修正记录
  ///
  /// v0.1.47 首次实现时写成了「拉完曲目直接 playPlaylist」——**逻辑不对**：
  /// 专辑/歌手都是进详情页看列表再自己选，歌单却一点就整单播放，
  /// 与另外两个 TAB 的交互不一致，用户也无法先浏览曲目。
  ///
  /// 现在改为：拉曲目 → 构造 [Playlist] → 打开 [PlaylistPage]。
  /// `PlaylistPage` 拿到 `localSongs` 就直接渲染（不走云端加载），
  /// 于是这个页面天然具备：曲目列表、播放全部、单曲点击、收藏/多选等既有能力。
  ///
  /// 不写任何持久化数据 —— 与「导入歌单」（落盘成 `LocalPlaylistRepository`）区分开。
  Future<void> _openLinPlaylist(String listId, String platform) async {
    if (_openingPlaylist) return;
    setState(() => _openingPlaylist = true);
    try {
      final res = await LinRuntime.instance
          .getPlaylist(platform, listId)
          .timeout(const Duration(seconds: 25));
      if (!mounted) return;
      if (res['ok'] != true) {
        final err = (res['error'] ?? '未知错误').toString();
        _showSnack('打开歌单失败：$err');
        return;
      }
      final data = res['data'];
      final rawList =
          (data is Map ? (data['list'] as List?) : null) ?? const [];
      final songs = <Song>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        songs.add(
          Song(
            id: (item['hash'] ?? item['songmid'] ?? item['id'] ?? '')
                .toString(),
            title: (item['name'] ?? '').toString(),
            artist: (item['singer'] ?? '').toString(),
            album: (item['albumName'] ?? item['album'] ?? '').toString(),
            duration: _parseInterval(item['_interval'] ?? item['interval']),
            isOnline: true,
            artworkUri: item['img']?.toString(),
            sourceTag: 'lin:$platform:$platform',
            linMusicInfo: Map<String, dynamic>.from(item),
          ),
        );
      }
      if (songs.isEmpty) {
        _showSnack('该歌单没有可播放的曲目');
        return;
      }
      final info = (data is Map ? data['info'] : null);
      final listName =
          (info is Map ? (info['name'] ?? info['title']) : null)?.toString() ??
          '歌单';
      final cover = (info is Map ? info['img'] : null)?.toString();
      final author = (info is Map ? info['author'] : null)?.toString();
      if (!mounted) return;
      // 进详情页：曲目列表 + 播放全部 + 单曲点击，与专辑/歌手 TAB 的交互一致。
      AdaptiveNav.openDetail(
        context,
        (_) => PlaylistPage(
          playlist: Playlist(
            id: listId,
            name: listName,
            songCount: songs.length,
            songs: songs,
            artworkUri: cover,
            creator: author,
          ),
          localSongs: songs,
        ),
      );
    } catch (e) {
      if (mounted) _showSnack('打开歌单失败：$e');
    } finally {
      if (mounted) setState(() => _openingPlaylist = false);
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  /// 解析 `mm:ss` 或秒数为 Duration。
  static Duration _parseInterval(Object? v) {
    if (v == null) return Duration.zero;
    if (v is num) return Duration(seconds: v.toInt());
    final parts = v.toString().split(':');
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]) ?? 0;
      final s = int.tryParse(parts[1]) ?? 0;
      return Duration(minutes: m, seconds: s);
    }
    return Duration.zero;
  }

  /// [Luolin] 落雪歌单搜索（并发，带归属词校验防串词）。
  Future<void> _searchLinPlaylists(String keywords) async {
    if (!mounted) return;
    final mark = keywords;
    try {
      final list = await LuolinSearchService.instance.searchPlaylists(keywords);
      if (!mounted || _currentLinQuery != mark) return;
      setState(() => _linPlaylists = list);
    } catch (_) {}
  }

  /// [Luolin] 给无封面的落雪结果并发补取封面（限前12条，避免打爆 WebView）。
  Future<List<Song>> _fillLinArtwork(List<Song> list, String keywords) async {
    final need = <int>[];
    for (var i = 0; i < list.length && need.length < 12; i++) {
      if (list[i].artworkUri == null || list[i].artworkUri!.isEmpty)
        need.add(i);
    }
    if (need.isEmpty) return list;
    final out = List<Song>.from(list);
    await Future.wait(
      need.map((i) async {
        final s = out[i];
        final tag = s.sourceTag;
        final info = s.linMusicInfo;
        if (tag == null || info == null) return;
        final parts = tag.split(':');
        if (parts.length < 2) return;
        try {
          final url = await LinRuntime.instance.getPic(parts[1], info);
          if (url != null && url.isNotEmpty)
            out[i] = s.copyWith(artworkUri: url);
        } catch (_) {}
      }),
    );
    return out;
  }

  /// [Luolin] 双源分段控件：酷狗源 / 落雪源，放在每个类型子页顶部。
  /// [Luolin] 每类型页的包装：顶部双源分段 + 对应源内容。
  Widget _sourceWrapped(_PageKey key, int typeIndex, Widget kugouChild) {
    final useYundu = _sourceTabIndex == 2 && typeIndex == 0;
    final isLin =
        _sourceTabIndex == 1 || (_sourceTabIndex == 2 && typeIndex != 0);
    return Column(
      children: [
        Expanded(
          child: useYundu
              ? _buildYunduSourcePanel(typeIndex)
              : isLin
              ? _buildLinSourcePanel(typeIndex)
              : TvScrollRegion(
                  memoryKey: key.key,
                  horizontalEdge: DpadEdgeBehavior.leave,
                  child: kugouChild,
                ),
        ),
      ],
    );
  }

  Widget _buildYunduSourcePanel(int typeIndex) {
    if (typeIndex == 0) return _buildYunduSongResults();
    return _buildLinSourcePanel(typeIndex);
  }

  /// [Luolin] 二次加工：从落雪歌曲结果聚合专辑（按 albumId 分组去重）。
  /// 注意：这是'与搜索词相关的专辑'，不是落雪原生专辑搜索（vendor 无该能力）。
  List<Map<String, dynamic>> _aggregateLinAlbums() {
    final groups = <String, Map<String, dynamic>>{};
    for (final s in _linResults) {
      final m = s.linMusicInfo;
      if (m == null) continue;
      final albumId = (m['albumId'] ?? '').toString();
      final name = (m['albumName'] ?? s.album).toString().trim();
      if (name.isEmpty) continue;
      final key = albumId.isNotEmpty ? 'id:$albumId' : 'name:$name-${s.artist}';
      final g = groups.putIfAbsent(
        key,
        () => {
          'name': name,
          'artist': s.artist,
          'cover': s.artworkUri,
          'count': 0,
        },
      );
      g['count'] = (g['count'] as int) + 1;
      if ((g['cover'] == null || g['cover'].toString().isEmpty) &&
          s.artworkUri != null)
        g['cover'] = s.artworkUri;
    }
    return groups.values.toList();
  }

  /// [Luolin] 二次加工：从落雪歌曲结果聚合歌手（按 singer 分组去重）。
  List<Map<String, dynamic>> _aggregateLinArtists() {
    final groups = <String, Map<String, dynamic>>{};
    for (final s in _linResults) {
      final name = s.artist.trim();
      if (name.isEmpty) continue;
      final g = groups.putIfAbsent(
        name,
        () => {'name': name, 'count': 0, 'cover': s.artworkUri},
      );
      g['count'] = (g['count'] as int) + 1;
    }
    return groups.values.toList();
  }

  /// [Luolin] 二次加工：歌词页复用落雪歌曲结果（歌词需进播放页查看，
  /// vendor 的 getLyric 需先有歌曲，无'按歌词文本搜歌'能力）。
  List<Song> _aggregateLinLyrics() => List<Song>.from(_linResults);

  /// [Luolin] 落雪源面板：歌曲/歌单用原生搜索；专辑/歌手/歌词为歌曲结果二次加工聚合。
  Widget _buildLinSourcePanel(int typeIndex) {
    final cs = Theme.of(context).colorScheme;
    if (typeIndex == 0) return _buildSongResults();
    if (typeIndex == 3) {
      // [Luolin] 歌单页：落雪 songList.search 全平台支持，真实结果。
      if (_linPlaylists.isEmpty) return _buildNoResult();
      return PinchableGridView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        childAspectRatio: 0.8,
        spacing: AppSpacing.md,
        itemCount: _linPlaylists.length,
        itemBuilder: (context, index) {
          final pl = _linPlaylists[index];
          final listId = (pl['id'] ?? '').toString();
          final platform = (pl['source'] ?? '').toString();
          return _SearchAlbumCard(
            name: (pl['name'] ?? '').toString().replaceAll(
              RegExp(r'<[^>]*>'),
              '',
            ),
            artist:
                '${pl['total'] ?? pl['trackCount'] ?? 0} 首 · ${XySourceLabels.lxTag(platform)}',
            artworkUri: pl['img']?.toString() ?? pl['cover']?.toString(),
            icon: Icons.queue_music,
            // [XY] v0.1.46：歌单卡片此前**完全没有 onTap**，点了没反应 ——
            // 搜索能搜到（194 首 / 635 首），但进不去，这是「摆设」的核心。
            //
            // 现在点击调落雪 `songList.get` 拉完整曲目，直接替换播放队列开播。
            // 不新建页面：`PlaylistPage` 是本地歌单（有增删改），不是在线歌单详情。
            onTap: (listId.isEmpty || platform.isEmpty)
                ? null
                : () => _openLinPlaylist(listId, platform),
          );
        },
      );
    }
    // [XY] v0.1.46 专辑页：**优先酷狗真实搜索**，为空才回退歌曲聚合。
    //
    // 真实结果的卡片可点击进 `AlbumDetailPage`（那里的 `getAlbumDetail`
    // 会拉完整曲目）；聚合结果没有真实 albumId，点进去是残缺的，所以不给点击。
    if (typeIndex == 1) {
      if (_kugouAlbums.isNotEmpty) {
        return PinchableGridView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          childAspectRatio: 0.8,
          spacing: AppSpacing.md,
          itemCount: _kugouAlbums.length,
          itemBuilder: (context, index) {
            final album = _kugouAlbums[index];
            return AlbumCard(
              album: album,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AlbumDetailPage(album: album),
                ),
              ),
            );
          },
        );
      }
      if (_metaSearching) return const Center(child: M3ELoadingIndicator());
      // 回退：歌曲结果聚合（真实接口无结果时至少不空屏）
      final albums = _aggregateLinAlbums();
      if (albums.isEmpty) return _buildNoResult();
      return PinchableGridView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        childAspectRatio: 0.8,
        spacing: AppSpacing.md,
        itemCount: albums.length,
        itemBuilder: (context, index) {
          final a = albums[index];
          return _SearchAlbumCard(
            name: a['name'].toString().replaceAll(RegExp(r'<[^>]*>'), ''),
            artist: '${a['count']} 首 · 落雪聚合',
            artworkUri: a['cover']?.toString(),
            icon: Icons.album,
          );
        },
      );
    }
    // [Luolin] 歌手页：按 singer 聚合。
    // [XY] v0.1.46 歌手页：**优先酷狗真实搜索**，为空才回退聚合。
    //
    // 真实结果可点进 `ArtistDetailPage`（那里有完整专辑/单曲列表）；
    // 聚合结果只有歌手名，没有真实 artistId，点了也进不去。
    if (typeIndex == 2) {
      if (_kugouArtists.isNotEmpty) {
        return ListView.builder(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          itemCount: _kugouArtists.length,
          itemBuilder: (context, index) => ArtistTile(
            artist: _kugouArtists[index],
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ArtistDetailPage(
                  artistId: _kugouArtists[index].id,
                  artistName: _kugouArtists[index].name,
                  avatarUrl: _kugouArtists[index].artworkUri,
                ),
              ),
            ),
          ),
        );
      }
      if (_metaSearching) return const Center(child: M3ELoadingIndicator());
      final artists = _aggregateLinArtists();
      if (artists.isEmpty) return _buildNoResult();
      return ListView.builder(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        itemCount: artists.length,
        itemBuilder: (context, index) {
          final a = artists[index];
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: cs.surfaceContainerHighest,
              child: Icon(Icons.person, size: 20, color: cs.onSurfaceVariant),
            ),
            title: Text(
              a['name'].toString(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${a['count']} 首 · 落雪聚合',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          );
        },
      );
    }
    // [Luolin] 歌词页：复用落雪歌曲结果，歌词需进播放页查看。
    if (typeIndex == 4) {
      final songs = _aggregateLinLyrics();
      if (songs.isEmpty) return _buildNoResult();
      return ListView.builder(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        itemCount: songs.length,
        itemBuilder: (context, index) => SongListItem(
          song: songs[index],
          showDuration: false,
          trailingActions: SongTrailingActions.detailAndMv,
          subtitleOverride: Text(
            '歌词请在播放页查看 · 落雪聚合',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          onTap: () {
            // [XY] v0.1.3：用户点了就清掉这行的旧失败标记（预演失败 ≠ 真的播不了），
            // 真的取链失败会由 PlayerProvider 重新标记。
            if (_linUnavailable.remove(songs[index].id) != null)
              setState(() {});
            context.read<PlayerProvider>().playOnlinePlaylist(songs, index);
          },
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.travel_explore, size: 40, color: cs.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              '落雪源暂无相关内容',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14),
            ),
            const SizedBox(height: 6),
            Text(
              '专辑/歌手/歌词为歌曲结果聚合，受搜索词范围限制',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  void _setSourceTab(int index) {
    if (_sourceTabIndex == index) return;
    final previous = _sourceTabIndex == 2 ? 'yundu' : 'luoxue';
    setState(() => _sourceTabIndex = index);
    XyEvent.log('search.source', {
      'from': previous,
      'to': index == 2 ? 'yundu' : 'luoxue',
      'qh': _queryHash(_query),
    });
  }

  Widget _sourceSwitchButton(
    ColorScheme cs,
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? cs.primaryContainer : cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? cs.primary.withValues(alpha: .35)
                : cs.outlineVariant.withValues(alpha: .45),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _buildSourceSwitcher(ColorScheme cs) {
    // [云渡] 与落雪并列：歌曲页提供「落雪源 / 云渡源」分段，两个源同级展示。
    if (_currentSearchType != 'song') return const SizedBox.shrink();
    final yundu = _sourceTabIndex == 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 5, 16, 5),
      child: Row(
        children: [
          Expanded(
            child: _sourceSwitchButton(
              cs,
              '落雪源',
              !yundu,
              () => _setSourceTab(1),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _sourceSwitchButton(
              cs,
              '云渡源',
              yundu,
              () => _setSourceTab(2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildYunduSongResults() {
    if (_yunduResults.isEmpty) {
      if (_yunduSearching) return const Center(child: M3ELoadingIndicator());
      return _buildNoResult();
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      itemCount: _yunduResults.length,
      itemBuilder: (context, index) {
        final rowSong = _yunduResults[index];
        return SongListItem(
          song: rowSong,
          showDuration: false,
          trailingActions: SongTrailingActions.detailAndMv,
          onTap: () {
            XyEvent.log('search.yundu.play', {
              'qh': _queryHash(_query),
              'song': rowSong.id.length > 8
                  ? rowSong.id.substring(0, 8)
                  : rowSong.id,
              'idx': index,
              'n': _yunduResults.length,
              'src': rowSong.sourceTag ?? '',
            });
            context.read<PlayerProvider>().playOnlinePlaylist(
              _yunduResults,
              index,
            );
          },
        );
      },
    );
  }

  Widget _buildSongResults() {
    final kugouProvider = context.watch<KugouProvider>();
    final cs = Theme.of(context).colorScheme;

    if (kugouProvider.isLoading &&
        (kugouProvider.searchResults?.songs.isEmpty ?? true) &&
        _sourceTabIndex == 0) {
      return const Center(child: M3ELoadingIndicator());
    }
    if (kugouProvider.error != null &&
        (kugouProvider.searchResults?.songs.isEmpty ?? true) &&
        _sourceTabIndex == 0) {
      return _buildErrorState(kugouProvider.error!, () {
        kugouProvider.clearError();
        _performSearchByType(_query, 'song');
      });
    }

    // [Luolin] 双源分段：0=酷狗源（原逻辑），1=落雪源（独立列表）。
    final isLin = _sourceTabIndex == 1;
    List<Song> results;
    if (isLin) {
      results = _showLin ? List<Song>.from(_linResults) : <Song>[];
    } else {
      final searchResults = kugouProvider.searchResults;
      results = (searchResults != null && searchResults.songs.isNotEmpty)
          ? searchResults.songs.map((e) => e.toSong()).toList()
          : <Song>[];
    }

    return Column(
      children: [
        Expanded(
          child: results.isEmpty
              ? (isLin && _linSearching
                    ? const Center(child: M3ELoadingIndicator())
                    : _buildNoResult())
              : NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (!isLin &&
                        notification is ScrollEndNotification &&
                        notification.metrics.pixels >=
                            notification.metrics.maxScrollExtent - 200) {
                      context.read<KugouProvider>().loadMoreSearchResults(
                        type: 'song',
                      );
                    }
                    return false;
                  },
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.sm,
                    ),
                    itemCount:
                        results.length + (isLin && _linSearching ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= results.length)
                        return const Padding(
                          padding: EdgeInsets.all(AppSpacing.md),
                          child: M3ELoadingIndicator(),
                        );
                      final rowSong = results[index];
                      final why = isLin ? _linUnavailable[rowSong.id] : null;
                      return SongListItem(
                        song: rowSong,
                        showDuration: false,
                        trailingActions: SongTrailingActions.detailAndMv,
                        // [Luolin] T-056 着色：探测不可播的直接标原因（灰化保留，不删 R-5）
                        subtitleOverride: why == null
                            ? null
                            : Text(
                                why,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                        onTap: () {
                          context.read<PlayerProvider>().playOnlinePlaylist(
                            results,
                            index,
                          );
                        },
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildLoadMoreRetry(String type) {
    final colorScheme = Theme.of(context).colorScheme;
    void retry() {
      final kugouProvider = context.read<KugouProvider>();
      kugouProvider.clearError();
      kugouProvider.loadMoreSearchResults(type: type);
    }

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      // tv: 重试行单停点。
      child: TvCardFocus(
        onSelect: retry,
        debugLabel: 'search-loadmore-retry',
        child: TextButton(
          onPressed: retry,
          child: Text(
            '加载失败，点击重试',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  /// 歌词搜索结果：按歌词片段搜索到的歌曲列表，每项副标题显示匹配的歌词片段。
  Widget _buildLyricResults() {
    final kugouProvider = context.watch<KugouProvider>();

    if (kugouProvider.isLoading &&
        (kugouProvider.searchResults?.songs.isEmpty ?? true)) {
      return const Center(child: M3ELoadingIndicator());
    }

    if (kugouProvider.error != null &&
        (kugouProvider.searchResults?.songs.isEmpty ?? true)) {
      return _buildErrorState(kugouProvider.error!, () {
        kugouProvider.clearError();
        _performSearchByType(_query, 'lyric');
      });
    }

    final results =
        kugouProvider.searchResults?.songs ?? const <KugouSongDetail>[];

    if (results.isEmpty) {
      return _buildNoResult();
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 200) {
          context.read<KugouProvider>().loadMoreSearchResults(type: 'lyric');
        }
        return false;
      },
      child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              itemCount: results.length,
              itemBuilder: (context, index) {
                final detail = results[index];
                final snippet = detail.lyrics ?? '';
                final song = detail.toSong();
                final cs = Theme.of(context).colorScheme;
                final tt = Theme.of(context).textTheme;
                return SongListItem(
                  song: song,
                  showDuration: false,
                  trailingActions: SongTrailingActions.detailAndMv,
                  // 命中的歌词片段作副标题;命中与否都用 bodySmall + onSurfaceVariant,
                  // 不再用 primary 强调(视觉纪律:列表副标题统一弱化)。
                  subtitleOverride: Text(
                    snippet.isNotEmpty ? snippet : song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  onTap: () {
                    final songs = results.map((e) => e.toSong()).toList();
                    context.read<PlayerProvider>().playOnlinePlaylist(
                      songs,
                      index,
                    );
                  },
                );
              },
            ),
          ),
          if (kugouProvider.isLoading)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: M3ELoadingIndicator(
                constraints: BoxConstraints.tightFor(width: 24, height: 24),
              ),
            ),
          if (kugouProvider.error != null) _buildLoadMoreRetry('lyric'),
        ],
      ),
    );
  }

  /// 输入法还开着时，第一次点大封面卡片只收键盘、不进详情；第二次点击才导航。
  ///
  /// 为什么不让第一次点击直接进详情：这条路径走的是框架 Hero（Tab 内容栈），
  /// 飞行中的封面盒子按**起飞那一刻**的 `navigatorSize` 换算四边
  /// （`heroes.dart:1033`），而本 App 是 `windowSoftInputMode=adjustResize`：
  /// 点下去后输入法随新页面上场收起、窗口高度当场复原，差的那一截键盘高会整段
  /// 加在飞行封面上（真机实测 140 的封面被撑成 436）。先把窗口尺寸稳定下来，
  /// 转场期间高度不再变化，动画才干净。搜索词不会被清掉（只是 unfocus）。
  bool _dismissImeBeforeNavigate() {
    // 两个来源都要判：MediaQuery 的 viewInsets 会被显示缩放换算（ui_density），
    // 平台那份是原始值；真机出现过一方为 0 而键盘仍弹着的情况。
    final double mqInsets = MediaQuery.viewInsetsOf(context).bottom;
    final double platformInsets =
        WidgetsBinding
            .instance
            .platformDispatcher
            .implicitView
            ?.viewInsets
            .bottom ??
        0;
    if (mqInsets <= 0 && platformInsets <= 0) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    return true;
  }

  void _showAlbumDetail(Album album) {
    AdaptiveNav.openDetail(context, (_) => AlbumDetailPage(album: album));
  }

  Widget _buildAlbumResults() {
    final kugouProvider = context.watch<KugouProvider>();

    if (kugouProvider.isLoading &&
        (kugouProvider.searchResults?.albums.isEmpty ?? true)) {
      return const Center(child: M3ELoadingIndicator());
    }

    if (kugouProvider.error != null &&
        (kugouProvider.searchResults?.albums.isEmpty ?? true)) {
      return _buildErrorState(kugouProvider.error!, () {
        kugouProvider.clearError();
        _performSearchByType(_query, 'album');
      });
    }

    final searchResults = kugouProvider.searchResults;
    List<Album> results = [];

    if (searchResults != null && searchResults.albums.isNotEmpty) {
      results = searchResults.albums.map((e) => e.toAlbum()).toList();
    }

    if (results.isEmpty) {
      return _buildNoResult();
    }

    // Hero tag 唯一性防护：专辑 tab 同样分页加载，重叠页会出现重复专辑；同 tag
    // 在同一路由子树出现两次会在转场收集阶段抛 FlutterError。只给每个 id 首次
    // 出现的卡片挂 Hero，空 id 不挂（否则多张空 id 卡互撞）。
    final firstIndexById = <String, int>{};
    for (var i = 0; i < results.length; i++) {
      final id = results[i].id;
      if (id.isEmpty) continue;
      firstIndexById.putIfAbsent(id, () => i);
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 200) {
          context.read<KugouProvider>().loadMoreSearchResults(type: 'album');
        }
        return false;
      },
      child: Column(
        children: [
          Expanded(
            // 用 PinchableGridView 替代固定 2 列的 GridView,
            // Pad 模式下可双指捏合动态调整列数,非 Pad 模式按局部可用宽度自动调整列数
            child: PinchableGridView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              childAspectRatio: 0.8,
              spacing: AppSpacing.md,
              itemCount: results.length,
              itemBuilder: (context, index) {
                final album = results[index];
                final cleanName = album.name.replaceAll(RegExp(r'<[^>]*>'), '');
                final cleanArtist = album.artist.replaceAll(
                  RegExp(r'<[^>]*>'),
                  '',
                );
                return _SearchAlbumCard(
                  name: cleanName,
                  artist: cleanArtist,
                  artworkUri: album.artworkUri,
                  icon: Icons.album,
                  heroTag: firstIndexById[album.id] == index
                      ? albumCoverHeroTag(album.id)
                      : null,
                  onTap: () {
                    if (_dismissImeBeforeNavigate()) return;
                    _showAlbumDetail(album);
                  },
                );
              },
            ),
          ),
          if (kugouProvider.isLoading)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: M3ELoadingIndicator(
                constraints: BoxConstraints.tightFor(width: 24, height: 24),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildArtistResults() {
    final kugouProvider = context.watch<KugouProvider>();

    if (kugouProvider.isLoading &&
        (kugouProvider.searchResults?.artists.isEmpty ?? true)) {
      return const Center(child: M3ELoadingIndicator());
    }

    if (kugouProvider.error != null &&
        (kugouProvider.searchResults?.artists.isEmpty ?? true)) {
      return _buildErrorState(kugouProvider.error!, () {
        kugouProvider.clearError();
        _performSearchByType(_query, 'artist');
      });
    }

    final searchResults = kugouProvider.searchResults;
    List<KugouArtistBrief> results = [];

    if (searchResults != null && searchResults.artists.isNotEmpty) {
      results = searchResults.artists;
    }

    if (results.isEmpty) {
      return _buildNoResult();
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 200) {
          context.read<KugouProvider>().loadMoreSearchResults(type: 'artist');
        }
        return false;
      },
      child: Column(
        children: [
          Expanded(
            // 歌手是卡片型结果:手机竖屏(<600)单列,变宽后铺成多列横向卡片(计划 ⑥)。
            child: AdaptiveContentGrid(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              targetExtent: 380,
              childAspectRatio: 3.5,
              spacing: AppSpacing.sm,
              minColumns: 2,
              maxColumns: 3,
              itemCount: results.length,
              itemBuilder: (context, index) {
                final artist = results[index];
                return ListTile(
                  leading: _ArtistAvatar(
                    artistId: artist.id,
                    avatarUrl: artist.avatarUrl,
                    size: 48,
                  ),
                  title: Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    AdaptiveNav.openDetail(
                      context,
                      (_) => ArtistDetailPage(
                        artistId: artist.id,
                        artistName: artist.name,
                        avatarUrl: artist.avatarUrl,
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (kugouProvider.isLoading)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: M3ELoadingIndicator(
                constraints: BoxConstraints.tightFor(width: 24, height: 24),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPlaylistResults() {
    final kugouProvider = context.watch<KugouProvider>();

    if (kugouProvider.isLoading &&
        (kugouProvider.searchResults?.playlists.isEmpty ?? true)) {
      return const Center(child: M3ELoadingIndicator());
    }

    if (kugouProvider.error != null &&
        (kugouProvider.searchResults?.playlists.isEmpty ?? true)) {
      return _buildErrorState(kugouProvider.error!, () {
        kugouProvider.clearError();
        _performSearchByType(_query, 'special');
      });
    }

    final searchResults = kugouProvider.searchResults;
    List<KugouPlaylistBrief> results = [];

    if (searchResults != null && searchResults.playlists.isNotEmpty) {
      results = searchResults.playlists;
    }

    if (results.isEmpty) {
      return _buildNoResult();
    }

    // Hero tag 唯一性防护：同一子树重复 tag 在转场收集阶段抛 FlutterError
    // （heroes.dart _allHeroesFor 的 assert）。搜索结果可能因分页重叠出现
    // 重复歌单，只给每个 id 的首次出现挂 Hero。
    final firstIndexById = <String, int>{};
    for (var i = 0; i < results.length; i++) {
      firstIndexById.putIfAbsent(
        results[i].globalCollectionId ?? results[i].id,
        () => i,
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 200) {
          context.read<KugouProvider>().loadMoreSearchResults(type: 'special');
        }
        return false;
      },
      child: Column(
        children: [
          Expanded(
            // 用 PinchableGridView 替代固定 2 列的 GridView，
            // Pad 模式下可双指捏合动态调整列数，非 Pad 模式按局部可用宽度自动调整列数
            child: PinchableGridView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              childAspectRatio: 0.8,
              spacing: AppSpacing.md,
              itemCount: results.length,
              itemBuilder: (context, index) {
                final pl = results[index];
                final cleanName = pl.name.replaceAll(RegExp(r'<[^>]*>'), '');
                final plId = pl.globalCollectionId ?? pl.id;
                return _SearchAlbumCard(
                  name: cleanName,
                  artist: pl.songCount > 0 ? '${pl.songCount} 首歌曲' : '',
                  artworkUri: pl.coverUrl,
                  icon: Icons.queue_music,
                  heroTag: firstIndexById[plId] == index
                      ? playlistCoverHeroTag(plId)
                      : null,
                  onTap: () {
                    // 与专辑 tab 同一口径：输入法没收起时第一下只收键盘（见
                    // [_dismissImeBeforeNavigate]）。
                    if (_dismissImeBeforeNavigate()) return;
                    AdaptiveNav.openDetail(
                      context,
                      (_) => PlaylistPage(playlist: pl.toPlaylist()),
                    );
                  },
                );
              },
            ),
          ),
          if (kugouProvider.isLoading)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: M3ELoadingIndicator(
                constraints: BoxConstraints.tightFor(width: 24, height: 24),
              ),
            ),
          if (kugouProvider.error != null) _buildLoadMoreRetry('special'),
        ],
      ),
    );
  }

  /// 云盘歌曲加载上限,与 [CloudMusicPage] 对齐。
  static const int _maxCloudSongs = 6000;

  /// 加载云盘歌曲列表（仅进入云盘 tab 时按需调用一次）。
  /// 分页拉取最多 [_maxCloudSongs] 首，加载完成后由 [_query] 在 [_filteredCloudSongs] 中过滤。
  Future<void> _loadCloudSongsForSearch() async {
    if (_cloudLoading) return;
    setState(() {
      _cloudLoading = true;
      _cloudError = null;
    });
    try {
      final api = KugouApiClient();
      if (!api.isLoggedIn) {
        setState(() {
          _cloudLoading = false;
          _cloudError = '请先登录';
        });
        return;
      }
      const int pageSize = 100;
      const int maxPages = (_maxCloudSongs + pageSize - 1) ~/ pageSize;
      final songs = <Song>[];
      for (int page = 1; page <= maxPages; page++) {
        final result = await api.getUserCloud(page: page, pagesize: pageSize);
        if (!mounted) return;
        if (result == null) {
          if (page == 1) {
            setState(() {
              _cloudLoading = false;
              _cloudError = '加载失败，请稍后重试';
            });
            return;
          }
          break;
        }
        final data = result['data'];
        List<dynamic>? list;
        if (data is List) {
          list = data;
        } else if (data is Map<String, dynamic>) {
          list = data['info'] as List<dynamic>?;
          list ??= data['list'] as List<dynamic>?;
        }
        if (list == null || list.isEmpty) break;
        for (final e in list) {
          if (e is Map<String, dynamic>) {
            final song = mapCloudApiItemToSong(e);
            if (song.id.isNotEmpty) songs.add(song);
          }
        }
        if (songs.length >= _maxCloudSongs) {
          songs.removeRange(_maxCloudSongs, songs.length);
          break;
        }
        if (list.length < pageSize) break;
      }
      setState(() {
        _cloudSongs = songs;
        _cloudLoaded = true;
        _cloudLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _cloudLoading = false;
          _cloudError = '加载失败：$e';
        });
      }
    }
  }

  /// 根据 [_query] 内存过滤已加载的云盘歌曲（title/artist 子串、不区分大小写）。
  List<Song> get _filteredCloudSongs {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _cloudSongs;
    return _cloudSongs.where((s) {
      return s.title.toLowerCase().contains(q) ||
          s.artist.toLowerCase().contains(q);
    }).toList();
  }

  /// 云盘结果页。**当前未被挂载**（搜索页「云盘」tab 已下线，2026-10-10），
  /// 连同 [_loadCloudSongsForSearch] / [_filteredCloudSongs] 整套保留备用，
  /// 避免将来要恢复时重写；云盘入口仍在「我的 → 云盘」。
  // ignore: unused_element
  Widget _buildCloudResults() {
    if (_cloudLoading) {
      return const Center(child: M3ELoadingIndicator());
    }
    if (_cloudError != null) {
      return _buildErrorState(_cloudError!, _loadCloudSongsForSearch);
    }
    if (!_cloudLoaded) {
      // 极端情况：未搜索过就跳到云盘 tab —— 主动触发加载
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_cloudLoaded && !_cloudLoading) {
          _loadCloudSongsForSearch();
        }
      });
      return const Center(child: M3ELoadingIndicator());
    }
    final results = _filteredCloudSongs;
    if (results.isEmpty) {
      return _buildNoResult();
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      itemCount: results.length,
      itemBuilder: (context, index) {
        return SongListItem(
          song: results[index],
          onTap: () {
            // 必须用 playCloudPlaylist 走 /user/cloud/url 解析
            context.read<PlayerProvider>().playCloudPlaylist(results, index);
          },
          onMoreTap: () {},
        );
      },
    );
  }

  Widget _buildErrorState(String error, VoidCallback onRetry) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 48, color: colorScheme.outline),
            const Gap(AppSpacing.md),
            Text(
              '搜索失败',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(color: colorScheme.onSurface),
            ),
            const Gap(AppSpacing.sm),
            Text(
              error,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const Gap(AppSpacing.lg),
            FilledButton.tonal(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  Widget _buildNoResult() {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_off, size: 48, color: colorScheme.outline),
          const Gap(AppSpacing.md),
          Text(
            '未找到相关结果',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const Gap(AppSpacing.lg),
          // 无结果时的下一步引导:清空输入并聚焦搜索框,回到空态重新输入。
          FilledButton.tonal(
            onPressed: () {
              _suggestDebounce?.cancel();
              _searchController.clear();
              setState(() {});
              _searchFocusNode.requestFocus();
            },
            child: const Text('换个关键词'),
          ),
        ],
      ),
    );
  }
}

/// 搜索结果列表中的歌手头像：搜索接口通常不返回头像 URL，
/// 这里用 getArtistDetail 接口异步补全。
class _ArtistAvatar extends StatefulWidget {
  final String artistId;
  final String? avatarUrl;
  final double size;

  const _ArtistAvatar({required this.artistId, this.avatarUrl, this.size = 48});

  @override
  State<_ArtistAvatar> createState() => _ArtistAvatarState();
}

class _ArtistAvatarState extends State<_ArtistAvatar> {
  /// 已处理过头像解析的 artistId(成功/失败都记):列表滚动会反复重建同一
  /// 歌手行,进程级去重,失败不重试、成功不重复打详情接口。
  static final Set<String> _resolvedAvatarIds = <String>{};

  String? _resolvedUrl;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.avatarUrl != null && widget.avatarUrl!.isNotEmpty) {
      // 搜索接口已经带了头像,直接用
      _resolvedUrl = _fixUrl(widget.avatarUrl);
      _loading = false;
    } else {
      _resolveAvatar();
    }
  }

  Future<void> _resolveAvatar() async {
    final id = widget.artistId;
    if (id.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    // 并发/重建去重:add 失败说明该 id 已处理过(含失败),不再发请求。
    if (!_resolvedAvatarIds.add(id)) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final detail = await KugouApiClient().getArtistDetail(id);
      if (!mounted) return;
      final url = _fixUrl(detail?.avatarUrl);
      setState(() {
        _resolvedUrl = url;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String? _fixUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http://')) {
      return url.replaceFirst('http://', 'https://');
    }
    return url;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final size = widget.size;

    Widget placeholder() => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.person,
        color: colorScheme.onSurfaceVariant,
        size: size * 0.5,
      ),
    );

    if (_loading) {
      return SizedBox(width: size, height: size, child: placeholder());
    }

    final url = _resolvedUrl;
    if (url == null) return placeholder();

    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: url,
        memCacheWidth: 144,
        memCacheHeight: 144,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, _) => placeholder(),
        errorWidget: (_, _, _) => placeholder(),
      ),
    );
  }
}

class _SearchAlbumCard extends StatelessWidget {
  final String name;
  final String artist;
  final String? artworkUri;
  final IconData icon;
  final VoidCallback? onTap;

  /// 非空时封面参与封面连贯过渡；歌单 tab 用 playlistCoverHeroTag、
  /// 专辑 tab 用 albumCoverHeroTag（两个命名空间互斥，见各自注释）。
  final String? heroTag;

  const _SearchAlbumCard({
    required this.name,
    required this.artist,
    this.artworkUri,
    this.icon = Icons.album,
    this.onTap,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final card = ClipRRect(
      borderRadius: AppRadius.mdAll,
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: colorScheme.surfaceContainerLow,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _coverImage(colorScheme)),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.sm,
                  AppSpacing.sm,
                  AppSpacing.sm,
                  AppSpacing.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                    if (artist.isNotEmpty) ...[
                      const Gap(AppSpacing.xxs),
                      Text(
                        artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // tv: 专辑/歌单卡片单停点（OK = 原 onTap）。
    return TvCardFocus(
      onSelect: onTap,
      debugLabel: 'search-album-card',
      child: card,
    );
  }

  Widget _coverImage(ColorScheme colorScheme) {
    final Widget image = artworkUri != null
        ? CachedNetworkImage(
            imageUrl: artworkUri!,
            memCacheWidth: 540,
            memCacheHeight: 540,
            fit: BoxFit.cover,
            width: double.infinity,
            placeholder: (_, _) => _buildPlaceholder(colorScheme),
            errorWidget: (_, _, _) => _buildPlaceholder(colorScheme),
          )
        : _buildPlaceholder(colorScheme);
    if (heroTag == null) return image;
    // 卡片外层 ClipRRect(mdAll) 圆整卡四角，封面区只占卡片上部——可见圆角
    // 仅上两角。hero 圆角与之对齐，飞行起点才与静止封面逐像素重合。
    return PlaylistCoverHero(
      tag: heroTag!,
      radius: const BorderRadius.vertical(top: Radius.circular(AppRadius.md)),
      child: image,
    );
  }

  Widget _buildPlaceholder(ColorScheme colorScheme) {
    return Container(
      width: double.infinity,
      color: colorScheme.surfaceContainerHighest,
      child: Icon(icon, size: 40, color: colorScheme.onSurfaceVariant),
    );
  }
}

/// [Luolin] 双源分段 pinned sliver delegate（滑动置顶）。
class _SourceSwitcherDelegate extends SliverPersistentHeaderDelegate {
  _SourceSwitcherDelegate({required this.child});
  final Widget child;
  static const double kHeight = 48;
  @override
  double get minExtent => kHeight;
  @override
  double get maxExtent => kHeight;
  @override
  bool shouldRebuild(covariant _SourceSwitcherDelegate old) =>
      child != old.child;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final cs = Theme.of(context).colorScheme;
    return Container(color: cs.surface, child: child);
  }
}

class _TabBarDelegate extends SliverPersistentHeaderDelegate {
  final TabBar tabBar;

  /// 启用壁纸时让页面底层背景直接透出。
  final bool useBackgroundImage;

  _TabBarDelegate({required this.tabBar, required this.useBackgroundImage});

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  bool shouldRebuild(covariant _TabBarDelegate oldDelegate) {
    return tabBar != oldDelegate.tabBar ||
        useBackgroundImage != oldDelegate.useBackgroundImage;
  }

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    if (!useBackgroundImage) {
      return Container(color: colorScheme.surface, child: tabBar);
    }
    return tabBar;
  }
}
