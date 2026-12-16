import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class FirebaseBootstrapResult {
  const FirebaseBootstrapResult({
    required this.configured,
    required this.projectId,
    required this.defaultHomeId,
    this.statusMessage,
  });

  final bool configured;
  final String projectId;
  final String defaultHomeId;
  final String? statusMessage;
}

class FirebaseBootstrap {
  static const String projectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'homeguard-iot-shiva',
  );
  static const String defaultHomeId = String.fromEnvironment(
    'HOMEGUARD_HOME_ID',
    defaultValue: 'home-main',
  );

  static const String _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const String _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const String _messagingSenderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const String _authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
  static const String _storageBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');
  static const String _measurementId = String.fromEnvironment('FIREBASE_MEASUREMENT_ID');
  static const String _googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  static bool get hasWebConfig =>
      _apiKey.isNotEmpty && _appId.isNotEmpty && _messagingSenderId.isNotEmpty;

  static FirebaseOptions? get webOptions {
    if (!hasWebConfig) return null;
    return FirebaseOptions(
      apiKey: _apiKey,
      appId: _appId,
      messagingSenderId: _messagingSenderId,
      projectId: projectId,
      authDomain: _authDomain.isNotEmpty ? _authDomain : '$projectId.firebaseapp.com',
      storageBucket: _storageBucket.isNotEmpty ? _storageBucket : '$projectId.firebasestorage.app',
      measurementId: _measurementId.isNotEmpty ? _measurementId : null,
    );
  }

  static Future<FirebaseBootstrapResult> initialize() async {
    try {
      if (kIsWeb) {
        final options = webOptions;
        if (options == null) {
          return const FirebaseBootstrapResult(
            configured: false,
            projectId: projectId,
            defaultHomeId: defaultHomeId,
            statusMessage:
                'Web Firebase config not supplied (--dart-define=FIREBASE_API_KEY=...). Running in demo mode.',
          );
        }
        await Firebase.initializeApp(options: options);
      } else {
        await Firebase.initializeApp();
        await GoogleSignIn.instance.initialize(
          serverClientId: _googleServerClientId.isNotEmpty ? _googleServerClientId : null,
        );
      }
      return const FirebaseBootstrapResult(
        configured: true,
        projectId: projectId,
        defaultHomeId: defaultHomeId,
      );
    } catch (error) {
      return FirebaseBootstrapResult(
        configured: false,
        projectId: projectId,
        defaultHomeId: defaultHomeId,
        statusMessage: kIsWeb
            ? 'Firebase web initialization failed: $error'
            : 'Android Firebase config missing or invalid (add google-services.json). Running in demo mode.',
      );
    }
  }
}
