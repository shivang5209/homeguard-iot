import 'package:flutter/material.dart';
import '../../../core/app_theme.dart';
import '../../../domain/home_models.dart';

class SummaryCards extends StatelessWidget {
  const SummaryCards({super.key, required this.snapshot});
  final HomeSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final live = !snapshot.simulator;
    final values = [
      ('Discovered devices', '${snapshot.devices.length}', live ? 'Firestore home inventory' : 'Sample network inventory', Icons.devices_outlined, AppColors.primary, AppColors.softGreen),
      ('Approved devices', '${snapshot.approvedCount}', live ? 'Owner-approved devices' : 'Owner-reviewed samples', Icons.verified_user_outlined, const Color(0xFF4D8A5E), const Color(0xFFEEF5EC)),
      ('Unknown devices', '${snapshot.unknownCount}', 'Awaiting your review', Icons.warning_amber_rounded, AppColors.warning, AppColors.softWarning),
      ('Lights switched on', '${snapshot.lightsOn}', 'Of ${snapshot.lights.length} ${live ? 'reported' : 'simulated'} lights', Icons.lightbulb_outline, const Color(0xFF657DB6), const Color(0xFFEEF1FB)),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 1000 ? 4 : constraints.maxWidth >= 300 ? 2 : 1;
      final width = (constraints.maxWidth - (columns - 1) * 14) / columns;
      return Wrap(spacing: 14, runSpacing: 14, children: [
        for (final value in values) SizedBox(width: width, child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(13)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value.$1, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(value.$2, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w600))),
              Text(value.$3, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
            ])),
            const SizedBox(width: 5),
            Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: value.$6, borderRadius: BorderRadius.circular(9)), child: Icon(value.$4, color: value.$5, size: 18)),
          ]),
        )),
      ]);
    });
  }
}
