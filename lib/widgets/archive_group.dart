import 'package:flutter/cupertino.dart';

import '../main.dart';

/// 档案入口共用的分组列表。标题可换行，整行可点。
class ArchiveGroup extends StatelessWidget {
  final List<ArchiveRow> rows;
  const ArchiveGroup({super.key, required this.rows});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
            color: CupertinoColors.white,
            borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          for (final row in rows) ...[
            if (row != rows.first)
              Container(
                  margin: const EdgeInsets.only(left: 58),
                  height: 1 / MediaQuery.devicePixelRatioOf(context),
                  color: CupertinoColors.separator.resolveFrom(context)),
            row,
          ],
        ]),
      );
}

class ArchiveRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? value;
  final Color color;
  final VoidCallback? onTap;
  const ArchiveRow(this.icon, this.title, this.onTap,
      {super.key, this.value, this.color = AppColors.primary});

  @override
  Widget build(BuildContext context) => CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onPressed: onTap,
        child: Row(children: [
          Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: CupertinoColors.white, size: 19)),
          const SizedBox(width: 14),
          Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 17, color: AppColors.textPrimary))),
          if (value != null)
            Text(value!,
                style: const TextStyle(
                    fontSize: 15, color: AppColors.textSecondary)),
          const SizedBox(width: 6),
          const Icon(CupertinoIcons.chevron_forward,
              size: 15, color: CupertinoColors.systemGrey2),
        ]),
      );
}
