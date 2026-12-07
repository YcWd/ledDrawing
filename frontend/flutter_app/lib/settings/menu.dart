import 'dart:typed_data';

import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'avatar.dart';

class SettingsMenu extends StatelessWidget {
  const SettingsMenu({
    super.key,
    required this.username,
    this.avatar,
    required this.version,
    required this.open,
    required this.onOpenChange,
    required this.onAccount,
    required this.onAppearance,
    required this.onQuoteCatalog,
    required this.onShortcuts,
    required this.onAbout,
    required this.onCheckUpdate,
    this.onSignOut,
  });

  final String? username;
  final Uint8List? avatar;
  final String version;
  final bool open;
  final ValueChanged<bool> onOpenChange;
  final VoidCallback onAccount,
      onAppearance,
      onQuoteCatalog,
      onShortcuts,
      onAbout;
  final VoidCallback? onCheckUpdate, onSignOut;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final name = username ?? '登录账号';
    return FPopover(
      control: .lifted(shown: open, onChange: onOpenChange),
      childAnchor: AlignmentDirectional.topStart,
      popoverAnchor: AlignmentDirectional.bottomStart,
      spacing: const .spacing(6),
      style: .delta(
        decoration: .shapeDelta(
          color: colors.muted,
          shape: RoundedSuperellipseBorder(
            side: BorderSide(color: colors.border),
            borderRadius: BorderRadius.circular(16),
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: colors.brightness == Brightness.dark ? .28 : .12,
              ),
              blurRadius: 22,
              offset: const Offset(0, 6),
            ),
          ],
        ),
      ),
      child: Tooltip(
        message: '设置菜单',
        child: FButton.raw(
          onPress: () => onOpenChange(!open),
          semanticsLabel: '设置菜单',
          selected: open,
          variant: open ? .secondary : .ghost,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: AccountAvatar(username: username, bytes: avatar, size: 28),
            ),
          ),
        ),
      ),
      popoverBuilder: (context, _) => SizedBox(
        key: const ValueKey('settings-popover'),
        width: 316,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              _surface(
                context,
                FButton.raw(
                  variant: .ghost,
                  semanticsLabel: '个人中心',
                  onPress: onAccount,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      spacing: 12,
                      children: [
                        AccountAvatar(
                          username: username,
                          bytes: avatar,
                          size: 42,
                        ),
                        Expanded(child: _name(context, name)),
                        Icon(
                          TablerIcons.chevron_right,
                          size: 16,
                          color: colors.mutedForeground,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              _surface(
                context,
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _entry(
                        '外观',
                        TablerIcons.palette,
                        onAppearance,
                        trailing: Icon(
                          TablerIcons.chevron_right,
                          size: 14,
                          color: colors.mutedForeground,
                        ),
                      ),
                      _entry(
                        '自定义品牌及模组',
                        TablerIcons.list_details,
                        onQuoteCatalog,
                      ),
                      _entry('快捷键设置', TablerIcons.keyboard, onShortcuts),
                      _entry('关于屏构', TablerIcons.info_circle, onAbout),
                      _entry(
                        '检查更新',
                        TablerIcons.arrow_up_circle,
                        onCheckUpdate,
                        trailing: Text(
                          'v$version',
                          style: TextStyle(color: colors.mutedForeground),
                        ),
                      ),
                      if (onSignOut != null) ...[
                        const FDivider(),
                        _entry('退出登录', TablerIcons.logout, onSignOut),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _name(BuildContext context, String text) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: context.theme.typography.body.md.copyWith(
      color: context.theme.colors.foreground,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _surface(BuildContext context, Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.theme.colors.card,
      borderRadius: BorderRadius.circular(10),
    ),
    child: child,
  );

  Widget _entry(
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    Widget? trailing,
  }) => FButton(
    variant: .ghost,
    onPress: onPressed,
    mainAxisAlignment: MainAxisAlignment.start,
    prefix: Icon(icon, size: 17),
    suffix: trailing,
    child: Expanded(child: Text(label)),
  );
}
