import 'dart:async';

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/core/store/local_store.dart';
import 'package:THLRedLook/models/catalog/models.dart';

/// 打开 App 后自动检查追剧列表有没有新集/新季（本地完成，无需登录）。
///
/// 对每部未标记"已看"的追剧重新拉取详情，交给 [LocalStore.refreshDrama]
/// 合并，集数增加后 FollowState 会自动出现「N 集更新」。
class FollowUpdateChecker {
  FollowUpdateChecker._();

  static DateTime? _lastRun;
  static bool _running = false;

  /// 返回本次检查中新出现更新的剧名（可能为空）。
  static Future<List<String>> run(
    AppRepository repository,
    LocalStore store, {
    Duration minInterval = const Duration(minutes: 20),
    int limit = 40,
  }) async {
    if (_running) return const [];
    final last = _lastRun;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      return const [];
    }
    _running = true;
    _lastRun = DateTime.now();
    try {
      final before = <String>{
        for (final d in store.favorites)
          if (store.following(d.id)?.hasUpdates == true) d.id,
      };
      final targets = store.favorites.where((drama) {
        final state = store.following(drama.id);
        if (state == null || state.manuallyWatched) return false;
        return drama.source.isNotEmpty;
      }).take(limit).toList();

      var next = 0;
      Future<void> worker() async {
        while (true) {
          if (next >= targets.length) return;
          final drama = targets[next++];
          try {
            final detail = await repository
                .detail(drama)
                .timeout(const Duration(seconds: 15));
            await store.refreshDrama(_withEpisodes(detail));
          } catch (_) {
            // 单部失败不影响其他
          }
        }
      }

      await Future.wait([for (var i = 0; i < 3; i++) worker()]);

      final titles = <String>[];
      for (final d in store.favorites) {
        if (store.following(d.id)?.hasUpdates == true &&
            !before.contains(d.id)) {
          titles.add(d.title);
        }
      }
      return titles;
    } finally {
      _running = false;
    }
  }

  /// 详情里的集数以实际章节数为准。
  static Drama _withEpisodes(DramaDetail detail) {
    final count = detail.episodes.length;
    if (count > detail.drama.episodes) {
      return Drama.fromJson({...detail.drama.toJson(), 'episodes': count});
    }
    return detail.drama;
  }
}
