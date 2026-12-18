import '../../../data/models/label_element_model.dart';
import '../../../data/models/label_model.dart';
import '../label_placeholder_resolver.dart';
import '../printer_service.dart';
import 'escpos_receipt_driver.dart';
import 'printer_driver.dart';

/// Driver ESC/POS — impressoras térmicas de cupom (bobina contínua de
/// 58/80 mm, ex.: FLY-5890C, POS-58, Elgin i9 etc.).
///
/// Diferente do TSPL, ESC/POS não posiciona elementos por coordenada:
/// imprime linha a linha. Por isso os elementos da etiqueta são
/// convertidos em fluxo de cima para baixo — agrupados em linhas pela
/// posição vertical (`y`) e, dentro da linha, ordenados por `x`. Uma
/// linha com dois elementos (ex.: "PESO" e "0,485 kg") sai com o
/// primeiro à esquerda e o último à direita, como num cupom.
///
/// O texto é enviado em ASCII puro (acentos removidos): as impressoras
/// genéricas de 58 mm variam muito na tabela de caracteres suportada, e
/// "PAO FRANCES" sempre sai legível, enquanto um acento na tabela errada
/// vira lixo.
class EscPosDriver implements PrinterDriver {
  /// [colunas]: caracteres por linha na fonte A normal — 32 para bobina
  /// de 58 mm, 48 para 80 mm.
  const EscPosDriver({this.colunas = 32, this.linhasFinais = 4});

  final int colunas;

  /// Avanço de papel ao final, para a etiqueta passar da lâmina de
  /// corte manual.
  final int linhasFinais;

  /// Tolerância (mm) para considerar dois elementos na mesma linha.
  static const _rowToleranceMm = 2.0;

  static const _esc = 0x1B;
  static const _gs = 0x1D;
  static const _lf = 0x0A;

  @override
  List<int> render(LabelModel label, LabelPrintData data) {
    final out = <int>[
      _esc, 0x40, // ESC @ — reinicia a impressora (formatação padrão)
    ];

    for (final row in _groupRows(label.elementos)) {
      _renderRow(out, row, data);
    }

    out.addAll([_esc, 0x61, 0]); // alinhamento à esquerda
    out.addAll([_esc, 0x64, linhasFinais]); // ESC d n — avança n linhas
    return out;
  }

  /// Agrupa os elementos em linhas: ordena por `y` e junta os que
  /// começam a até [_rowToleranceMm] do primeiro elemento da linha.
  List<List<LabelElementModel>> _groupRows(List<LabelElementModel> elementos) {
    final sorted = [...elementos]..sort((a, b) {
        final byY = a.y.compareTo(b.y);
        return byY != 0 ? byY : a.x.compareTo(b.x);
      });

    final rows = <List<LabelElementModel>>[];
    for (final element in sorted) {
      if (rows.isNotEmpty && (element.y - rows.last.first.y).abs() <= _rowToleranceMm) {
        rows.last.add(element);
      } else {
        rows.add([element]);
      }
    }
    for (final row in rows) {
      row.sort((a, b) => a.x.compareTo(b.x));
    }
    return rows;
  }

  void _renderRow(List<int> out, List<LabelElementModel> row, LabelPrintData data) {
    // Elementos gráficos (código de barras, QR, linha) ocupam a linha
    // inteira; são impressos cada um isoladamente.
    final texts = <(LabelElementModel, String)>[];
    for (final element in row) {
      switch (element.tipo) {
        case LabelElementType.codigoBarras:
          _renderBarcode(out, data.codigoBarras);
        case LabelElementType.qrCode:
          _renderQrCode(out, data.codigoBarras);
        case LabelElementType.linha || LabelElementType.retangulo:
          _resetStyle(out);
          _writeLine(out, '-' * colunas);
        case LabelElementType.logotipo:
          // Sem suporte a imagem de logo (igual ao TsplDriver).
          break;
        default:
          final text = _sanitize(LabelPlaceholderResolver.resolve(element, data));
          if (text.isNotEmpty) texts.add((element, text));
      }
    }

    if (texts.isEmpty) return;
    if (texts.length == 1) {
      _renderSingleText(out, texts.single.$1, texts.single.$2);
    } else {
      _renderJoinedTexts(out, texts);
    }
  }

  void _renderSingleText(List<int> out, LabelElementModel element, String text) {
    final height = _scaleFor(element);
    // Reduz a largura do caractere se o texto não couber na linha
    // ampliada (nome de produto longo em fonte grande).
    var width = height;
    while (width > 1 && text.length > colunas ~/ width) {
      width--;
    }

    out.addAll([_esc, 0x61, _alignCode(element.alinhamento)]);
    out.addAll([_esc, 0x45, element.negrito ? 1 : 0]);
    out.addAll([_gs, 0x21, ((width - 1) << 4) | (height - 1)]);
    _writeLine(out, text);
    _resetStyle(out);
  }

  /// Vários textos na mesma linha: tamanho normal, primeiro à esquerda,
  /// último à direita, intermediários separados por espaço. Se não
  /// couberem juntos, cada um vai para sua própria linha.
  void _renderJoinedTexts(List<int> out, List<(LabelElementModel, String)> texts) {
    final parts = texts.map((t) => t.$2).toList();
    final minLength = parts.join(' ').length;

    _resetStyle(out);
    out.addAll([_esc, 0x45, texts.any((t) => t.$1.negrito) ? 1 : 0]);
    if (minLength > colunas) {
      for (final part in parts) {
        _writeLine(out, part);
      }
    } else {
      final first = parts.first;
      final rest = parts.skip(1).join(' ');
      _writeLine(out, first + ' ' * (colunas - first.length - rest.length) + rest);
    }
    out.addAll([_esc, 0x45, 0]);
  }

  /// Código de barras como imagem (`GS v 0`), o mesmo do cupom de papel
  /// contínuo ([EscPosReceiptDriver.barcodeImage]): impressoras POS58
  /// como a FLY-5890C ignoram o comando `GS k`, mas todas imprimem
  /// imagem. EAN-13 quando o código é um EAN-13 válido, CODE128 nos
  /// demais casos.
  void _renderBarcode(List<int> out, String code) {
    if (code.trim().isEmpty) return;
    _resetStyle(out);
    out.addAll(EscPosReceiptDriver.barcodeImage(code));
    _resetStyle(out);
  }

  void _renderQrCode(List<int> out, String content) {
    if (content.isEmpty) return;
    final bytes = _sanitize(content).codeUnits;
    final storeLength = bytes.length + 3;
    _resetStyle(out);
    out.addAll([_esc, 0x61, 1]);
    out.addAll([_gs, 0x28, 0x6B, 4, 0, 0x31, 0x41, 0x32, 0]); // modelo 2
    out.addAll([_gs, 0x28, 0x6B, 3, 0, 0x31, 0x43, 6]); // tamanho do módulo
    out.addAll([_gs, 0x28, 0x6B, 3, 0, 0x31, 0x45, 0x31]); // correção de erro M
    out.addAll([_gs, 0x28, 0x6B, storeLength & 0xFF, storeLength >> 8, 0x31, 0x50, 0x30, ...bytes]);
    out.addAll([_gs, 0x28, 0x6B, 3, 0, 0x31, 0x51, 0x30]); // imprime
    out.add(_lf);
    out.addAll([_esc, 0x61, 0]);
  }

  /// Mesma referência do TsplDriver (`fonteTamanho / 8`), limitada a 3x
  /// para não estourar a bobina de 58 mm.
  int _scaleFor(LabelElementModel element) => (element.fonteTamanho / 8).round().clamp(1, 3);

  int _alignCode(LabelTextAlign align) => switch (align) {
        LabelTextAlign.left => 0,
        LabelTextAlign.center => 1,
        LabelTextAlign.right => 2,
      };

  void _resetStyle(List<int> out) {
    out.addAll([_esc, 0x61, 0, _esc, 0x45, 0, _gs, 0x21, 0]);
  }

  void _writeLine(List<int> out, String text) {
    out.addAll(text.codeUnits);
    out.add(_lf);
  }

  static const _accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
    'ç': 'c', 'ñ': 'n',
    'Á': 'A', 'À': 'A', 'Â': 'A', 'Ã': 'A', 'Ä': 'A',
    'É': 'E', 'È': 'E', 'Ê': 'E', 'Ë': 'E',
    'Í': 'I', 'Ì': 'I', 'Î': 'I', 'Ï': 'I',
    'Ó': 'O', 'Ò': 'O', 'Ô': 'O', 'Õ': 'O', 'Ö': 'O',
    'Ú': 'U', 'Ù': 'U', 'Û': 'U', 'Ü': 'U',
    'Ç': 'C', 'Ñ': 'N',
    'º': 'o', 'ª': 'a', '°': 'o',
  };

  /// Texto em ASCII imprimível: remove acentos e descarta qualquer
  /// caractere fora de 0x20–0x7E (incluindo quebras de linha, que
  /// quebrariam o layout).
  static String _sanitize(String text) {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      final mapped = _accents[char];
      if (mapped != null) {
        buffer.write(mapped);
      } else if (rune == 0x0A || rune == 0x0D || rune == 0x09 || rune == 0xA0) {
        buffer.write(' ');
      } else if (rune >= 0x20 && rune <= 0x7E) {
        buffer.write(char);
      }
    }
    return buffer.toString().trim();
  }
}
