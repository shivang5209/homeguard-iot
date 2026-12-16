import 'package:flutter/material.dart';

import 'core/app_theme.dart';
import 'data/demo_home_repository.dart';
import 'data/home_repository.dart';
import 'features/dashboard/dashboard_controller.dart';
import 'features/dashboard/dashboard_screen.dart';

class HomeGuardApp extends StatefulWidget {
  const HomeGuardApp({super.key, this.repository});

  /// Inject a Firebase/agent repository here when the backend is ready.
  /// An injected repository is owned and disposed by its caller.
  final HomeRepository? repository;

  @override
  State<HomeGuardApp> createState() => _HomeGuardAppState();
}

class _HomeGuardAppState extends State<HomeGuardApp> {
  late final HomeRepository _repository;
  late final DashboardController _controller;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? DemoHomeRepository();
    _controller = DashboardController(_repository);
  }

  @override
  void dispose() {
    _controller.dispose();
    if (widget.repository == null) _repository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'HomeGuard',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: DashboardScreen(controller: _controller),
      );
}
