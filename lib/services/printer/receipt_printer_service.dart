import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/printer_exception.dart';
import '../../data/repositories/repository_providers.dart';
import '../../data/repositories/settings_repository.dart';
import 'drivers/escpos_receipt_driver.dart';
import 'linux_usb_printer_service.dart';
import 'windows_usb_printer_service.dart';

/// Impressora de cupom em papel contínuo (bobina 58 mm, ESC/POS — ex.:
/// Fly 5890C), usada no modo de venda `SalesMode.cupom`.
///
/// É separada da impressora de etiquetas (`printerServiceProvider`):
/// assim a impressora de etiquetas já configurada (ex.: Elgin L42DT)
/// continua valendo para o modo etiqueta. O endereço salvo é o nome
/// da impressora no Windows, a fila do CUPS no macOS/Linux ou um
/// dispositivo `/dev/usb/lpN` no Linux.
class ReceiptPrinterService {
  ReceiptPrinterService(
    this._settings, {
    EscPosReceiptDriver driver = const EscPosReceiptDriver(),
  }) : _driver = driver;

  final SettingsRepository _settings;
  final EscPosReceiptDriver _driver;

  /// Encadeia os envios para nunca mandar dois cupons ao mesmo tempo.
  Future<void> _tail = Future.value();

  static bool get isSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  /// Impressoras instaladas que podem ser usadas para o cupom.
  static Future<List<String>> listPrinters() async {
    if (Platform.isWindows) return WindowsUsbPrinterService.listPrinters();
    if (Platform.isLinux || Platform.isMacOS) {
      return LinuxUsbPrinterService.listPrinters();
    }
    return const [];
  }

  Future<String?> get printerName =>
      _settings.getString(SettingsKeys.receiptPrinterName);

  Future<void> setPrinterName(String? name) =>
      _settings.setString(SettingsKeys.receiptPrinterName, name);

  Future<void> printReceipt(ReceiptData data) =>
      _send(_driver.render(data), 'Cupom de pesagem');

  Future<void> printTest() => _send(_driver.renderTest(), 'Teste de cupom');

  Future<void> _send(List<int> bytes, String title) {
    final previous = _tail;
    final result = previous.then((_) async {
      final name = await printerName;
      if (name == null || name.isEmpty) {
        throw const PrinterConnectionException(
          'Nenhuma impressora de cupom configurada. Escolha uma em Configurações > Impressora.',
        );
      }
      if (!isSupported) {
        throw const PrinterConnectionException(
          'Impressão de cupom em papel contínuo não disponível nesta plataforma.',
        );
      }
      if (Platform.isWindows) {
        WindowsUsbPrinterService.sendRaw(name, bytes, title: title);
      } else {
        await LinuxUsbPrinterService.sendRaw(name, bytes, title: title);
      }
    });
    _tail = result.catchError((_) {});
    return result;
  }
}

final receiptPrinterServiceProvider = Provider<ReceiptPrinterService>((ref) {
  return ReceiptPrinterService(ref.watch(settingsRepositoryProvider));
});
