import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import 'dashboard_controller.dart';
import 'widgets/activity_panel.dart';
import 'widgets/controls_panel.dart';
import 'widgets/devices_panel.dart';
import 'widgets/shared_widgets.dart';
import 'widgets/summary_cards.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.controller,
    this.accountLabel = 'Local demonstration\nNo account connected',
    this.statusBanner,
    this.onSignOut,
    this.onSwitchToFirebase,
    this.onShareQr,
  });

  final DashboardController controller;
  final String accountLabel;
  final String? statusBanner;
  final Future<void> Function()? onSignOut;
  final VoidCallback? onSwitchToFirebase;
  final void Function(BuildContext context)? onShareQr;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _selected = 0;
  final _searchKeys = [GlobalKey(), GlobalKey()];
  static const _labels = ['Overview', 'Devices', 'Smart home', 'Activity'];
  static const _icons = [Icons.grid_view_outlined, Icons.devices_outlined, Icons.lightbulb_outline, Icons.timeline];

  Widget _sidebar() {
    final snapshot = widget.controller.snapshot;
    final live = !snapshot.simulator;
    return Container(
      width: 235,
      decoration: const BoxDecoration(color: Colors.white, border: Border(right: BorderSide(color: AppColors.border))),
      child: SafeArea(child: ListView(padding: const EdgeInsets.all(22), children: [
        const HomeGuardBrand(), const SizedBox(height: 32),
        const Divider(),
        Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Row(children: [
          const Icon(Icons.home_outlined, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('My home', style: TextStyle(fontWeight: FontWeight.w600)),
            Text(snapshot.connectionLabel, style: const TextStyle(color: AppColors.muted, fontSize: 11)),
          ])),
        ])),
        const Divider(), const SizedBox(height: 25),
        const Text('WORKSPACE', style: TextStyle(fontSize: 10, letterSpacing: 1.6, color: AppColors.muted)), const SizedBox(height: 14),
        for (var index = 0; index < _labels.length; index++) Padding(padding: const EdgeInsets.only(bottom: 6), child: ListTile(
          selected: _selected == index,
          selectedColor: AppColors.primary,
          selectedTileColor: AppColors.softGreen,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          leading: Icon(_icons[index], size: 21),
          title: Text(_labels[index], style: const TextStyle(fontSize: 13)),
          onTap: () => setState(() => _selected = index),
        )),
        const SizedBox(height: 32),
        Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: AppColors.canvas, borderRadius: BorderRadius.circular(10)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.shield_outlined, color: AppColors.primary),
          const SizedBox(height: 10),
          const Text('Know your protection', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 7),
          Text(
            live
                ? 'Live Firestore sync. Router/firewall blocking and LAN scanning require the Windows laptop agent.'
                : 'Sample inventory and smart-home simulation. Firewall and cloud access are not connected.',
            style: const TextStyle(fontSize: 11, height: 1.6, color: AppColors.muted),
          ),
        ])),
        const SizedBox(height: 20),
        Row(children: [
          const CircleAvatar(radius: 17, backgroundColor: AppColors.softGreen, child: Text('H', style: TextStyle(color: AppColors.primary))),
          const SizedBox(width: 10),
          Expanded(child: Text(widget.accountLabel, style: const TextStyle(fontSize: 11, color: AppColors.muted))),
        ]),
        if (widget.onShareQr != null) ...[
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: () => widget.onShareQr!(context), icon: const Icon(Icons.qr_code_2, size: 16), label: const Text('Share home QR')),
        ],
        if (widget.onSignOut != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: widget.onSignOut, icon: const Icon(Icons.logout, size: 16), label: const Text('Sign out')),
        ] else if (widget.onSwitchToFirebase != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: widget.onSwitchToFirebase, icon: const Icon(Icons.login, size: 16), label: const Text('Sign in with Google')),
        ],
      ])),
    );
  }

  Widget _topbar(bool wide) {
    final live = !widget.controller.snapshot.simulator;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 30 : 18, vertical: 17),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(children: [
        if (wide) Expanded(child: Text('Workspace  /  ${_labels[_selected]}', style: const TextStyle(fontSize: 12, color: AppColors.muted)))
        else const Expanded(child: HomeGuardBrand(compact: true)),
        const SizedBox(width: 8),
        LabelBadge(live ? 'FIRESTORE LIVE' : 'DEMO'),
        if (!wide && widget.onShareQr != null) ...[
          const SizedBox(width: 4),
          IconButton(onPressed: () => widget.onShareQr!(context), tooltip: 'Share home QR', icon: const Icon(Icons.qr_code_2, size: 20)),
        ],
        if (!wide && widget.onSignOut != null) ...[
          const SizedBox(width: 8),
          IconButton(onPressed: widget.onSignOut, tooltip: 'Sign out', icon: const Icon(Icons.logout, size: 20)),
        ] else if (!wide && widget.onSwitchToFirebase != null) ...[
          const SizedBox(width: 8),
          TextButton(onPressed: widget.onSwitchToFirebase, child: const Text('Sign in')),
        ],
      ]),
    );
  }

  Widget _heading(bool narrow) {
    final heading = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('YOUR HOME, AT A GLANCE', style: TextStyle(color: AppColors.muted, fontSize: 10, letterSpacing: 1.5, fontWeight: FontWeight.w600)),
      const SizedBox(height: 10),
      Text(_selected == 0 ? 'Security overview.' : '${_labels[_selected]}.', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 8),
      Text('A clearer view of your devices, lights, and activity.', style: Theme.of(context).textTheme.bodySmall),
    ]);
    final live = !widget.controller.snapshot.simulator;
    final button = FilledButton.icon(
      onPressed: widget.controller.busy ? null : widget.controller.scan,
      icon: const Icon(Icons.radar, size: 18),
      label: Text(live ? 'Request LAN scan' : 'Run sample scan'),
    );
    if (narrow) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [heading, const SizedBox(height: 18), button]);
    return Row(children: [Expanded(child: heading), const SizedBox(width: 20), button]);
  }

  Widget _banner() {
    final snapshot = widget.controller.snapshot;
    final live = !snapshot.simulator;
    final text = widget.statusBanner ??
        (live
            ? 'Cloud Firestore live sync · ${snapshot.connectionLabel} · LAN scan & hardware control require laptop agent'
            : 'Sample devices · Simulated LEDs/PIR · In-memory session');
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: const Color(0xFFEEF4F0), border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(10)),
      child: Wrap(spacing: 12, runSpacing: 9, crossAxisAlignment: WrapCrossAlignment.center, children: [
        LabelBadge(live ? 'CLOUD FIRESTORE' : 'DEMO WORKSPACE'),
        Text(text, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      ]),
    );
  }

  Widget _overview(bool twoColumns) {
    final devices = DevicesPanel(key: _searchKeys[0], controller: widget.controller);
    final controls = ControlsPanel(controller: widget.controller);
    final activity = ActivityPanel(events: widget.controller.snapshot.events, liveFirestore: !widget.controller.snapshot.simulator);
    if (twoColumns) return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Column(children: [devices, const SizedBox(height: 22), activity])),
      const SizedBox(width: 22),
      SizedBox(width: 330, child: Column(children: [controls, const SizedBox(height: 22), ScopePanel(liveFirestore: !widget.controller.snapshot.simulator)])),
    ]);
    return Column(children: [devices, const SizedBox(height: 20), controls, const SizedBox(height: 20), activity, const SizedBox(height: 20), ScopePanel(liveFirestore: !widget.controller.snapshot.simulator)]);
  }

  Widget _bodyForTab(bool twoColumns) => switch (_selected) {
        0 => _overview(twoColumns),
        1 => DevicesPanel(key: _searchKeys[1], controller: widget.controller),
        2 => Align(alignment: Alignment.topLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: Column(children: [ControlsPanel(controller: widget.controller), const SizedBox(height: 20), ScopePanel(liveFirestore: !widget.controller.snapshot.simulator)]))),
        _ => ActivityPanel(events: widget.controller.snapshot.events, liveFirestore: !widget.controller.snapshot.simulator),
      };

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: widget.controller, builder: (context, _) => LayoutBuilder(builder: (context, viewport) {
        final wide = viewport.maxWidth >= 850;
        final narrow = viewport.maxWidth < 650;
        final error = widget.controller.error;
        final content = Column(children: [
          _topbar(wide),
          Expanded(child: SingleChildScrollView(key: PageStorageKey('dashboard-tab-$_selected'), padding: EdgeInsets.all(wide ? 30 : 16), child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1500), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _heading(narrow), const SizedBox(height: 24), _banner(), const SizedBox(height: 20),
            if (error != null) ...[
              Material(color: const Color(0xFFFFEFEB), borderRadius: BorderRadius.circular(9), child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [const Icon(Icons.error_outline, color: AppColors.danger), const SizedBox(width: 9), Expanded(child: Text(error, style: const TextStyle(color: AppColors.danger))), IconButton(onPressed: widget.controller.dismissError, tooltip: 'Dismiss error', icon: const Icon(Icons.close))]))),
              const SizedBox(height: 20),
            ],
            if (_selected == 0) ...[SummaryCards(snapshot: widget.controller.snapshot), const SizedBox(height: 22)],
            LayoutBuilder(builder: (context, content) => _bodyForTab(content.maxWidth >= 1050)),
            const SizedBox(height: 25),
            const Wrap(alignment: WrapAlignment.spaceBetween, spacing: 20, runSpacing: 8, children: [Text('homeguard.  Built for a safer smart home.', style: TextStyle(fontSize: 11, color: AppColors.muted)), Text('Flutter prototype v0.1 · ESP32 + PIR + LEDs', style: TextStyle(fontSize: 11, color: AppColors.muted))]),
            const SizedBox(height: 12),
          ]))))),
        ]);
        return Scaffold(
          body: SafeArea(bottom: false, child: Row(children: [if (wide) _sidebar(), Expanded(child: content)])),
          bottomNavigationBar: wide ? null : NavigationBar(selectedIndex: _selected, onDestinationSelected: (value) => setState(() => _selected = value), destinations: [for (var index = 0; index < _labels.length; index++) NavigationDestination(icon: Icon(_icons[index]), label: index == 2 ? 'Controls' : _labels[index])]),
        );
      }));
}
