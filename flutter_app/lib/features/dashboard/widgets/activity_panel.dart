import 'package:flutter/material.dart';
import '../../../core/app_theme.dart';
import '../../../domain/home_models.dart';
import 'shared_widgets.dart';

class ActivityPanel extends StatelessWidget {
  const ActivityPanel({super.key, required this.events, this.liveFirestore = false});
  final List<HomeEvent> events;
  final bool liveFirestore;
  @override
  Widget build(BuildContext context) => SectionPanel(
        title: 'Recent activity',
        subtitle: liveFirestore ? 'Live events synced from Cloud Firestore.' : 'Changes in this demonstration session.',
        trailing: LabelBadge(liveFirestore ? 'LIVE LOG' : 'DEMO LOG'),
        footer: Text(
          liveFirestore ? 'Latest 8 events · Cloud Firestore' : 'Latest 8 events · In-memory session only',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        child: Column(children: [
          if (events.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No events yet.')),
          for (final event in events.take(8)) Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(radius: 16, backgroundColor: event.level == EventLevel.danger ? const Color(0xFFFFEFEB) : event.level == EventLevel.warning ? AppColors.softWarning : AppColors.softGreen,
                child: Icon(event.level == EventLevel.warning || event.level == EventLevel.danger ? Icons.warning_amber_rounded : event.level == EventLevel.success ? Icons.check : Icons.timeline, size: 16, color: event.level == EventLevel.danger ? AppColors.danger : AppColors.primary)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(event.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), const SizedBox(height: 4), Text(event.detail, style: Theme.of(context).textTheme.bodySmall), const SizedBox(height: 5), Text(relativeTime(event.at), style: const TextStyle(fontSize: 10, color: AppColors.muted))])),
            ]),
          ),
        ]),
      );
}
