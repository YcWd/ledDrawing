import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/window_controls.dart';
import '../theme.dart';
import 'controls.dart';

class WorkbenchContent extends StatelessWidget {
  const WorkbenchContent({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
    child: FCard(clipBehavior: Clip.antiAlias, child: child),
  );
}

class WorkbenchChrome extends InheritedWidget {
  const WorkbenchChrome({
    super.key,
    required this.windowButtons,
    required this.sidebarCollapsed,
    required this.onToggleSidebar,
    this.onBack,
    this.onForward,
    required super.child,
  });

  final Widget? windowButtons;
  final bool sidebarCollapsed;
  final VoidCallback onToggleSidebar;
  final VoidCallback? onBack;
  final VoidCallback? onForward;

  static WorkbenchChrome? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkbenchChrome>();

  Widget navigation({bool sidebarAvailable = false, bool spread = false}) =>
      Row(
        mainAxisSize: spread ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (sidebarAvailable)
            AppIconButton(
              icon: sidebarCollapsed
                  ? FLucideIcons.panelLeftOpen
                  : FLucideIcons.panelLeftClose,
              tooltip: sidebarCollapsed ? '展开侧栏' : '折叠侧栏',
              onPress: onToggleSidebar,
            ),
          if (spread) const Spacer(),
          AppIconButton(
            icon: FLucideIcons.chevronLeft,
            tooltip: '后退',
            onPress: onBack,
          ),
          AppIconButton(
            icon: FLucideIcons.chevronRight,
            tooltip: '前进',
            onPress: onForward,
          ),
        ],
      );

  @override
  bool updateShouldNotify(WorkbenchChrome oldWidget) =>
      windowButtons != oldWidget.windowButtons ||
      sidebarCollapsed != oldWidget.sidebarCollapsed ||
      onToggleSidebar != oldWidget.onToggleSidebar ||
      onBack != oldWidget.onBack ||
      onForward != oldWidget.onForward;
}

enum WorkbenchNavigation { always, whenSidebarCollapsed }

class WorkbenchBar extends StatelessWidget {
  const WorkbenchBar({
    super.key,
    required this.child,
    this.bottom = false,
    this.background,
    this.windowToolbar = false,
    this.navigation,
  });

  final Widget child;
  final bool bottom;
  final Color? background;
  final bool windowToolbar;
  final WorkbenchNavigation? navigation;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final edge = BorderSide(color: colors.border);
    final window = WindowControls.instance;
    final chrome = WorkbenchChrome.maybeOf(context);
    final buttons = windowToolbar ? chrome?.windowButtons : null;
    final navigationControls = switch (navigation) {
      WorkbenchNavigation.always => chrome?.navigation(),
      WorkbenchNavigation.whenSidebarCollapsed
          when chrome?.sidebarCollapsed ?? false =>
        chrome?.navigation(sidebarAvailable: true),
      _ => null,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background ?? colors.card,
        border: bottom ? Border(top: edge) : Border(bottom: edge),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            if (!bottom && window.isDesktop)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: window.toggleMaximize,
                  onPanStart: (_) => window.startDrag(),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: buttons == null && navigationControls == null
                    ? child
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth < 360) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    ?navigationControls,
                                    const Spacer(),
                                    ?buttons,
                                  ],
                                ),
                                child,
                              ],
                            );
                          }
                          return Row(
                            spacing: 8,
                            children: [
                              ?navigationControls,
                              Expanded(child: child),
                              ?buttons,
                            ],
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WorkbenchSidebar extends StatelessWidget {
  const WorkbenchSidebar({
    super.key,
    required this.title,
    required this.width,
    required this.child,
    this.trailing = false,
    this.padding = const EdgeInsets.all(12),
  });

  final String title;
  final double width;
  final Widget child;
  final bool trailing;
  final EdgeInsetsGeometry padding;

  static const _navigationHeight = 36.0;
  static const _titleHeight = 32.0;
  static const logoSize = 28.0;
  static const logoTop = _navigationHeight + (_titleHeight - logoSize) / 2;

  static double widthFor(double width) => (width * .26).clamp(208, 288);

  @override
  Widget build(BuildContext context) {
    final chrome = WorkbenchChrome.maybeOf(context);
    final colors = context.theme.colors;
    final background = WorkbenchColors.of(context).sidebar;
    final window = WindowControls.instance;
    return Visibility(
      visible: trailing || !(chrome?.sidebarCollapsed ?? false),
      maintainState: true,
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            border: trailing
                ? Border(left: BorderSide(color: colors.border))
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (trailing)
                WorkbenchBar(
                  background: background,
                  child: SectionHeading(title),
                )
              else ...[
                SizedBox(
                  height: _navigationHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (window.isDesktop)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onDoubleTap: window.toggleMaximize,
                          onPanStart: (_) => window.startDrag(),
                        ),
                      if (chrome != null)
                        Padding(
                          padding: EdgeInsets.only(
                            left: window.isMac ? 32 : 12,
                            right: 8,
                          ),
                          child: chrome.navigation(
                            sidebarAvailable: true,
                            spread: true,
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    height: _titleHeight,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SectionHeading(title),
                    ),
                  ),
                ),
              ],
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  padding: padding,
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
