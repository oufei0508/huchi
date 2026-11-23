import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/app_info.dart';
import 'core/database/app_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await AppDatabase.migrateLegacyWindowsData();
    runApp(ShijiApp(await AppDependencies.create()));
  } catch (e) {
    // Local storage could not be opened; say so instead of a blank window.
    runApp(
      MaterialApp(
        title: AppInfo.name,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('${AppInfo.name} 無法開啟本機資料庫：\n$e'),
            ),
          ),
        ),
      ),
    );
  }
}
