import 'package:flutter/material.dart';

import 'core/app_theme.dart';
import 'data/home_repository.dart';
import 'features/dashboard/dashboard_controller.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'firebase/auth_gate.dart';
import 'firebase/firebase_bootstrap.dart';

class HomeGuardApp extends StatefulWidget {
  const HomeGuardApp({super.key, this.repository, this.bootstrap});

  /// Inject a repository directly for tests or standalone local demos.
  /// An injected repository is owned and disposed by its caller.
  final HomeRepository? repository;
  final FirebaseBootstrapResult? bootstrap;

  @override
  State<HomeGuardApp> createState() => _HomeGuardAppState();
}

class _HomeGuardAppState extends State<HomeGuardApp> {
  DashboardController? _injectedController;

  @override
  void initState() {
    super.initState();
    if (widget.repository != null) {
      _injectedController = DashboardController(widget.repository!);
    }
  }

  @override
  void dispose() {
    _injectedController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final home = _injectedController != null
        ? DashboardScreen(controller: _injectedController!)
        : HomeGuardAuthGate(
            bootstrap: widget.bootstrap ??
                const FirebaseBootstrapResult(
                  configured: false,
                  projectId: FirebaseBootstrap.projectId,
                  defaultHomeId: FirebaseBootstrap.defaultHomeId,
                ),
          );

    return MaterialApp(
      title: 'HomeGuard',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: home,
    );
  }
}
