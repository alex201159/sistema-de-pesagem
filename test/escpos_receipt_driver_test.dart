import 'package:barcode/barcode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesagem_totem/services/printer/drivers/escpos_receipt_driver.dart';

/// Posições dos comandos de imagem raster (GS v 0) nos bytes.
List<int> _rasterStarts(List<int> bytes) => [
  for (var i = 0; i < bytes.length - 3; i++)
    if (bytes[i] == 0x1D && bytes[i + 1] == 0x76 && bytes[i + 2] == 0x30) i,
];

/// Primeira linha da imagem raster que começa em [start], como bits.
List<bool> _firstRow(List<int> bytes, int start) {
  final widthBytes = bytes[start + 4] | (bytes[start + 5] << 8);
  final row = bytes.sublist(start + 8, start + 8 + widthBytes);
  return [
    for (final b in row)
      for (var bit = 7; bit >= 0; bit--) (b >> bit) & 1 == 1,
  ];
}

/// Remove a margem e reduz cada barra à largura de um módulo.
List<bool> _modules(List<bool> row, int moduleDots) {
  final first = row.indexOf(true);
  final last = row.lastIndexOf(true);
  return [for (var x = first; x <= last; x += moduleDots) row[x]];
}

/// Codificação EAN-13 de referência, direto da especificação, para
/// conferir as barras sem depender do pacote `barcode`.
List<bool> _ean13(String code) {
  const l = [
    '0001101',
    '0011001',
    '0010011',
    '0111101',
    '0100011',
    '0110001',
    '0101111',
    '0111011',
    '0110111',
    '0001011',
  ];
  const parity = [
    'LLLLLL',
    'LLGLGG',
    'LLGGLG',
    'LLGGGL',
    'LGLLGG',
    'LGGLLG',
    'LGGGLL',
    'LGLGLG',
    'LGLGGL',
    'LGGLGL',
  ];
  String r(int d) => l[d].split('').map((c) => c == '0' ? '1' : '0').join();
  String g(int d) => r(d).split('').reversed.join();
  final d = code.split('').map(int.parse).toList();
  final p = parity[d[0]];
  final bits = StringBuffer('101');
  for (var i = 1; i <= 6; i++) {
    bits.write(p[i - 1] == 'L' ? l[d[i]] : g(d[i]));
  }
  bits.write('01010');
  for (var i = 7; i <= 12; i++) {
    bits.write(r(d[i]));
  }
  bits.write('101');
  return bits.toString().split('').map((c) => c == '1').toList();
}

void main() {
  const driver = EscPosReceiptDriver();

  test(
    'cupom tem uma imagem de código de barras por produto e a quantidade no final',
    () {
      final bytes = driver.renderTest();
      final text = String.fromCharCodes(bytes);
      expect(_rasterStarts(bytes), hasLength(2));
      expect(text, contains('QTD. PRODUTOS'));
      expect(text, contains('PRODUTO TESTE 1'));
      expect(text, contains('2000010020430'));
      expect(bytes.every((b) => b >= 0 && b < 0x100), isTrue);
    },
  );

  test('barras do EAN-13 batem com a especificação do código', () {
    final bytes = driver.renderTest();
    final row = _firstRow(bytes, _rasterStarts(bytes).first);
    expect(_modules(row, 3), _ean13('2000010020430'));
  });

  test('código fora do padrão EAN-13 sai em CODE128', () {
    final bytes = driver.render(
      ReceiptData(
        dataHora: DateTime(2026, 1, 1),
        itens: const [
          ReceiptItem(
            produtoId: 1,
            codigo: '9',
            descricao: 'Pão de açúcar',
            peso: 1,
            precoKg: 2,
            total: 2,
            codigoBarras: 'ABC123',
          ),
        ],
      ),
    );
    expect(String.fromCharCodes(bytes), contains('Pao de acucar'));
    final row = _firstRow(bytes, _rasterStarts(bytes).single);
    final expected = EscPosReceiptDriver.barcodeModules(
      Barcode.code128(),
      'ABC123',
    );
    // CODE128: começa com um dos inícios A/B/C e termina com o fim.
    expect(
      expected.take(11).map((b) => b ? 1 : 0).join(),
      isIn(['11010000100', '11010010000', '11010011100']),
    );
    expect(
      expected.skip(expected.length - 13).map((b) => b ? 1 : 0).join(),
      '1100011101011',
    );
    expect(_modules(row, 3), expected);
  });
  test('papel de 80 mm usa 48 colunas e imagem de 576 pontos', () {
    const wide = EscPosReceiptDriver(paper: ReceiptPaperWidth.mm80);
    final bytes = wide.renderTest();
    final start = _rasterStarts(bytes).first;
    expect(bytes[start + 4] | (bytes[start + 5] << 8), 576 ~/ 8);
    expect(String.fromCharCodes(bytes), contains('-' * 48));
    expect(_modules(_firstRow(bytes, start), 3), _ean13('2000010020430'));

    final narrow = driver.renderTest();
    final s = _rasterStarts(narrow).first;
    expect(narrow[s + 4] | (narrow[s + 5] << 8), 384 ~/ 8);
    expect(String.fromCharCodes(narrow), isNot(contains('-' * 33)));
  });
}
