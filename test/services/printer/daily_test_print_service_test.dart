import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesagem_totem/data/database/app_database.dart';
import 'package:pesagem_totem/data/models/printer_model.dart';
import 'package:pesagem_totem/data/repositories/printer_repository.dart';
import 'package:pesagem_totem/data/repositories/settings_repository.dart';
import 'package:pesagem_totem/services/printer/daily_test_print_service.dart';
import 'package:pesagem_totem/services/printer/mock_printer_service.dart';
import 'package:pesagem_totem/services/printer/print_queue_service.dart';
import 'package:pesagem_totem/services/printer/printer_service.dart';
import 'package:pesagem_totem/services/printer/printer_service_manager.dart';
import 'package:pesagem_totem/services/printer/receipt_printer_service.dart';

class _RealPrinter implements PrinterService {
  final printed = <LabelPrintData>[];
  bool fail = false;

  @override
  Stream<PrinterConnectionStatus> get connectionStatusStream => const Stream.empty();

  @override
  PrinterConnectionStatus get currentStatus => PrinterConnectionStatus.conectada;

  @override
  Future<void> connect(PrinterModel printer) async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> printLabel(LabelPrintData data) async {
    if (fail) throw Exception('sem papel');
    printed.add(data);
  }

  @override
  void dispose() {}
}

void main() {
  late AppDatabase db;
  late SettingsRepository settings;
  late PrinterRepository printers;
  late DateTime now;

  setUp(() {
    db = AppDatabase.withExecutor(NativeDatabase.memory());
    settings = SettingsRepository(db);
    printers = PrinterRepository(db);
    now = DateTime(2026, 12, 17, 7, 30);
  });

  tearDown(() => db.close());

  Future<void> saveDefaultPrinter() => printers.save(const PrinterModel(
        nome: 'Elgin L42DT',
        endereco: 'ELGIN L42DT',
        tipoConexao: PrinterTransportType.usb,
        protocolo: PrinterProtocolType.escPos,
        padrao: true,
      ));

  DailyTestPrintService build(PrinterService printer) {
    final manager = PrinterServiceManager(printer);
    return DailyTestPrintService(
      settings: settings,
      printers: printers,
      printerManager: manager,
      printQueue: PrintQueueService(manager),
      receiptPrinter: ReceiptPrinterService(settings),
      clock: () => now,
      connectTimeout: const Duration(milliseconds: 300),
      pollInterval: const Duration(milliseconds: 20),
    );
  }

  test('imprime a etiqueta de teste só na primeira abertura do dia', () async {
    await saveDefaultPrinter();
    final printer = _RealPrinter();
    final service = build(printer);

    expect(await service.run(), DailyTestPrintResult.impresso);
    expect(printer.printed.single.produto, 'ETIQUETA DE TESTE');

    now = now.add(const Duration(hours: 5));
    expect(await service.run(), DailyTestPrintResult.jaImpressoHoje);
    expect(printer.printed, hasLength(1));

    now = DateTime(2026, 12, 18, 6);
    expect(await service.run(), DailyTestPrintResult.impresso);
    expect(printer.printed, hasLength(2));
  });

  test('se a impressão falhar, tenta de novo na próxima abertura', () async {
    await saveDefaultPrinter();
    final printer = _RealPrinter()..fail = true;
    final service = build(printer);

    expect(await service.run(), DailyTestPrintResult.falhou);
    expect(await settings.getString(SettingsKeys.dailyTestPrintDate), isNull);

    printer.fail = false;
    expect(await service.run(), DailyTestPrintResult.impresso);
  });

  test('sem impressora configurada não imprime nem marca o dia', () async {
    final printer = _RealPrinter();
    expect(await build(printer).run(), DailyTestPrintResult.semImpressora);
    expect(printer.printed, isEmpty);
    expect(await settings.getString(SettingsKeys.dailyTestPrintDate), isNull);
  });

  test('não imprime na impressora simulada', () async {
    await saveDefaultPrinter();
    final mock = MockPrinterService();
    final service = build(mock);
    unawaited(mock.connect(const PrinterModel(
      nome: 'Simulada',
      endereco: 'mock://printer',
      tipoConexao: PrinterTransportType.bluetoothClassic,
      protocolo: PrinterProtocolType.escPos,
    )));

    expect(await service.run(), DailyTestPrintResult.impressoraNaoConectou);
    expect(mock.lastPrinted, isNull);
  });
}
