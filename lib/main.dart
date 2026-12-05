import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'auth.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AuthService? auth;
  try {
    auth = await AuthService.init();
  } catch (_) {
    auth = null; // التطبيق يفتح، لكن تسجيل الدخول مش هيشتغل
  }
  runApp(PosApp(store: await PosStore.load(auth: auth)));
}

class PosApp extends StatelessWidget {
  const PosApp({super.key, required this.store});
  final PosStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) => MaterialApp(
          title: 'Khalifa Tech POS',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: store.data.settings.darkMode ? ThemeMode.dark : ThemeMode.light,
          locale: const Locale('ar', 'EG'),
          supportedLocales: const [Locale('ar', 'EG')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ListenableBuilder(
            listenable: store,
            builder: (_, __) {
              return store.user == null ? LoginScreen(store: store) : HomeScreen(store: store);
            },
          ),
        ),
      );
}
