import 'package:flutter/services.dart';

import '../../core/errors/printer_exception.dart';

/// Impressora USB ligada por cabo OTG no Android (ex.: Fly 5890C) —
/// ponte para o código nativo em `UsbPrinterChannel.kt`, que envia os
/// bytes crus por bulk transfer.
class AndroidUsbPrinter {
  AndroidUsbPrinter._();

  static const _channel = MethodChannel('pesagem_totem/usb_printer');

  /// Impressoras USB conectadas: `(nome, endereço "vendorId:productId")`.
  static Future<List<({String name, String address})>> list() async {
    final result = await _channel.invokeListMethod<Map<Object?, Object?>>('list') ?? const [];
    return [
      for (final item in result)
        (name: item['name'] as String? ?? 'Impressora USB', address: item['address'] as String),
    ];
  }

  static Future<void> send(String address, List<int> bytes) async {
    try {
      await _channel.invokeMethod<bool>('print', {
        'address': address,
        'bytes': Uint8List.fromList(bytes),
      });
    } on PlatformException catch (e) {
      throw PrinterConnectionException(e.message ?? 'Falha ao imprimir na impressora USB.');
    }
  }
}
