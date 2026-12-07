import 'dart:ui' show lerpDouble;

import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../services/window_controls.dart';
import '../theme.dart';
import 'controls.dart';

class WorkbenchContent extends StatelessWidget {
  const WorkbenchContent({
    super.key,
    required this.child,
    this.windowInset = 8,
  });

  static const _sidebarInset = 4.0;

  final Widget child;
  final double windowInset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      _sidebarInset,
      windowInset,
      windowInset,
      windowInset,
    ),
    child: FCard(clipBehavior: Clip.antiAlias, child: child),
  );
}

class WorkbenchChrome extends InheritedWidget {
  const WorkbenchChrome({
    super.key,
    required this.railWidth,
    required this.sidebarWidth,
    required this.sidebarProgress,
    required this.windowButtons,
    required this.sidebarCollapsed,
    required this.onToggleSidebar,
    this.onBack,
    this.onForward,
    required super.child,
  });

  final double railWidth;
  static const accountFooterHeight = 48.0;
  final double sidebarWidth;
  final double sidebarProgress;
  final Widget? windowButtons;
  final bool sidebarCollapsed;
  final VoidCallback onToggleSidebar;
  final VoidCallback? onBack;
  final VoidCallback? onForward;

  static WorkbenchChrome? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkbenchChrome>();

  bool get hasSidebar => sidebarWidth > 0;

  double get sidebarExtent => sidebarWidth * sidebarProgress;

  // AppKit draws the native window buttons over the Flutter surface.
  double get navigationStart => WindowControls.instance.isMac ? 84 : 8;

  double get navigationWidth {
    final historyWidth = navigationStart + 2 * WorkbenchTitleBar._buttonSize;
    if (!hasSidebar) return historyWidth;
    return lerpDouble(
      historyWidth +
          WorkbenchTitleBar._buttonSize +
          WorkbenchTitleBar._groupGap,
      railWidth + sidebarWidth,
      sidebarProgress,
    )!;
  }

  double get toolbarLeadingReserve {
    final cardStart = railWidth + sidebarExtent + WorkbenchContent._sidebarInset;
    return (navigationWidth - cardStart).clamp(0.0, double.infinity);
  }

  double get toolbarTrailingReserve =>
      windowButtons == null ? 0 : 3 * WorkbenchTitleBar._buttonSize;

  @override
  bool updateShouldNotify(WorkbenchChrome oldWidget) =>
      railWidth != oldWidget.railWidth ||
      sidebarWidth != oldWidget.sidebarWidth ||
      sidebarProgress != oldWidget.sidebarProgress ||
      windowButtons != oldWidget.windowButtons ||
      sidebarCollapsed != oldWidget.sidebarCollapsed ||
      onToggleSidebar != oldWidget.onToggleSidebar ||
      onBack != oldWidget.onBack ||
      onForward != oldWidget.onForward;
}

class WorkbenchTitleBar extends StatelessWidget {
  const WorkbenchTitleBar({super.key});

  static const height = 40.0;
  static const _buttonSize = 32.0;
  static const _groupGap = 8.0;

  @override
  Widget build(BuildContext context) {
    final window = WindowControls.instance;
    final chrome = WorkbenchChrome.maybeOf(context)!;
    final expanded = !chrome.sidebarCollapsed;
    return Stack(
      children: [
        if (window.isDesktop)
          Positioned(
            top: 0,
            bottom: 0,
            left: 0,
            width: chrome.navigationWidth,
            child: const _WindowDragRegion(),
          ),
        Positioned(
          top: 0,
          left: chrome.navigationStart,
          width: chrome.navigationWidth - chrome.navigationStart,
          height: _buttonSize,
          child: Row(
            children: [
              if (chrome.hasSidebar)
                AppIconButton(
                  icon: expanded
                      ? TablerIcons.layout_sidebar_left_collapse
                      : TablerIcons.layout_sidebar_left_expand,
                  tooltip: expanded ? '折叠侧栏' : '展开侧栏',
                  onPress: chrome.onToggleSidebar,
                  size: .sm,
                ),
              if (chrome.hasSidebar) const Spacer(),
              AppIconButton(
                icon: TablerIcons.chevron_left,
                tooltip: '后退',
                onPress: chrome.onBack,
                size: .sm,
              ),
              AppIconButton(
                icon: TablerIcons.chevron_right,
                tooltip: '前进',
                onPress: chrome.onForward,
                size: .sm,
              ),
              if (chrome.hasSidebar)
                SizedBox(width: _groupGap * chrome.sidebarProgress),
            ],
          ),
        ),
        if (chrome.windowButtons case final buttons?)
          Positioned(top: 0, right: 8, child: buttons),
      ],
    );
  }
}

class _WindowDragRegion extends StatelessWidget {
  const _WindowDragRegion();

  @override
  Widget build(BuildContext context) {
    final window = WindowControls.instance;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: window.toggleMaximize,
      onPanStart: (_) => window.startDrag(),
    );
  }
}

enum WorkbenchToolbar { workspace, editor, inspector }

class WorkbenchBar extends StatelessWidget {
  const WorkbenchBar({
    super.key,
    required this.child,
    this.bottom = false,
    this.background,
    this.toolbar,
  });

  final Widget child;
  final bool bottom;
  final Color? background;
  final WorkbenchToolbar? toolbar;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final edge = BorderSide(color: colors.border);
    final window = WindowControls.instance;
    final chrome = WorkbenchChrome.maybeOf(context);
    final leading = switch (toolbar) {
      WorkbenchToolbar.workspace ||
      WorkbenchToolbar.editor => chrome?.toolbarLeadingReserve ?? 0.0,
      _ => 0.0,
    };
    final trailing = switch (toolbar) {
      WorkbenchToolbar.workspace ||
      WorkbenchToolbar.inspector => chrome?.toolbarTrailingReserve ?? 0.0,
      _ => 0.0,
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
              const Positioned.fill(child: _WindowDragRegion()),
            Padding(
              padding: EdgeInsets.fromLTRB(16 + leading, 8, 16 + trailing, 8),
              child: Align(alignment: Alignment.centerLeft, child: child),
            ),
          ],
        ),
      ),
    );
  }
}

class WorkbenchExportBar extends StatelessWidget {
  const WorkbenchExportBar({
    super.key,
    required this.title,
    required this.actions,
    this.controls,
  });

  final String title;
  final Widget? controls;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final actionRow = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        SectionHeading(title),
        InlineControls(children: actions),
      ],
    );
    return WorkbenchBar(
      bottom: true,
      child: switch (controls) {
        final fields? => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [fields, actionRow],
        ),
        null => actionRow,
      },
    );
  }
}

class WorkbenchChoiceTabs extends StatelessWidget {
  const WorkbenchChoiceTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final shape = RoundedSuperellipseBorder(
      borderRadius: theme.style.borderRadius.md,
    );
    return ExcludeFocus(
      excluding: onChanged == null,
      child: IgnorePointer(
        ignoring: onChanged == null,
        child: TabBarTheme(
          data: TabBarTheme.of(
            context,
          ).copyWith(labelPadding: const EdgeInsets.symmetric(horizontal: 2)),
          child: FTabs(
            control: .lifted(
              index: index,
              onChange: (value) => onChanged?.call(value),
            ),
            style: .delta(
              spacing: 0,
              decoration: .shapeDelta(color: colors.card, shape: shape),
              indicatorDecoration: .shapeDelta(
                color: colors.primary,
                shape: shape,
              ),
              labelTextStyle: .delta([
                .base(.delta(color: colors.foreground)),
                .exact(
                  {.selected},
                  .delta(
                    color: colors.primaryForeground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ]),
            ),
            children: [
              for (final label in labels)
                FTabEntry(label: Text(label), child: const SizedBox.shrink()),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkbenchPrimaryAction extends StatelessWidget {
  const WorkbenchPrimaryAction(
    this.label, {
    super.key,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 124, minHeight: 40),
    child: FButton(
      mainAxisSize: MainAxisSize.min,
      onPress: onPressed,
      prefix: Icon(icon, size: 17),
      child: Text(label),
    ),
  );
}

class WorkbenchBarButton extends StatelessWidget {
  const WorkbenchBarButton(
    this.label, {
    super.key,
    required this.icon,
    required this.onPressed,
    this.disabledReason,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final reason = disabledReason;
    if (onPressed != null || reason == null) return _button(context);
    final tooltip = GlobalKey<TooltipState>();
    return Tooltip(
      key: tooltip,
      message: reason,
      excludeFromSemantics: true,
      triggerMode: TooltipTriggerMode.manual,
      child: _button(
        context,
        onDisabledPress: () => tooltip.currentState?.ensureTooltipVisible(),
      ),
    );
  }

  Widget _button(BuildContext context, {VoidCallback? onDisabledPress}) {
    final colors = context.theme.colors;
    final fill = WorkbenchColors.solidControlFill(context);
    final foreground = onPressed == null
        ? const Color(0xFFD2D6E0)
        : Colors.white;
    return FButton(
      mainAxisSize: MainAxisSize.min,
      onPress: onPressed,
      onDisabledPress: onDisabledPress,
      semanticsTooltip: onPressed == null ? disabledReason : null,
      style: .delta(
        decoration: .delta([
          .base(.shapeDelta(color: fill)),
          .exact({
            .hovered,
          }, .shapeDelta(color: Color.lerp(fill, Colors.white, .13))),
          .exact({
            .pressed,
          }, .shapeDelta(color: Color.lerp(fill, Colors.black, .22))),
          .exact({
            .disabled,
          }, .shapeDelta(color: Color.lerp(fill, colors.card, .32))),
        ]),
      ),
      prefix: Icon(icon, size: 14, color: foreground),
      child: Flexible(
        child: Text(label, style: TextStyle(color: foreground)),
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
    this.showTitle = true,
    this.padding = const EdgeInsets.all(12),
  });

  final String title;
  final double width;
  final Widget child;
  final bool trailing;
  final bool showTitle;
  final EdgeInsetsGeometry padding;

  static bool canSplit(double width) => width >= 680;

  static double widthFor(double width, {bool wide = false}) =>
      wide ? (width * .34).clamp(280, 440) : (width * .26).clamp(208, 288);

  @override
  Widget build(BuildContext context) {
    final chrome = WorkbenchChrome.maybeOf(context);
    final colors = context.theme.colors;
    final background = trailing
        ? colors.card
        : WorkbenchColors.of(context).shell;
    final content = SizedBox(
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
            if (showTitle)
              if (trailing)
                WorkbenchBar(
                  background: background,
                  toolbar: WorkbenchToolbar.inspector,
                  child: SectionHeading(title),
                )
              else
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    chrome == null ? 8 : WorkbenchTitleBar.height + 8,
                    16,
                    4,
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: context.theme.typography.body.lg.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: !trailing && chrome != null
                      ? WorkbenchChrome.accountFooterHeight
                      : 0,
                ),
                child: SingleChildScrollView(
                  primary: false,
                  padding: padding,
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (trailing) return content;
    final progress = chrome?.sidebarProgress ?? 1.0;
    final collapsed = chrome?.sidebarCollapsed ?? false;
    return Visibility(
      visible: progress > 0,
      maintainState: true,
      child: ClipRect(
        child: Align(
          alignment: Alignment.centerRight,
          widthFactor: progress,
          child: ExcludeFocus(
            excluding: collapsed,
            child: ExcludeSemantics(
              excluding: collapsed,
              child: IgnorePointer(ignoring: collapsed, child: content),
            ),
          ),
        ),
      ),
    );
  }
}
