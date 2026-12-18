import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../../core/errors/printer_exception.dart';
import '../../core/utils/app_logger.dart';
import '../../data/repositories/repository_providers.dart';
import '../../data/repositories/settings_repository.dart';
import 'android_usb_printer.dart';
import 'drivers/escpos_receipt_driver.dart';
import 'linux_usb_printer_service.dart';
import 'windows_usb_printer_service.dart';

/// Uma impressora que pode ser usada para o cupom.
class ReceiptPrinterOption {
  /// Nome mostrado na tela.
  final String label;

  /// Endereço salvo: nome no Windows, fila CUPS no macOS/Linux,
  /// `/dev/usb/lpN` no Linux, `usb:vendorId:productId` (cabo OTG) ou
  /// `bt:MAC` (Bluetooth) no Android.
  final String address;

  /// Detalhe mostrado embaixo do nome (ex.: "USB (OTG)", "Bluetooth").
  final String? detail;

  const ReceiptPrinterOption({required this.label, required this.address, this.detail});
}

/// Impressora de cupom em papel contínuo (bobina 58 mm, ESC/POS — ex.:
/// Fly 5890C), usada no modo de venda `SalesMode.cupom`.
///
/// É separada da impressora de etiquetas (`printerServiceProvider`):
/// assim a impressora de etiquetas já configurada (ex.: Elgin L42DT)
/// continua valendo para o modo etiqueta.
class ReceiptPrinterService {
  ReceiptPrinterService(this._settings);

  final SettingsRepository _settings;

  /// Largura da bobina configurada (padrão 58 mm).
  Future<ReceiptPaperWidth> get paperWidth async =>
      ReceiptPaperWidth.fromName(await _settings.getString(SettingsKeys.receiptPaperWidth));

  Future<void> setPaperWidth(ReceiptPaperWidth width) =>
      _settings.setString(SettingsKeys.receiptPaperWidth, width.name);

  Future<EscPosReceiptDriver> get _driver async =>
      EscPosReceiptDriver(paper: await paperWidth);

  static const _usbPrefix = 'usb:';
  static const _btPrefix = 'bt:';

  /// Encadeia os envios para nunca mandar dois cupons ao mesmo tempo.
  Future<void> _tail = Future.value();

  static bool get isSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS || Platform.isAndroid;

  /// Impressoras disponíveis para o cupom: as instaladas no sistema
  /// (Windows/macOS/Linux) ou, no Android, as USB ligadas por OTG e as
  /// Bluetooth pareadas.
  static Future<List<ReceiptPrinterOption>> listPrinters() async {
    if (Platform.isAndroid) return _listAndroid();
    final names = Platform.isWindows
        ? WindowsUsbPrinterService.listPrinters()
        : (Platform.isLinux || Platform.isMacOS)
            ? await LinuxUsbPrinterService.listPrinters()
            : const <String>[];
    return [for (final n in names) ReceiptPrinterOption(label: n, address: n)];
  }

  static Future<List<ReceiptPrinterOption>> _listAndroid() async {
    final options = <ReceiptPrinterOption>[];
    try {
      for (final usb in await AndroidUsbPrinter.list()) {
        options.add(ReceiptPrinterOption(
          label: usb.name,
          address: '$_usbPrefix${usb.address}',
          detail: 'USB (cabo OTG)',
        ));
      }
    } catch (e, st) {
      AppLogger.e('Falha ao listar impressoras USB', e, st);
    }
    try {
      await _requestBluetoothPermission();
      if (await PrintBluetoothThermal.bluetoothEnabled) {
        for (final bt in await PrintBluetoothThermal.pairedBluetooths) {
          options.add(ReceiptPrinterOption(
            label: bt.name,
            address: '$_btPrefix${bt.macAdress}',
            detail: 'Bluetooth · ${bt.macAdress}',
          ));
        }
      }
    } catch (e, st) {
      AppLogger.e('Falha ao listar impressoras Bluetooth', e, st);
    }
    return options;
  }

  static Future<void> _requestBluetoothPermission() async {
    await [Permission.bluetoothConnect, Permission.bluetoothScan].request();
  }

  /// Endereço da impressora de cupom configurada.
  Future<String?> get printerAddress => _settings.getString(SettingsKeys.receiptPrinterName);

  /// Nome da impressora de cupom configurada, para a tela e o histórico.
  Future<String?> get printerLabel async =>
      await _settings.getString(SettingsKeys.receiptPrinterLabel) ?? await printerAddress;

  Future<void> setPrinter(ReceiptPrinterOption option) async {
    await _settings.setString(SettingsKeys.receiptPrinterName, option.address);
    await _settings.setString(SettingsKeys.receiptPrinterLabel, option.label);
  }

  Future<void> printReceipt(ReceiptData data) =>
      _send((d) => d.render(data), 'Cupom de pesagem');

  Future<void> printTest() => _send((d) => d.renderTest(), 'Teste de cupom');

  Future<void> _send(List<int> Function(EscPosReceiptDriver) build, String title) {
    final previous = _tail;
    final result = previous.then((_) async {
      final bytes = build(await _driver);
      final address = await printerAddress;
      if (address == null || address.isEmpty) {
        throw const PrinterConnectionException(
          'Nenhuma impressora de cupom configurada. Escolha uma em Configurações > Impressora.',
        );
      }
      if (Platform.isAndroid) {
        await _sendAndroid(address, bytes);
      } else if (Platform.isWindows) {
        WindowsUsbPrinterService.sendRaw(address, bytes, title: title);
      } else if (Platform.isLinux || Platform.isMacOS) {
        await LinuxUsbPrinterService.sendRaw(address, bytes, title: title);
      } else {
        throw const PrinterConnectionException(
          'Impressão de cupom em papel contínuo não disponível nesta plataforma.',
        );
      }
    });
    _tail = result.catchError((_) {});
    return result;
  }

  Future<void> _sendAndroid(String address, List<int> bytes) async {
    if (address.startsWith(_usbPrefix)) {
      await AndroidUsbPrinter.send(address.substring(_usbPrefix.length), bytes);
      return;
    }
    if (address.startsWith(_btPrefix)) {
      final mac = address.substring(_btPrefix.length);
      if (!await PrintBluetoothThermal.bluetoothEnabled) {
        throw const PrinterConnectionException('Bluetooth desligado.');
      }
      // O plugin mantém uma conexão por vez: conecta na impressora de
      // cupom a cada cupom, mesmo que outra impressora estivesse ligada.
      if (!await PrintBluetoothThermal.connect(macPrinterAddress: mac)) {
        throw PrinterConnectionException('Não foi possível conectar na impressora $mac.');
      }
      if (!await PrintBluetoothThermal.writeBytes(bytes)) {
        throw const PrinterConnectionException('Falha ao enviar o cupom por Bluetooth.');
      }
      return;
    }
    throw PrinterConnectionException(
      'Impressora de cupom "$address" não é válida no Android. Escolha outra em '
      'Configurações > Impressora.',
    );
  }
}

final receiptPrinterServiceProvider = Provider<ReceiptPrinterService>((ref) {
  return ReceiptPrinterService(ref.watch(settingsRepositoryProvider));
});
