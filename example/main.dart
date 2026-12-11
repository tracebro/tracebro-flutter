import 'package:flutter/material.dart';
import 'package:tracebro/tracebro.dart';

Future<void> main() async {
  await Tracebro.init(
    dsn: 'https://PUBLIC_KEY@your-host/api/v1/envelope/PROJECT_ID',
    appRunner: () => runApp(const MyApp()),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('Tracebro example')),
        body: Center(
          child: ElevatedButton(
            onPressed: () => throw StateError('Tracebro example error'),
            child: const Text('Throw test error'),
          ),
        ),
      ),
    );
  }
}
