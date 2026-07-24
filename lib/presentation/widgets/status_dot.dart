import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 在线绿点 / 离线灰点（NEW_UI P0-3）。
class StatusDot extends StatelessWidget {
  final bool online;
  final double size;

  const StatusDot({super.key, required this.online, this.size = 8});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: online
            ? AppColors.jade
            : context.mutedInkColor.withValues(alpha: .45),
      ),
    );
  }
}
