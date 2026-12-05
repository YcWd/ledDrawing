import 'package:flutter/foundation.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/controls.dart';
import '../widgets/workbench.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.appearance,
    required this.onAppearanceChanged,
    required this.account,
    required this.version,
    required this.checkingUpdate,
    required this.downloadProgress,
    required this.onCheckUpdate,
    required this.onBack,
  });

  final ValueListenable<ThemeMode> appearance;
  final ValueChanged<ThemeMode> onAppearanceChanged;
  final String account;
  final String version;
  final bool checkingUpdate;
  final double downloadProgress;
  final VoidCallback onCheckUpdate;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => WorkbenchContent(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkbenchBar(
          toolbar: WorkbenchToolbar.workspace,
          child: Row(
            spacing: 8,
            children: [
              AppIconButton(
                icon: TablerIcons.arrow_left,
                tooltip: '返回工作台',
                onPress: onBack,
              ),
              const SectionHeading('设置'),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PanelCard(
                      title: '用户信息',
                      children: [
                        FTile(
                          title: const Text('用户名'),
                          details: Text(
                            account,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    PanelCard(
                      title: '外观',
                      children: [
                        ValueListenableBuilder(
                          valueListenable: appearance,
                          builder: (context, mode, _) => InlineControls(
                            children: [
                              for (final (value, label) in const [
                                (ThemeMode.system, '跟随系统'),
                                (ThemeMode.light, '浅色'),
                                (ThemeMode.dark, '深色'),
                              ])
                                FRadio(
                                  label: Text(label),
                                  value: mode == value,
                                  onChange: (_) => onAppearanceChanged(value),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    PanelCard(
                      title: '更新',
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(child: Text('当前版本：v$version')),
                            FButton(
                              mainAxisSize: MainAxisSize.min,
                              variant: .outline,
                              onPress: checkingUpdate ? null : onCheckUpdate,
                              child: Text(
                                checkingUpdate
                                    ? '正在检查更新（${(downloadProgress * 100).toStringAsFixed(0)}%）'
                                    : '检查更新',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
