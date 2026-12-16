import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase/firebase_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final bootstrap = await FirebaseBootstrap.initialize();
  runApp(HomeGuardApp(bootstrap: bootstrap));
}
