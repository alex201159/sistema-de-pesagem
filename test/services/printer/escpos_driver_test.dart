import 'package:flutter_test/flutter_test.dart';
import 'package:pesagem_totem/data/models/label_element_model.dart';
import 'package:pesagem_totem/data/models/label_model.dart';
import 'package:pesagem_totem/data/models/printer_model.dart';
import 'package:pesagem_totem/services/printer/drivers/escpos_driver.dart';
import 'package:pesagem_totem/services/printer/drivers/printer_driver.dart';
import 'package:pesagem_totem/services/printer/drivers/tspl_driver.dart';
import 'package:pesagem_totem/services/printer/printer_service.dart';

void main() {
  const driver = EscPosDriver();

  LabelPrintData buildData({String codigoBarras = '2125000208105', String produto = 'QUEIJO MUSSARELA'}) =>
      LabelPrintData(
        produto: produto,
        codigo: '125',
        peso: 0.485,
        precoKg: 42.90,
        total: 20.81,
        codigoBarras: codigoBarras,
        dataHora: DateTime(2026, 8, 25, 14, 35),
      );

  LabelModel buildLabel(List<LabelElementModel> elementos) {
    final now = DateTime(2026, 1, 1);
    return LabelModel(
      nome: 'Teste',
      larguraMm: 58,
      alturaMm: 40,
      dataCriacao: now,
      dataAtualizacao: now,
      elementos: elementos,
    );
  }

  LabelElementModel element(LabelElementType tipo, {double x = 2, double y = 2, String? texto}) =>
      LabelElementModel(
        labelId: 1,
        tipo: tipo,
        x: x,
        y: y,
        largura: 54,
        altura: 10,
        conteudoLivre: texto,
      );

  String textOf(List<int> bytes) => String.fromCharCodes(bytes);

  bool containsSequence(List<int> bytes, List<int> sequence) {
    for (var i = 0; i + sequence.length <= bytes.length; i++) {
      var match = true;
      for (var j = 0; j < sequence.length; j++) {
        if (bytes[i + j] != sequence[j]) {
          match = false;
          break;
        }
      }
      if (match) return true;
    }
    return false;
  }

  test('inicia com ESC @ e termina avançando o papel', () {
    final bytes = driver.render(buildLabel(const []), buildData());
    expect(bytes.take(2), [0x1B, 0x40]);
    expect(bytes.skip(bytes.length - 3), [0x1B, 0x64, 4]);
  });

  test('imprime o produto em ASCII, sem acentos', () {
    final label = buildLabel([element(LabelElementType.produto)]);
    final bytes = driver.render(label, buildData(produto: 'PÃO FRANCÊS'));
    expect(textOf(bytes), contains('PAO FRANCES'));
    expect(bytes.every((b) => b <= 0x7F), isTrue);
  });

  test('elementos na mesma altura saem na mesma linha, justificados', () {
    final label = buildLabel([
      element(LabelElementType.textoLivre, x: 2, y: 10, texto: 'TOTAL'),
      element(LabelElementType.total, x: 30, y: 10.5),
    ]);
    final text = textOf(driver.render(label, buildData()));
    final line = text.split('\n').firstWhere((l) => l.contains('TOTAL'));
    expect(line.endsWith('R\$ 20,81'), isTrue);
    expect(line.substring(line.indexOf('TOTAL')).length, 32);
  });

  test('código de barras sai como imagem (GS v 0), sem GS k, com o número embaixo', () {
    final label = buildLabel([element(LabelElementType.codigoBarras)]);
    final bytes = driver.render(label, buildData());
    expect(containsSequence(bytes, [0x1D, 0x76, 0x30, 0x00]), isTrue);
    expect(containsSequence(bytes, [0x1D, 0x6B]), isFalse);
    expect(containsSequence(bytes, '2125000208105'.codeUnits), isTrue);
  });

  test('código não EAN-13 também sai como imagem (CODE128)', () {
    final label = buildLabel([element(LabelElementType.codigoBarras)]);
    final bytes = driver.render(label, buildData(codigoBarras: 'ABC123'));
    expect(containsSequence(bytes, [0x1D, 0x76, 0x30, 0x00]), isTrue);
  });

  test('forProtocol escolhe o driver pelo protocolo da impressora', () {
    expect(PrinterDriver.forProtocol(PrinterProtocolType.escPos), isA<EscPosDriver>());
    expect(PrinterDriver.forProtocol(PrinterProtocolType.tspl), isA<TsplDriver>());
  });
}
