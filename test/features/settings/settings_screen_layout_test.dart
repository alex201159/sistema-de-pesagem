import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesagem_totem/data/database/app_database.dart';
import 'package:pesagem_totem/data/database/database_provider.dart';
import 'package:pesagem_totem/features/settings/settings_screen.dart';
import 'package:pesagem_totem/services/printer/mock_printer_service.dart';
import 'package:pesagem_totem/services/printer/printer_providers.dart';
import 'package:pesagem_totem/services/printer/printer_service_manager.dart';
import 'package:pesagem_totem/services/scale/null_scale_service.dart';
import 'package:pesagem_totem/services/scale/scale_providers.dart';
import 'package:pesagem_totem/services/scale/scale_service_manager.dart';

void main() {
  for (final size in const [Size(1440, 837), Size(1024, 768), Size(800, 1280), Size(420, 900)]) {
    testWidgets('tela de configurações em ${size.width.toInt()}x${size.height.toInt()} sem estouro',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase.withExecutor(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          scaleServiceProvider.overrideWithValue(ScaleServiceManager(NullScaleService())),
          printerServiceProvider.overrideWithValue(PrinterServiceManager(MockPrinterService())),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ));
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.text('Balança'), findsWidgets);
      expect(find.text('Sistema'), findsWidgets);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }
}
