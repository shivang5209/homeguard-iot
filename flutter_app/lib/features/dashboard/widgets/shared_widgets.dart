import 'package:flutter/material.dart';

import '../../../core/app_theme.dart';

class HomeGuardBrand extends StatelessWidget {
  const HomeGuardBrand({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(11)), child: const Icon(Icons.verified_user_outlined, color: Colors.white, size: 22)),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('homeguard.', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.8)),
            if (!compact) const Text('SMART HOME SECURITY', style: TextStyle(fontSize: 8, letterSpacing: 1.5, color: AppColors.muted)),
          ]),
        ],
      );
}

class SectionPanel extends StatelessWidget {
  const SectionPanel({super.key, required this.title, required this.subtitle, required this.child, this.trailing, this.footer});
  final String title, subtitle;
  final Widget child;
  final Widget? trailing, footer;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.all(20), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 5), Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ])),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ])),
          child,
          if (footer != null) ...[const Divider(), Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13), child: footer!)],
        ]),
      );
}

class LabelBadge extends StatelessWidget {
  const LabelBadge(this.label, {super.key, this.warning = false});
  final String label;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(color: warning ? AppColors.softWarning : AppColors.softGreen, borderRadius: BorderRadius.circular(6)),
        child: Text(label, style: TextStyle(color: warning ? AppColors.warning : AppColors.primary, fontSize: 10, fontWeight: FontWeight.w600)),
      );
}

class ScopePanel extends StatelessWidget {
  const ScopePanel({super.key, this.liveFirestore = false});
  final bool liveFirestore;
  @override
  Widget build(BuildContext context) {
    final bullets = liveFirestore
        ? const [
            'Approvals update Firestore inventory only',
            'No router or network firewall is connected',
            'LAN scan & LEDs require the laptop agent',
          ]
        : const [
            'Inventory approvals are simulated',
            'No network firewall is connected',
            'Sign in with Google for live Firestore sync',
          ];
    return Container(
      padding: const EdgeInsets.all(23),
      decoration: BoxDecoration(color: const Color(0xFFEAF1ED), border: Border.all(color: const Color(0xFFDDE8E0)), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [Icon(Icons.shield_outlined, size: 20, color: AppColors.primary), SizedBox(width: 8), Text('SECURITY SCOPE', style: TextStyle(fontSize: 10, letterSpacing: 1, color: AppColors.primary))]),
        const SizedBox(height: 20),
        const Text('Visibility is the first layer of security.', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF355D48))),
        const SizedBox(height: 14),
        Text('Review unfamiliar devices before trusting them. Unknown does not automatically mean malicious.', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 18),
        for (final text in bullets) Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.info_outline, size: 15, color: AppColors.primary), const SizedBox(width: 8), Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall))]),
        ),
      ]),
    );
  }
}
