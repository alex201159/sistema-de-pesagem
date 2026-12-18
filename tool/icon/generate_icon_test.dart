// Gera o ícone do sistema em todos os tamanhos (Windows .ico, Android,
// macOS e uma prévia em 1024 px). Desenhado em código, sem fontes, para
// sair igual em qualquer máquina.
//
// Rodar: flutter test tool/icon/generate_icon_test.dart
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _bgTop = Color(0xFF2E9E4A);
const _bgBottom = Color(0xFF0B3D17);
const _lime = Color(0xFFB9F46A);
const _displayBg = Color(0xFF0E2A14);

/// Desenha o ícone num quadrado de lado [s]. Em tamanhos pequenos tira
/// os detalhes que virariam borrão.
void paintIcon(Canvas canvas, double s) {
  final small = s <= 32;
  final rect = Rect.fromLTWH(0, 0, s, s);

  // Fundo: quadrado arredondado em degradê com brilho no topo.
  final bg = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.22));
  canvas.drawRRect(
    bg,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [_bgTop, _bgBottom],
      ).createShader(rect),
  );
  if (!small) {
    canvas.save();
    canvas.clipRRect(bg);
    canvas.drawCircle(
      Offset(s * 0.18, s * 0.05),
      s * 0.62,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: Offset(s * 0.18, s * 0.05), radius: s * 0.62)),
    );
    canvas.restore();
  }

  final white = Paint()..color = Colors.white;
  final shadow = Paint()
    ..color = Colors.black.withValues(alpha: 0.28)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.025);

  // Prato da balança.
  final plate = RRect.fromRectAndRadius(
    Rect.fromLTRB(s * 0.17, s * 0.24, s * 0.83, s * 0.33),
    Radius.circular(s * 0.045),
  );
  // Haste entre o prato e o corpo.
  final neck = Rect.fromLTRB(s * 0.43, s * 0.32, s * 0.57, s * 0.42);
  // Corpo (levemente trapezoidal).
  final body = Path()
    ..moveTo(s * 0.28, s * 0.42)
    ..lineTo(s * 0.72, s * 0.42)
    ..quadraticBezierTo(s * 0.76, s * 0.42, s * 0.765, s * 0.46)
    ..lineTo(s * 0.82, s * 0.78)
    ..quadraticBezierTo(s * 0.83, s * 0.82, s * 0.78, s * 0.82)
    ..lineTo(s * 0.22, s * 0.82)
    ..quadraticBezierTo(s * 0.17, s * 0.82, s * 0.18, s * 0.78)
    ..lineTo(s * 0.235, s * 0.46)
    ..quadraticBezierTo(s * 0.24, s * 0.42, s * 0.28, s * 0.42)
    ..close();

  if (!small) {
    canvas.save();
    canvas.translate(0, s * 0.02);
    canvas.drawRRect(plate, shadow);
    canvas.drawPath(body, shadow);
    canvas.restore();
  }
  canvas.drawRRect(plate, white);
  canvas.drawRect(
    neck,
    Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFC9DECB), Color(0xFFEFF7EF), Color(0xFFC9DECB)],
      ).createShader(neck),
  );
  canvas.drawPath(
    body,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, Color(0xFFE3EFE4)],
      ).createShader(Rect.fromLTRB(0, s * 0.42, s, s * 0.82)),
  );

  // Visor com código de barras em verde-limão.
  final display = RRect.fromRectAndRadius(
    Rect.fromLTRB(s * 0.29, s * 0.50, s * 0.71, s * 0.70),
    Radius.circular(s * 0.03),
  );
  canvas.drawRRect(display, Paint()..color = _displayBg);
  final lime = Paint()..color = _lime;
  if (small) {
    // Só três barras grossas.
    for (final x in [0.35, 0.47, 0.59]) {
      canvas.drawRect(Rect.fromLTWH(s * x, s * 0.54, s * 0.07, s * 0.12), lime);
    }
  } else {
    const pattern = [2, 1, 1, 3, 1, 2, 1, 1, 2, 1, 3, 1, 1, 2, 1, 1, 2];
    final unit = (s * 0.36) / pattern.fold<int>(0, (a, b) => a + b + 1);
    var x = s * 0.32;
    for (final w in pattern) {
      canvas.drawRect(Rect.fromLTWH(x, s * 0.535, unit * w, s * 0.13), lime);
      x += unit * (w + 1);
    }
  }

  // Pezinhos.
  if (!small) {
    final feet = Paint()..color = const Color(0xFFCFE3D1);
    for (final x in [0.27, 0.65]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(s * x, s * 0.81, s * 0.08, s * 0.035),
          Radius.circular(s * 0.012),
        ),
        feet,
      );
    }
  }
}

Future<Uint8List> renderPng(int size) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  paintIcon(canvas, size.toDouble());
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Arquivo .ico com as imagens em PNG (aceito desde o Windows Vista).
Uint8List buildIco(Map<int, Uint8List> pngs) {
  final entries = pngs.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
  final header = BytesBuilder();
  void u16(int v) => header.add([v & 0xFF, v >> 8]);
  void u32(int v) => header.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, v >> 24]);
  u16(0);
  u16(1);
  u16(entries.length);
  var offset = 6 + 16 * entries.length;
  for (final e in entries) {
    header.add([e.key >= 256 ? 0 : e.key, e.key >= 256 ? 0 : e.key, 0, 0]);
    u16(1);
    u16(32);
    u32(e.value.length);
    u32(offset);
    offset += e.value.length;
  }
  for (final e in entries) {
    header.add(e.value);
  }
  return header.toBytes();
}

void main() {
  test('gera o ícone do sistema', () async {
    final root = Directory.current.path;
    Future<void> write(String path, int size) async {
      final file = File('$root/$path');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(await renderPng(size));
    }

    final ico = <int, Uint8List>{};
    for (final size in [16, 20, 24, 32, 40, 48, 64, 128, 256]) {
      ico[size] = await renderPng(size);
    }
    File('$root/windows/runner/resources/app_icon.ico').writeAsBytesSync(buildIco(ico));

    await write('assets/icon/app_icon.png', 1024);

    const android = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192};
    for (final e in android.entries) {
      await write('android/app/src/main/res/mipmap-${e.key}/ic_launcher.png', e.value);
    }

    for (final size in [16, 32, 64, 128, 256, 512, 1024]) {
      await write('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png', size);
    }
  });
}
