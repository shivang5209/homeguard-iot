import 'package:flutter/material.dart';
import '../../../core/app_theme.dart';
import '../../../domain/home_models.dart';
import '../dashboard_controller.dart';
import 'shared_widgets.dart';

class DevicesPanel extends StatefulWidget {
  const DevicesPanel({super.key, required this.controller});
  final DashboardController controller;

  @override
  State<DevicesPanel> createState() => _DevicesPanelState();
}

class _DevicesPanelState extends State<DevicesPanel> {
  DashboardController get controller => widget.controller;
  late final TextEditingController _search;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: controller.query);
  }

  @override
  void dispose() { _search.dispose(); super.dispose(); }

  IconData _icon(HomeDevice device) => switch (device.kind) {
        'Microcontroller' => Icons.memory_outlined,
        'Computer' => Icons.laptop_windows_outlined,
        'Mobile device' => Icons.smartphone_outlined,
        _ => Icons.devices_other_outlined,
      };

  Widget _identity(HomeDevice device) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.canvas, borderRadius: BorderRadius.circular(9)), child: Icon(_icon(device), size: 20, color: AppColors.muted)),
        const SizedBox(width: 11),
        Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text(device.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)), Text(device.kind, style: const TextStyle(color: AppColors.muted, fontSize: 11))])),
      ]);

  Future<void> _details(BuildContext context, HomeDevice device) => showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
        title: Text(device.name),
        content: SizedBox(width: 360, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(controller.snapshot.simulator
              ? 'Sample record. Approval updates the inventory; it does not change router access.'
              : 'Firestore inventory record. Approval updates classification; it does not change router access.'),
          const SizedBox(height: 20),
          for (final row in [('Type', device.kind), ('IP address', device.ip), ('MAC', device.mac), ('Status', device.approved ? 'Approved' : 'Unknown'), ('Last sample', device.lastSeen.toLocal().toString().split('.').first)]) Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 92, child: Text(row.$1, style: const TextStyle(color: AppColors.muted))), Expanded(child: SelectableText(row.$2))]),
          ),
        ]))),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')), FilledButton(onPressed: controller.busy ? null : () { Navigator.pop(dialogContext); controller.approve(device); }, child: Text(device.approved ? 'Remove approval' : 'Approve device'))],
      ));

  @override
  Widget build(BuildContext context) {
    final devices = controller.visibleDevices;
    final lastScan = controller.snapshot.lastScan;
    final live = !controller.snapshot.simulator;
    return SectionPanel(
      title: 'Network devices · ${controller.snapshot.devices.length}',
      subtitle: 'Review who belongs on your home network.',
      trailing: LabelBadge(live ? 'FIRESTORE' : 'SAMPLE DATA'),
      footer: Wrap(spacing: 15, runSpacing: 8, alignment: WrapAlignment.spaceBetween, children: [Text(lastScan == null ? (live ? 'No LAN scan reported yet' : 'Sample scan not yet run') : '${live ? 'Last scan' : 'Sample refresh'} ${relativeTime(lastScan)}', style: Theme.of(context).textTheme.bodySmall), Text('Approval ≠ network blocking', style: Theme.of(context).textTheme.bodySmall)]),
      child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), child: LayoutBuilder(builder: (context, constraints) {
          final search = TextField(controller: _search, onChanged: controller.search, decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 20), hintText: 'Search name, IP or MAC', labelText: 'Search devices'), style: const TextStyle(fontSize: 13));
          final filter = DropdownButtonFormField<DeviceFilter>(
            value: controller.filter, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Status'),
            items: [for (final choice in DeviceFilter.values) DropdownMenuItem(value: choice, child: Text(switch (choice) {DeviceFilter.all => 'All devices', DeviceFilter.approved => 'Approved', DeviceFilter.unknown => 'Unknown'}, style: const TextStyle(fontSize: 12)))],
            onChanged: (value) { if (value != null) controller.changeFilter(value); },
          );
          if (constraints.maxWidth < 360) return Column(children: [search, const SizedBox(height: 12), filter]);
          return Row(children: [Expanded(child: search), const SizedBox(width: 12), SizedBox(width: 142, child: filter)]);
        })),
        if (devices.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No devices match your search.'))
        else LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth >= 660) return SingleChildScrollView(scrollDirection: Axis.horizontal, child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(headingRowColor: WidgetStateProperty.all(AppColors.canvas), horizontalMargin: 20, columnSpacing: 22, dataRowMinHeight: 78, dataRowMaxHeight: 92,
              columns: const [DataColumn(label: Text('DEVICE')), DataColumn(label: Text('IP ADDRESS')), DataColumn(label: Text('STATUS')), DataColumn(label: Text(''))],
              rows: [for (final device in devices) DataRow(cells: [
                DataCell(SizedBox(width: 215, child: _identity(device))),
                DataCell(Text(device.ip, style: const TextStyle(fontSize: 12, color: AppColors.muted))),
                DataCell(LabelBadge(device.approved ? 'Approved' : 'Unknown', warning: !device.approved)),
                DataCell(TextButton(onPressed: () => _details(context, device), child: const Text('Details ↗'))),
              ])],
            ),
          ));
          return Column(children: [for (final device in devices) Container(
            padding: const EdgeInsets.all(18),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
            child: Column(children: [
              Row(children: [Expanded(child: _identity(device)), const SizedBox(width: 8), LabelBadge(device.approved ? 'Approved' : 'Unknown', warning: !device.approved)]),
              const SizedBox(height: 12),
              Row(children: [Expanded(child: Text(device.ip, style: const TextStyle(fontSize: 12, color: AppColors.muted))), TextButton(onPressed: () => _details(context, device), child: const Text('Details ↗'))]),
            ]),
          )]);
        }),
      ]),
    );
  }
}
