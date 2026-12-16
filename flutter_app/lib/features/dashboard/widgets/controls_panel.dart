import 'package:flutter/material.dart';
import '../../../core/app_theme.dart';
import '../../../domain/home_models.dart';
import '../dashboard_controller.dart';
import 'shared_widgets.dart';

class ControlsPanel extends StatelessWidget {
  const ControlsPanel({super.key, required this.controller});
  final DashboardController controller;
  @override
  Widget build(BuildContext context) {
    final state = controller.snapshot;
    final live = !state.simulator;
    return SectionPanel(
      title: 'Smart home', subtitle: 'Room lighting and motion monitoring.', trailing: LabelBadge(live ? 'FIRESTORE' : 'SIMULATOR'),
      child: Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, spacing: 10, runSpacing: 5, children: [const Text('Home mode', style: TextStyle(fontSize: 12)), Text(state.mode.description, style: Theme.of(context).textTheme.bodySmall)]),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, constraints) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final mode in HomeMode.values) ChoiceChip(
            label: Text(mode.label, style: const TextStyle(fontSize: 12)),
            selected: state.mode == mode, showCheckmark: false,
            selectedColor: AppColors.softGreen,
            onSelected: controller.busy ? null : (_) => controller.setMode(mode),
          ),
        ])),
        const SizedBox(height: 10),
        for (var index = 0; index < state.lights.length; index++) Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Row(children: [
          Container(padding: const EdgeInsets.all(11), decoration: BoxDecoration(color: state.lights[index] ? AppColors.softWarning : AppColors.canvas, borderRadius: BorderRadius.circular(10)), child: Icon(Icons.lightbulb_outline, color: state.lights[index] ? AppColors.warning : AppColors.muted)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(index == 0 ? 'Living room' : 'Bedroom', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), const SizedBox(height: 4), Text('${state.lights[index] ? 'On' : 'Off'} · ${live ? 'LED ${index + 1} (queued via Firestore)' : 'Simulated LED ${index + 1}'}', style: Theme.of(context).textTheme.bodySmall)])),
          Semantics(label: '${index == 0 ? 'Living room' : 'Bedroom'} light', child: Switch(value: state.lights[index], onChanged: controller.busy || state.mode != HomeMode.manual ? null : (_) => controller.toggleLight(index))),
        ])),
        const Divider(),
        Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Row(children: [
          Icon(Icons.sensors, size: 28, color: state.motion ? AppColors.warning : AppColors.primary), const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('PIR motion sensor', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), Text(state.motion ? state.mode == HomeMode.armed ? 'Movement detected · alert raised' : 'Movement detected' : 'No movement', style: Theme.of(context).textTheme.bodySmall)])),
        ])),
        if (!live) OutlinedButton.icon(onPressed: controller.busy ? null : controller.motion, icon: const Icon(Icons.sensors, size: 18), label: Text(state.motion ? 'Clear simulated motion' : 'Simulate motion'))
        else Text('Live PIR telemetry is published by the Windows laptop agent.', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 13),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.mic_none, size: 16, color: AppColors.muted), const SizedBox(width: 7), Expanded(child: Text('Voice and physical hardware connect in a later milestone.', style: Theme.of(context).textTheme.bodySmall))]),
      ])),
    );
  }
}
