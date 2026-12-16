import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../data/demo_home_repository.dart';
import '../data/firestore_home_repository.dart';
import '../data/home_repository.dart';
import '../features/dashboard/dashboard_controller.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/dashboard/widgets/shared_widgets.dart';
import 'auth_service.dart';
import 'firebase_bootstrap.dart';
import 'share_qr_dialog.dart';

class HomeGuardAuthGate extends StatefulWidget {
  const HomeGuardAuthGate({super.key, required this.bootstrap});
  final FirebaseBootstrapResult bootstrap;

  @override
  State<HomeGuardAuthGate> createState() => _HomeGuardAuthGateState();
}

class _HomeGuardAuthGateState extends State<HomeGuardAuthGate> {
  final _authService = HomeGuardAuthService();
  late String _homeId;
  late final String _initialJoinCode;
  bool _useDemoPreview = false;
  bool _signingIn = false;
  String? _authError;

  @override
  void initState() {
    super.initState();
    final queryHomeId = Uri.base.queryParameters['homeId']?.trim();
    _homeId = (queryHomeId != null && queryHomeId.isNotEmpty)
        ? queryHomeId
        : widget.bootstrap.defaultHomeId;
    _initialJoinCode = Uri.base.queryParameters['code']?.trim() ?? '';
  }

  Future<void> _signIn() async {
    setState(() {
      _signingIn = true;
      _authError = null;
    });
    try {
      await _authService.signInWithGoogle();
    } catch (error) {
      if (mounted) {
        setState(() => _authError = error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _signingIn = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_useDemoPreview || !widget.bootstrap.configured) {
      return _RepositoryDashboardHost(
        key: const ValueKey('demo-host'),
        createRepository: DemoHomeRepository.new,
        accountLabel: widget.bootstrap.configured
            ? 'Demo preview\nSigned out / local'
            : 'Local demonstration\nFirebase not configured',
        statusBanner: widget.bootstrap.statusMessage,
        onSwitchToFirebase: widget.bootstrap.configured
            ? () => setState(() => _useDemoPreview = false)
            : null,
      );
    }

    return StreamBuilder<User?>(
      stream: _authService.authStateChanges,
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return const _CenteredStatusCard(
            title: 'Checking session…',
            detail: 'Connecting to Firebase Authentication.',
            loading: true,
          );
        }

        final user = authSnapshot.data;
        if (user == null) {
          return _SignInScreen(
            projectId: widget.bootstrap.projectId,
            busy: _signingIn,
            error: _authError,
            onSignIn: _signIn,
            onUseDemo: () => setState(() => _useDemoPreview = true),
          );
        }

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('homes')
              .doc(_homeId)
              .collection('members')
              .doc(user.uid)
              .snapshots(),
          builder: (context, memberSnapshot) {
            if (memberSnapshot.connectionState == ConnectionState.waiting) {
              return const _CenteredStatusCard(
                title: 'Verifying home membership…',
                detail: 'Checking Firestore access for your account.',
                loading: true,
              );
            }

            final memberExists = memberSnapshot.hasData && (memberSnapshot.data?.exists ?? false);
            if (memberSnapshot.hasError || !memberExists) {
              return _AccessPendingScreen(
                user: user,
                homeId: _homeId,
                initialJoinCode: _initialJoinCode,
                errorText: memberSnapshot.hasError ? memberSnapshot.error.toString() : null,
                onChangeHomeId: (next) {
                  if (next.trim().isNotEmpty) {
                    setState(() => _homeId = next.trim());
                  }
                },
                onSignOut: _authService.signOut,
                onUseDemo: () => setState(() => _useDemoPreview = true),
              );
            }

            final role = (memberSnapshot.data?.data()?['role'] as String?) ?? 'member';
            return _RepositoryDashboardHost(
              key: ValueKey('firestore-${user.uid}-$_homeId'),
              createRepository: () => FirestoreHomeRepository(
                homeId: _homeId,
                userId: user.uid,
                userEmail: user.email,
              ),
              accountLabel: '${user.displayName ?? user.email ?? 'Signed-in user'}\n${user.email ?? user.uid} · $role',
              onSignOut: _authService.signOut,
              onShareQr: role == 'owner'
                  ? (ctx) => showShareHomeQrDialog(ctx, homeId: _homeId)
                  : null,
            );
          },
        );
      },
    );
  }
}

class _RepositoryDashboardHost extends StatefulWidget {
  const _RepositoryDashboardHost({
    super.key,
    required this.createRepository,
    required this.accountLabel,
    this.statusBanner,
    this.onSignOut,
    this.onSwitchToFirebase,
    this.onShareQr,
  });

  final HomeRepository Function() createRepository;
  final String accountLabel;
  final String? statusBanner;
  final Future<void> Function()? onSignOut;
  final VoidCallback? onSwitchToFirebase;
  final void Function(BuildContext context)? onShareQr;

  @override
  State<_RepositoryDashboardHost> createState() => _RepositoryDashboardHostState();
}

class _RepositoryDashboardHostState extends State<_RepositoryDashboardHost> {
  late final HomeRepository _repository;
  late final DashboardController _controller;

  @override
  void initState() {
    super.initState();
    _repository = widget.createRepository();
    _controller = DashboardController(_repository);
  }

  @override
  void dispose() {
    _controller.dispose();
    _repository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DashboardScreen(
        controller: _controller,
        accountLabel: widget.accountLabel,
        statusBanner: widget.statusBanner,
        onSignOut: widget.onSignOut,
        onSwitchToFirebase: widget.onSwitchToFirebase,
        onShareQr: widget.onShareQr,
      );
}

class _SignInScreen extends StatelessWidget {
  const _SignInScreen({
    required this.projectId,
    required this.busy,
    required this.error,
    required this.onSignIn,
    required this.onUseDemo,
  });

  final String projectId;
  final bool busy;
  final String? error;
  final VoidCallback onSignIn;
  final VoidCallback onUseDemo;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Align(alignment: Alignment.centerLeft, child: HomeGuardBrand()),
                    const SizedBox(height: 24),
                    Text('Sign in to your home.', style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 10),
                    Text(
                      'Connect to Cloud Firestore ($projectId) with Google Sign-In. Signing in alone does not grant home access until your UID is provisioned in homes/{homeId}/members/{uid}.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFEFEB),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                      ),
                    ],
                    const SizedBox(height: 22),
                    FilledButton.icon(
                      onPressed: busy ? null : onSignIn,
                      icon: const Icon(Icons.login, size: 18),
                      label: Text(busy ? 'Signing in…' : 'Continue with Google'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: busy ? null : onUseDemo,
                      icon: const Icon(Icons.science_outlined, size: 18),
                      label: const Text('Preview demo workspace'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class _AccessPendingScreen extends StatefulWidget {
  const _AccessPendingScreen({
    required this.user,
    required this.homeId,
    required this.initialJoinCode,
    required this.errorText,
    required this.onChangeHomeId,
    required this.onSignOut,
    required this.onUseDemo,
  });

  final User user;
  final String homeId;
  final String initialJoinCode;
  final String? errorText;
  final ValueChanged<String> onChangeHomeId;
  final Future<void> Function() onSignOut;
  final VoidCallback onUseDemo;

  @override
  State<_AccessPendingScreen> createState() => _AccessPendingScreenState();
}

class _AccessPendingScreenState extends State<_AccessPendingScreen> {
  late final TextEditingController _homeController;
  late final TextEditingController _joinCodeController;
  bool _copied = false;
  bool _provisioning = false;
  String? _provisionError;

  @override
  void initState() {
    super.initState();
    _homeController = TextEditingController(text: widget.homeId);
    _joinCodeController = TextEditingController(text: widget.initialJoinCode);
  }

  @override
  void dispose() {
    _homeController.dispose();
    _joinCodeController.dispose();
    super.dispose();
  }

  Future<void> _joinWithCode() async {
    final targetHome = _homeController.text.trim();
    final code = _joinCodeController.text.trim();
    if (targetHome.isEmpty || code.isEmpty) {
      setState(() => _provisionError = 'Enter both Home ID and the hardware pairing code.');
      return;
    }
    setState(() {
      _provisioning = true;
      _provisionError = null;
    });
    try {
      final uid = widget.user.uid;
      await FirebaseFirestore.instance
          .collection('homes')
          .doc(targetHome)
          .collection('members')
          .doc(uid)
          .set({
        'role': 'member',
        'joinCode': code,
        'email': widget.user.email,
        'joinedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        widget.onChangeHomeId(targetHome);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _provisionError = 'Invalid hardware code or Home ID ($error).');
      }
    } finally {
      if (mounted) {
        setState(() => _provisioning = false);
      }
    }
  }

  Future<void> _createPersonalHome() async {
    setState(() {
      _provisioning = true;
      _provisionError = null;
    });
    try {
      final uid = widget.user.uid;
      final db = FirebaseFirestore.instance;
      final homeRef = db.collection('homes').doc(uid);
      await homeRef.set({
        'name': '${widget.user.displayName ?? 'Personal'} home',
        'ownerUid': uid,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await homeRef.collection('members').doc(uid).set({
        'role': 'owner',
        'email': widget.user.email,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await homeRef.collection('state').doc('current').set({
        'mode': 'manual',
        'motion': false,
        'lights': [false, false],
        'simulator': false,
        'connectionLabel': 'Personal cloud home',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await homeRef.collection('events').add({
        'title': 'Personal cloud home created',
        'detail': 'Provisioned isolated Firestore workspace for ${widget.user.email ?? uid}.',
        'level': 'success',
        'actorUid': uid,
        'at': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        widget.onChangeHomeId(uid);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _provisionError = error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _provisioning = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: Container(
                padding: const EdgeInsets.all(26),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Row(
                      children: [
                        LabelBadge('MEMBERSHIP REQUIRED', warning: true),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Home access pending', style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    Text(
                      'Signed in as ${widget.user.email ?? widget.user.uid}. Enter the Home ID and hardware pairing code from your device/laptop, or open your own personal cloud home.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _homeController,
                      decoration: const InputDecoration(labelText: 'Home ID (e.g. home-main)'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _joinCodeController,
                            decoration: const InputDecoration(labelText: 'Hardware pairing code'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          onPressed: _provisioning ? null : _joinWithCode,
                          child: const Text('Join home'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              'UID: ${widget.user.uid}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: widget.user.uid));
                              if (mounted) setState(() => _copied = true);
                            },
                            icon: Icon(_copied ? Icons.check : Icons.copy, size: 16),
                            label: Text(_copied ? 'Copied' : 'Copy'),
                          ),
                        ],
                      ),
                    ),
                    if (widget.errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(widget.errorText!, style: const TextStyle(fontSize: 11, color: AppColors.danger)),
                    ],
                    if (_provisionError != null) ...[
                      const SizedBox(height: 12),
                      Text(_provisionError!, style: const TextStyle(fontSize: 11, color: AppColors.danger)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _provisioning ? null : _createPersonalHome,
                      icon: const Icon(Icons.home_outlined, size: 18),
                      label: Text(_provisioning ? 'Creating personal home…' : 'Open my personal cloud home'),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _provisioning ? null : widget.onUseDemo,
                          icon: const Icon(Icons.science_outlined, size: 18),
                          label: const Text('Preview demo workspace'),
                        ),
                        TextButton.icon(
                          onPressed: _provisioning ? null : widget.onSignOut,
                          icon: const Icon(Icons.logout, size: 18),
                          label: const Text('Sign out'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class _CenteredStatusCard extends StatelessWidget {
  const _CenteredStatusCard({
    required this.title,
    required this.detail,
    this.loading = false,
  });

  final String title;
  final String detail;
  final bool loading;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading) const CircularProgressIndicator(),
                if (loading) const SizedBox(height: 18),
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(detail, style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      );
}
