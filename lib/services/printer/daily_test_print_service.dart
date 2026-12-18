import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/app_logger.dart';
import '../../data/models/weighing_model.dart';
import '../../data/repositories/printer_repository.dart';
import '../../data/repositories/repository_providers.dart';
import '../../data/repositories/settings_repository.dart';
import 'print_queue_service.dart';
import 'printer_providers.dart';
import 'printer_service.dart';
import 'printer_service_manager.dart';
import 'receipt_printer_service.dart';

/// Resultado de [DailyTestPrintService.run], usado nos testes e no log.
enum DailyTestPrintResult {
  impresso,
  jaImpressoHoje,
  semImpressora,
  impressoraNaoConectou,
  falhou,
}

/// Segurança de abertura do dia: na primeira vez que o sistema abre
/// em cada dia, imprime uma etiqueta de teste na impressora do modo de
/// venda configurado (etiqueta ou cupom). Assim o operador confere,
/// antes da primeira venda, se a impressora está ligada, com papel e
/// imprimindo legível.
///
/// A data só é gravada quando a impressão dá certo: se a impressora
/// estiver desligada, o teste é tentado de novo na próxima abertura.
class DailyTestPrintService {
  DailyTestPrintService({
    required SettingsRepository settings,
    required PrinterRepository printers,
    required PrinterServiceManager printerManager,
    required PrintQueueService printQueue,
    required ReceiptPrinterService receiptPrinter,
    DateTime Function()? clock,
    this.connectTimeout = const Duration(seconds: 30),
    this.pollInterval = const Duration(milliseconds: 500),
  })  : _settings = settings,
        _printers = printers,
        _printerManager = printerManager,
        _printQueue = printQueue,
        _receiptPrinter = receiptPrinter,
        _clock = clock ?? DateTime.now;

  final SettingsRepository _settings;
  final PrinterRepository _printers;
  final PrinterServiceManager _printerManager;
  final PrintQueueService _printQueue;
  final ReceiptPrinterService _receiptPrinter;
  final DateTime Function() _clock;
  final Duration connectTimeout;
  final Duration pollInterval;

  static String dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<DailyTestPrintResult> run() async {
    try {
      final today = dayKey(_clock());
      final last = await _settings.getString(SettingsKeys.dailyTestPrintDate);
      if (last == today) return DailyTestPrintResult.jaImpressoHoje;

      final mode = await _settings.getSalesMode();
      final result = switch (mode) {
        SalesMode.cupom => await _printReceiptTest(),
        SalesMode.etiqueta || SalesMode.comanda => await _printLabelTest(),
      };

      if (result == DailyTestPrintResult.impresso) {
        await _settings.setString(SettingsKeys.dailyTestPrintDate, today);
        AppLogger.i('Etiqueta de teste do dia impressa ($today).');
      } else {
        AppLogger.w('Etiqueta de teste do dia não impressa: ${result.name}.');
      }
      return result;
    } catch (e, st) {
      AppLogger.e('Falha ao imprimir a etiqueta de teste do dia', e, st);
      return DailyTestPrintResult.falhou;
    }
  }

  Future<DailyTestPrintResult> _printLabelTest() async {
    if (await _printers.getDefault() == null) return DailyTestPrintResult.semImpressora;
    if (!await _waitForRealPrinter()) return DailyTestPrintResult.impressoraNaoConectou;

    final now = _clock();
    await _printQueue.enqueue(
      LabelPrintData(
        produto: 'ETIQUETA DE TESTE',
        codigo: '0',
        peso: 1.000,
        precoKg: 0.00,
        total: 0.00,
        codigoBarras: '2000000000008',
        dataHora: now,
      ),
      jobId: 'teste-diario-${now.millisecondsSinceEpoch}',
    );
    return DailyTestPrintResult.impresso;
  }

  Future<DailyTestPrintResult> _printReceiptTest() async {
    final address = await _receiptPrinter.printerAddress;
    if (address == null || address.isEmpty) return DailyTestPrintResult.semImpressora;
    await _receiptPrinter.printTest();
    return DailyTestPrintResult.impresso;
  }

  /// Espera a impressora padrão sair da simulada e conectar — ela é
  /// carregada em segundo plano logo depois que o app abre.
  Future<bool> _waitForRealPrinter() async {
    final elapsed = Stopwatch()..start();
    while (true) {
      if (!_printerManager.isSimulated &&
          _printerManager.currentStatus == PrinterConnectionStatus.conectada) {
        return true;
      }
      if (elapsed.elapsed >= connectTimeout) return false;
      await Future<void>.delayed(pollInterval);
    }
  }
}

final dailyTestPrintServiceProvider = Provider<DailyTestPrintService>((ref) {
  return DailyTestPrintService(
    settings: ref.watch(settingsRepositoryProvider),
    printers: ref.watch(printerRepositoryProvider),
    printerManager: ref.watch(printerServiceProvider),
    printQueue: ref.watch(printQueueServiceProvider),
    receiptPrinter: ref.watch(receiptPrinterServiceProvider),
  );
});
