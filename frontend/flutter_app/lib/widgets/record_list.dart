import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

class RecordList extends StatelessWidget {
  const RecordList({super.key, required this.rows, this.maxHeight});

  final List<RecordListRow> rows;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    if (maxHeight == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight!),
      child: ListView(primary: false, shrinkWrap: true, children: rows),
    );
  }
}

class RecordListRow extends StatefulWidget {
  const RecordListRow({
    super.key,
    required this.name,
    required this.date,
    required this.onOpen,
    this.selected = false,
    this.pinned = false,
    this.onPin,
    this.onDelete,
  });

  final String name;
  final DateTime? date;
  final VoidCallback? onOpen;
  final bool selected;
  final bool pinned;
  final VoidCallback? onPin;
  final VoidCallback? onDelete;

  @override
  State<RecordListRow> createState() => _RecordListRowState();
}

enum _Action { pin, delete }

class _RecordListRowState extends State<RecordListRow> {
  final _menu = GlobalKey<PopupMenuButtonState<_Action>>();
  bool _hovered = false;
  bool _focused = false;

  PopupMenuItem<_Action> _menuItem(
    _Action action,
    IconData icon,
    String label,
    Color color,
  ) => PopupMenuItem(
    value: action,
    height: 34,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      spacing: 8,
      children: [
        Icon(icon, size: 16, color: color),
        Text(
          label,
          style: context.theme.typography.body.sm.copyWith(color: color),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hasActions = widget.onPin != null || widget.onDelete != null;
    final showActions = hasActions && (_hovered || _focused);
    final date = widget.date;
    final colors = context.theme.colors;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) => setState(() => _focused = value),
        child: Stack(
          alignment: AlignmentDirectional.centerEnd,
          children: [
            FButton(
              variant: .ghost,
              selected: widget.selected,
              onPress: widget.onOpen,
              onLongPress: hasActions
                  ? () => _menu.currentState?.showButtonMenu()
                  : null,
              builder: (_, _, _, _, _, child) => Expanded(child: child!),
              child: Row(
                spacing: 8,
                children: [
                  if (widget.pinned)
                    const Icon(
                      TablerIcons.pinned_filled,
                      size: 13,
                      semanticLabel: '已置顶',
                    ),
                  Expanded(
                    child: Text(
                      widget.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (date != null || hasActions)
                    SizedBox(
                      width: 52,
                      child: showActions || date == null
                          ? null
                          : Text(
                              '${date.month}月${date.day}日',
                              maxLines: 1,
                              textAlign: TextAlign.end,
                              style: context.theme.typography.body.sm.copyWith(
                                fontSize: 11,
                                color: colors.mutedForeground,
                              ),
                            ),
                    ),
                ],
              ),
            ),
            if (hasActions)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 4),
                child: IgnorePointer(
                  ignoring: !showActions,
                  child: Opacity(
                    opacity: showActions ? 1 : 0,
                    child: PopupMenuButton<_Action>(
                      key: _menu,
                      tooltip: '记录操作',
                      icon: Icon(
                        TablerIcons.dots,
                        size: 16,
                        color: colors.mutedForeground,
                      ),
                      padding: EdgeInsets.zero,
                      position: PopupMenuPosition.under,
                      offset: const Offset(0, 4),
                      constraints: const BoxConstraints.tightFor(width: 160),
                      menuPadding: const EdgeInsets.all(8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: colors.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      color: colors.card,
                      surfaceTintColor: Colors.transparent,
                      elevation: 4,
                      onSelected: (action) {
                        switch (action) {
                          case _Action.pin:
                            widget.onPin?.call();
                          case _Action.delete:
                            widget.onDelete?.call();
                        }
                      },
                      itemBuilder: (_) => [
                        if (widget.onPin != null)
                          _menuItem(
                            _Action.pin,
                            widget.pinned
                                ? TablerIcons.pinned_off
                                : TablerIcons.pinned,
                            widget.pinned ? '取消置顶' : '置顶',
                            colors.foreground,
                          ),
                        if (widget.onPin != null && widget.onDelete != null)
                          PopupMenuDivider(
                            height: 9,
                            thickness: 1,
                            color: colors.border,
                          ),
                        if (widget.onDelete != null)
                          _menuItem(
                            _Action.delete,
                            TablerIcons.trash,
                            '删除',
                            colors.error,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
