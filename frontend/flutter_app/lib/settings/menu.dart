import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

class SettingsMenu extends StatelessWidget {
  const SettingsMenu({
    super.key,
    required this.username,
    required this.version,
    required this.open,
    required this.onOpenChange,
    required this.onAccount,
    required this.onAppearance,
    required this.onAbout,
    required this.onCheckUpdate,
    this.onSignOut,
  });

  final String? username;
  final String version;
  final bool open;
  final ValueChanged<bool> onOpenChange;
  final VoidCallback onAccount, onAppearance, onAbout;
  final VoidCallback? onCheckUpdate, onSignOut;

  Widget _avatar(BuildContext context, double size) {
    final colors = context.theme.colors;
    final name = username?.trim();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondary,
        shape: BoxShape.circle,
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: name == null || name.isEmpty
              ? Icon(TablerIcons.user, size: size * .52, color: colors.primary)
              : Text(
                  name.characters.first.toUpperCase(),
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: size * .42,
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FPopover(
    control: .lifted(shown: open, onChange: onOpenChange),
    childAnchor: AlignmentDirectional.topStart,
    popoverAnchor: AlignmentDirectional.bottomStart,
    spacing: const .spacing(8),
    offset: const Offset(2, 0),
    child: Tooltip(
      message: '设置菜单',
      child: FButton.raw(
        onPress: () => onOpenChange(!open),
        selected: open,
        semanticsLabel: '设置菜单',
        variant: .ghost,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: _avatar(context, 32),
        ),
      ),
    ),
    popoverBuilder: (context, _) {
      final colors = context.theme.colors;
      return SizedBox(
        width: 260,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              FButton.raw(
                variant: .secondary,
                semanticsLabel: '个人中心',
                onPress: onAccount,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    spacing: 10,
                    children: [
                      _avatar(context, 38),
                      Expanded(
                        child: Text(
                          username ?? '登录账号',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.theme.typography.body.md.copyWith(
                            color: colors.foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        TablerIcons.chevron_right,
                        size: 16,
                        color: colors.mutedForeground,
                      ),
                    ],
                  ),
                ),
              ),
              _entry(context, '外观', TablerIcons.palette, onAppearance),
              _entry(
                context,
                '检查更新',
                TablerIcons.arrow_up_circle,
                onCheckUpdate,
                trailing: Text(
                  'v$version',
                  style: TextStyle(color: colors.mutedForeground),
                ),
              ),
              _entry(context, '关于屏构', TablerIcons.info_circle, onAbout),
              if (onSignOut != null) ...[
                const FDivider(),
                _entry(context, '退出登录', TablerIcons.logout, onSignOut),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _entry(
    BuildContext context,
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
