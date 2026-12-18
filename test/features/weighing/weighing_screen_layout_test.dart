import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesagem_totem/data/database/app_database.dart';
import 'package:pesagem_totem/data/database/database_provider.dart';
import 'package:pesagem_totem/data/models/printer_model.dart';
import 'package:pesagem_totem/data/models/scale_model.dart';
import 'package:pesagem_totem/data/models/weighing_model.dart';
import 'package:pesagem_totem/data/repositories/settings_repository.dart';
import 'package:pesagem_totem/features/weighing/weighing_controller.dart';
import 'package:pesagem_totem/features/weighing/weighing_screen.dart';
import 'package:pesagem_totem/services/printer/printer_providers.dart';
import 'package:pesagem_totem/services/printer/printer_service.dart';
import 'package:pesagem_totem/services/printer/printer_service_manager.dart';
import 'package:pesagem_totem/services/scale/scale_providers.dart';
import 'package:pesagem_totem/services/scale/scale_service.dart';
import 'package:pesagem_totem/services/scale/scale_service_manager.dart';

class _FakeScale implements ScaleService {
  @override
  Stream<ScaleReading> get weightStream => const Stream.empty();
  @override
  Stream<String> get rawLineStream => const Stream.empty();
  @override
  Stream<ScaleConnectionStatus> get connectionStatusStream => const Stream.empty();
  @override
  ScaleConnectionStatus get currentStatus => ScaleConnectionStatus.conectada;
  @override
  Future<void> connect(ScaleModel scale) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> sendBytes(List<int> bytes) async {}
  @override
  void dispose() {}
}

class _FakePrinter implements PrinterService {
  @override
  Stream<PrinterConnectionStatus> get connectionStatusStream => const Stream.empty();
  @override
  PrinterConnectionStatus get currentStatus => PrinterConnectionStatus.conectada;
  @override
  Future<void> connect(PrinterModel printer) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> printLabel(LabelPrintData data) async {}
  @override
  void dispose() {}
}

/// A tela de pesagem não pode estourar ("BOTTOM OVERFLOWED") no
/// tamanho da janela do PC/totem, no modo papel contínuo com aviso.
void main() {
  for (final size in const [Size(1440, 837), Size(1280, 720), Size(1920, 1080)]) {
    testWidgets('papel contínuo em ${size.width.toInt()}x${size.height.toInt()} sem estouro',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = AppDatabase.withExecutor(NativeDatabase.memory());
      await tester.runAsync(() => SettingsRepository(db).setSalesMode(SalesMode.cupom));

      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          scaleServiceProvider.overrideWithValue(ScaleServiceManager(_FakeScale())),
          printerServiceProvider.overrideWith(
            (ref) => PrinterServiceManager(_FakePrinter()),
          ),
        ],
        child: const MaterialApp(home: WeighingScreen()),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();

      final element = tester.element(find.byType(WeighingScreen));
      final container = ProviderScope.containerOf(element);
      final controller = container.read(weighingControllerProvider.notifier);
      expect(controller.state.modoCupom, isTrue);
      // ignore: invalid_use_of_protected_member
      controller.state = controller.state.copyWith(
        lastReceiptMessage: 'Cupom impresso: 1 produto(s) · R\$ 54,95.',
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('AGUARDANDO PESO'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    });
  }
}
