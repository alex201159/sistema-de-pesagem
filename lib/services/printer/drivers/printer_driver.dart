import '../../../data/models/label_model.dart';
import '../../../data/models/printer_model.dart';
import '../printer_service.dart';
import 'escpos_driver.dart';
import 'tspl_driver.dart';

/// Converte uma etiqueta (`LabelModel` + seus elementos) e os dados de
/// uma pesagem (`LabelPrintData`) nos comandos/bytes do protocolo de
/// uma impressora térmica (ver escopo, itens 28-29).
///
/// Bluetooth é apenas o transporte ([PrinterService]); ESC/POS, TSPL,
/// CPCL etc. são a linguagem de comandos gerada aqui — por isso a
/// separação: trocar de protocolo é trocar o driver, nunca o
/// transporte.
abstract class PrinterDriver {
  List<int> render(LabelModel label, LabelPrintData data);

  /// Driver do protocolo configurado na impressora
  /// ([PrinterModel.protocolo]). CPCL/ZPL ainda não têm driver próprio
  /// e caem no TSPL, o comportamento anterior.
  static PrinterDriver forProtocol(PrinterProtocolType protocolo) => switch (protocolo) {
        PrinterProtocolType.escPos => const EscPosDriver(),
        PrinterProtocolType.tspl ||
        PrinterProtocolType.cpcl ||
        PrinterProtocolType.zpl =>
          const TsplDriver(),
      };
}
