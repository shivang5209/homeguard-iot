import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_theme.dart';

Future<void> showShareHomeQrDialog(BuildContext context, {required String homeId}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ShareHomeQrDialog(homeId: homeId),
  );
}

class _ShareHomeQrDialog extends StatefulWidget {
  const _ShareHomeQrDialog({required this.homeId});
  final String homeId;

  @override
  State<_ShareHomeQrDialog> createState() => _ShareHomeQrDialogState();
}

class _ShareHomeQrDialogState extends State<_ShareHomeQrDialog> {
  final _codeController = TextEditingController();
  bool _saving = false;
  bool _copied = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  String _joinUrl(String code) => Uri.https(
        'homeguard-iot-shiva.web.app',
        '/',
        {'homeId': widget.homeId, 'code': code},
      ).toString();

  Future<void> _saveJoinCode() async {
    final nextCode = _codeController.text.trim();
    if (nextCode.length < 4) {
      setState(() => _error = 'Enter at least 4 characters for the pairing code.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await FirebaseFirestore.instance
          .collection('homes')
          .doc(widget.homeId)
          .update({'joinCode': nextCode});
      if (mounted) _codeController.clear();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Share home QR'),
        content: SizedBox(
          width: 360,
          child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('homes').doc(widget.homeId).snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
              }
              final joinCode = (snapshot.data?.data()?['joinCode'] as String?)?.trim() ?? '';
              final hasCode = joinCode.isNotEmpty;
              final url = hasCode ? _joinUrl(joinCode) : null;

              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      hasCode
                          ? 'Family members can scan this QR with their phone camera, sign in with Google, and tap Join home.'
                          : 'Set a hardware pairing code for ${widget.homeId} to generate a shareable QR code.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    if (hasCode && url != null) ...[
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: QrImageView(data: url, size: 200),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.canvas,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          'Home ID: ${widget.homeId}\nCode: $joinCode',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: url));
                          if (mounted) setState(() => _copied = true);
                        },
                        icon: Icon(_copied ? Icons.check : Icons.copy, size: 16),
                        label: Text(_copied ? 'Join link copied' : 'Copy join link'),
                      ),
                      const SizedBox(height: 16),
                      const Divider(),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _codeController,
                            decoration: InputDecoration(
                              labelText: hasCode ? 'Rotate pairing code' : 'Set pairing code',
                              hintText: 'e.g. HG-4829',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _saving ? null : _saveJoinCode,
                          child: Text(_saving ? 'Saving…' : 'Save'),
                        ),
                      ],
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 11)),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      );
}
