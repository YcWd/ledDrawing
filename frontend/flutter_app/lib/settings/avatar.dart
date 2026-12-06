import 'dart:typed_data';

import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

class AccountAvatar extends StatelessWidget {
  const AccountAvatar({
    super.key,
    required this.username,
    required this.bytes,
    required this.size,
  });

  final String? username;
  final Uint8List? bytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final name = username?.trim();
    final fallback = DecoratedBox(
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
    final image = bytes;
    return ExcludeSemantics(
      child: image == null
          ? fallback
          : ClipOval(
              child: Image.memory(
                image,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
    );
  }
}
