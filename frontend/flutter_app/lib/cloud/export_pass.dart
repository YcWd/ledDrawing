import 'dart:async';
import 'dart:io';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/cloud_projects.dart';
import '../settings/screen.dart';
import '../widgets/controls.dart';

/// An unsaved record keeps the same ID when it is first written to the cloud.
class ExportDraft {
  String? _owner, _id;

  String idFor(String owner) {
    if (_owner != owner) {
      _owner = owner;
      _id = null;
    }
    return _id ??= CloudProject.newId();
  }

  void reset() => _id = null;
}

class ExportPass {
  ExportPass(this.cloud);

  final CloudProjects cloud;
  final _clock = Stopwatch()..start();
  final _deadlines =
      <(String, PassRecordType, String), ({int elapsed, int wall})>{};

  ({int elapsed, int wall}) get _now => (
    elapsed: _clock.elapsedMilliseconds,
    wall: DateTime.now().millisecondsSinceEpoch,
  );

  bool _before(({int elapsed, int wall})? deadline) {
    if (deadline == null) return false;
    final now = _now;
    return now.elapsed < deadline.elapsed && now.wall < deadline.wall;
  }

  Future<bool> authorize(
    BuildContext context, {
    required PassRecordType type,
    required String Function(String owner) recordId,
    required bool Function() isCurrent,
    required String action,
    required String scope,
    String? sourceProjectId,
  }) async {
    if (cloud.userId == null) {
      await showAppDialog<void>(
        context: context,
        builder: (_) => AccountDialog(cloud: cloud),
      );
    }
    final owner = cloud.userId;
    if (owner == null || !context.mounted || !isCurrent()) return false;

    final id = recordId(owner);
    final key = (owner, type, id);
    var accountChanged = false;
    void onOwnerChanged() => accountChanged = true;
    bool current() =>
        context.mounted &&
        !accountChanged &&
        isCurrent() &&
        recordId(owner) == id;
    bool remember(PassAccess access, ({int elapsed, int wall}) requestStarted) {
      final remaining = access.remainingMilliseconds;
      final deadline = (
        elapsed: requestStarted.elapsed + remaining,
        wall: requestStarted.wall + remaining,
      );
      if (_before(deadline)) {
        _deadlines[key] = deadline;
        return current();
      }
      _deadlines.remove(key);
      return false;
    }

    cloud.owner.addListener(onOwnerChanged);
    try {
      var started = _now;
      var access = await cloud.passAccess(
        type,
        id,
        sourceProjectId: sourceProjectId,
      );
      if (!current()) return false;
      if (remember(access, started)) return true;

      if (access.canClaimGift) {
        try {
          started = _now;
          access = await cloud.activatePass(
            type,
            id,
            requestKey: CloudProject.newId(),
            allowCharge: false,
            sourceProjectId: sourceProjectId,
          );
          if (remember(access, started)) return true;
          if (!current()) return false;
        } on CloudError catch (error) {
          if (error.code != 'CHARGE_REQUIRED') rethrow;
          started = _now;
          access = await cloud.passAccess(
            type,
            id,
            sourceProjectId: sourceProjectId,
          );
          if (!current()) return false;
          if (remember(access, started)) return true;
        }
      }

      if (access.balance == 0) {
        throw const CloudError(409, 'INSUFFICIENT_CREDITS');
      }
      if (!context.mounted || !current()) return false;
      final confirmed = await showAppDialog<bool>(
        context: context,
        builder: (dialog) => AppDialog(
          title: Text('$action · 消耗 1 次'),
          content: Text(
            '剩余 ${access.balance} 次。确认后，2 小时内可对当前记录重复$scope。'
            '${type == PassRecordType.drawing ? '\n关联报价可领取赠送权益。' : ''}',
          ),
          actions: [
            FButton(
              variant: .outline,
              onPress: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FButton(
              onPress: () => Navigator.pop(dialog, true),
              child: const Text('消耗 1 次'),
            ),
          ],
        ),
      );
      if (confirmed != true || !current()) return false;

      started = _now;
      access = await cloud.activatePass(
        type,
        id,
        requestKey: CloudProject.newId(),
        allowCharge: true,
        sourceProjectId: sourceProjectId,
      );
      if (remember(access, started)) return true;
      throw const CloudError(409, 'WINDOW_EXPIRED');
    } on Exception catch (error) {
      if (!context.mounted || !isCurrent()) return false;
      if (accountChanged) {
        if (error is! CloudError || error.status != 401) return false;
      } else if (!current()) {
        return false;
      }
      if (error is IOException || error is TimeoutException) {
        if (_before(_deadlines[key])) return true;
      }
      showAppToast(context, exportPassError(error), error: true);
      return false;
    } finally {
      cloud.owner.removeListener(onOwnerChanged);
    }
  }
}

String exportPassError(Object error) => switch (error) {
  // 购买入口尚未上线，只说明次数不足。
  CloudError(code: 'INSUFFICIENT_CREDITS') => '导出次数不足。',
  CloudError(code: 'RECORD_NOT_FOUND' || 'RECORD_CONFLICT') =>
    '记录已变更，请重新打开后再导出。',
  CloudError(code: 'WINDOW_EXPIRED' || 'ENTITLEMENT_REQUIRED') =>
    '导出权益已到期，请重新开通。',
  CloudError(status: 401) => '登录已失效，请重新登录后导出。',
  IOException() || TimeoutException() => '请联网检查导出权益后重试。',
  _ => '无法检查导出权益，请重试。',
};
