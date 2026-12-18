import 'package:barcode/barcode.dart';

import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/weight_utils.dart';

/// Um produto do cupom em papel contínuo (ver `SalesMode.cupom`).
class ReceiptItem {
  final int produtoId;
  final String codigo;
  final String descricao;

  /// Peso em kg, ou quantidade de unidades quando [porUnidade].
  final double peso;
  final double precoKg;
  final double total;
  final String codigoBarras;
  final bool porUnidade;

  const ReceiptItem({
    required this.produtoId,
    required this.codigo,
    required this.descricao,
    required this.peso,
    required this.precoKg,
    required this.total,
    required this.codigoBarras,
    this.porUnidade = false,
  });

  String get quantidadeFormatada =>
      porUnidade ? '${peso.round()} un' : WeightUtils.format(peso);
}

/// Dados de um cupom completo: vários produtos, cada um com o seu
/// código de barras, e a quantidade de produtos no final.
class ReceiptData {
  final List<ReceiptItem> itens;
  final DateTime dataHora;
  final String? titulo;

  const ReceiptData({required this.itens, required this.dataHora, this.titulo});

  double get total => itens.fold(0, (sum, i) => sum + i.total);
}

/// Largura da bobina da impressora de cupom.
enum ReceiptPaperWidth {
  /// 58 mm (ex.: Fly 5890C / "POS58"): 32 colunas, 384 pontos.
  mm58(columns: 32, printWidthDots: 384, label: '58 mm'),

  /// 80 mm (ex.: Epson TM-T20X, Elgin i9, Bematech MP-4200 TH): 48
  /// colunas, 576 pontos.
  mm80(columns: 48, printWidthDots: 576, label: '80 mm');

  const ReceiptPaperWidth({
    required this.columns,
    required this.printWidthDots,
    required this.label,
  });

  final int columns;
  final int printWidthDots;
  final String label;

  static ReceiptPaperWidth fromName(String? name) => ReceiptPaperWidth.values
      .firstWhere((e) => e.name == name, orElse: () => ReceiptPaperWidth.mm58);
}

/// Gera os bytes ESC/POS de um cupom para impressora térmica de
/// bobina 58 mm ou 80 mm (ver [ReceiptPaperWidth]), fonte A.
///
/// Texto sai sem acentos: essas impressoras usam páginas de código
/// diferentes entre modelos, e sem acento a leitura nunca quebra.
class EscPosReceiptDriver {
  const EscPosReceiptDriver({this.paper = ReceiptPaperWidth.mm58});

  final ReceiptPaperWidth paper;

  int get columns => paper.columns;

  static const _esc = 0x1B;
  static const _gs = 0x1D;
  static const _lf = 0x0A;

  List<int> render(ReceiptData data) {
    final out = <int>[];
    void cmd(List<int> bytes) => out.addAll(bytes);
    void text(String s) => out.addAll(_ascii(s));
    void line([String s = '']) {
      text(s);
      out.add(_lf);
    }

    final separador = '-' * columns;

    cmd([_esc, 0x40]); // inicializa
    cmd([_esc, 0x61, 0x01]); // centraliza
    if (data.titulo != null && data.titulo!.trim().isNotEmpty) {
      cmd([_esc, 0x21, 0x30]); // altura e largura dupla
      line(data.titulo!);
      cmd([_esc, 0x21, 0x00]);
    }
    line(_formatDateTime(data.dataHora));
    cmd([_esc, 0x61, 0x00]);
    line(separador);

    for (var i = 0; i < data.itens.length; i++) {
      final item = data.itens[i];
      cmd([_esc, 0x45, 0x01]); // negrito
      line(_truncate('${i + 1}. ${item.descricao}', columns));
      cmd([_esc, 0x45, 0x00]);
      line(_truncate('Cod: ${item.codigo}', columns));
      final unitario = item.porUnidade
          ? '${CurrencyUtils.format(item.precoKg)}/un'
          : '${CurrencyUtils.format(item.precoKg)}/kg';
      line(_twoColumns(item.quantidadeFormatada, unitario));
      cmd([_esc, 0x45, 0x01]);
      line(_twoColumns('Total', CurrencyUtils.format(item.total)));
      cmd([_esc, 0x45, 0x00]);

      if (item.codigoBarras.isNotEmpty) {
        cmd([_esc, 0x61, 0x01]);
        out.addAll(barcodeImage(item.codigoBarras, printWidthDots: paper.printWidthDots));
        cmd([_esc, 0x61, 0x00]);
      }
      line(separador);
    }

    cmd([_esc, 0x45, 0x01]);
    cmd([_esc, 0x21, 0x10]); // altura dupla
    line(_twoColumns('QTD. PRODUTOS', '${data.itens.length}'));
    line(_twoColumns('TOTAL', CurrencyUtils.format(data.total)));
    cmd([_esc, 0x21, 0x00]);
    cmd([_esc, 0x45, 0x00]);
    line(separador);

    // Avança o papel até passar da serrilha e corta (ignorado pelas
    // impressoras sem guilhotina, como a 5890C).
    cmd([_esc, 0x64, 0x04]);
    cmd([_gs, 0x56, 0x42, 0x00]);
    return out;
  }

  /// Teste rápido de impressão do cupom, usado pela tela de
  /// configuração da impressora.
  List<int> renderTest() => render(
    ReceiptData(
      titulo: 'TESTE',
      dataHora: DateTime.now(),
      itens: const [
        ReceiptItem(
          produtoId: 0,
          codigo: '1',
          descricao: 'PRODUTO TESTE 1',
          peso: 0.512,
          precoKg: 39.90,
          total: 20.43,
          codigoBarras: '2000010020430',
        ),
        ReceiptItem(
          produtoId: 0,
          codigo: '2',
          descricao: 'PRODUTO TESTE 2',
          peso: 2,
          precoKg: 5.00,
          total: 10.00,
          codigoBarras: '2000020010001',
          porUnidade: true,
        ),
      ],
    ),
  );

  static const _barcodeHeightDots = 80;

  /// Código de barras com o número legível embaixo, igual ao da
  /// etiqueta: EAN-13 quando o código é um EAN-13 válido (o que o
  /// `BarcodeService` gera) e CODE128 nos demais casos (ex.: código
  /// importado do ERP).
  ///
  /// As barras vão como imagem (`GS v 0`) e não pelo comando de código
  /// de barras da impressora (`GS k`): várias impressoras POS58, como a
  /// Fly 5890C, ignoram o `GS k`, mas todas imprimem imagem.
  ///
  /// [printWidthDots] é a largura útil da cabeça de impressão: 384
  /// pontos na bobina de 58 mm e 576 na de 80 mm (203 DPI).
  static List<int> barcodeImage(String code, {int printWidthDots = 384}) {
    final data = code.trim();
    final ean13 = Barcode.ean13();
    final Barcode symbology =
        RegExp(r'^\d{13}$').hasMatch(data) && ean13.isValid(data)
        ? ean13
        : Barcode.code128();
    if (!symbology.isValid(data)) {
      return [..._ascii(data), _lf];
    }

    final modules = barcodeModules(symbology, data);
    // Módulo o mais largo possível (até 3 pontos), com margem de
    // silêncio de 10 módulos de cada lado para o leitor.
    final moduleDots = (printWidthDots ~/ (modules.length + 20)).clamp(1, 3);
    final barcodeWidth = modules.length * moduleDots;
    final left = ((printWidthDots - barcodeWidth) ~/ 2).clamp(
      0,
      printWidthDots,
    );

    final bytesPerRow = printWidthDots ~/ 8;
    final row = List<int>.filled(bytesPerRow, 0);
    for (var m = 0; m < modules.length; m++) {
      if (!modules[m]) continue;
      for (var d = 0; d < moduleDots; d++) {
        final x = left + m * moduleDots + d;
        if (x >= printWidthDots) break;
        row[x >> 3] |= 0x80 >> (x & 7);
      }
    }

    return [
      _esc, 0x61, 0x00, // a imagem já vem centralizada
      _gs, 0x76, 0x30, 0x00, // GS v 0: imagem raster, escala normal
      bytesPerRow & 0xFF, bytesPerRow >> 8,
      _barcodeHeightDots & 0xFF, _barcodeHeightDots >> 8,
      for (var y = 0; y < _barcodeHeightDots; y++) ...row,
      _esc, 0x61, 0x01,
      ..._ascii(data),
      _lf,
    ];
  }

  /// Barras do código, um item por módulo (`true` = barra preta),
  /// sem margem. Calculado a partir do desenho do pacote `barcode`,
  /// com o módulo sendo a barra mais estreita.
  static List<bool> barcodeModules(Barcode symbology, String data) {
    const drawWidth = 10000.0;
    final bars = symbology
        .make(data, width: drawWidth, height: 10)
        .whereType<BarcodeBar>()
        .toList();
    final moduleWidth = bars
        .map((b) => b.width)
        .reduce((a, b) => a < b ? a : b);
    final count = (drawWidth / moduleWidth).round();
    final modules = List<bool>.filled(count, false);
    for (final bar in bars.where((b) => b.black)) {
      final start = (bar.left / moduleWidth).round();
      final end = ((bar.left + bar.width) / moduleWidth).round();
      for (var m = start; m < end && m < count; m++) {
        modules[m] = true;
      }
    }
    final first = modules.indexOf(true);
    final last = modules.lastIndexOf(true);
    return first < 0 ? const [] : modules.sublist(first, last + 1);
  }

  String _twoColumns(String left, String right) {
    final space = columns - left.length - right.length;
    if (space < 1) return _truncate('$left $right', columns);
    return '$left${' ' * space}$right';
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);

  static String _formatDateTime(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  static const _accents = {
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
    'Á': 'A',
    'À': 'A',
    'Â': 'A',
    'Ã': 'A',
    'Ä': 'A',
    'É': 'E',
    'È': 'E',
    'Ê': 'E',
    'Ë': 'E',
    'Í': 'I',
    'Ì': 'I',
    'Î': 'I',
    'Ï': 'I',
    'Ó': 'O',
    'Ò': 'O',
    'Ô': 'O',
    'Õ': 'O',
    'Ö': 'O',
    'Ú': 'U',
    'Ù': 'U',
    'Û': 'U',
    'Ü': 'U',
    'Ç': 'C',
    'Ñ': 'N',
  };

  /// Converte para ASCII puro (acentos removidos, o resto vira `?`).
  static List<int> _ascii(String s) {
    final buffer = StringBuffer();
    for (final rune in s.runes) {
      final ch = String.fromCharCode(rune);
      final mapped = _accents[ch];
      if (mapped != null) {
        buffer.write(mapped);
      } else if (rune == 0xA0) {
        buffer.write(' ');
      } else if (rune >= 0x20 && rune < 0x7F) {
        buffer.write(ch);
      } else {
        buffer.write('?');
      }
    }
    return buffer.toString().codeUnits;
  }
}
