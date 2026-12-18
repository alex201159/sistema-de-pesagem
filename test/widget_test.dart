import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pesagem_totem/app.dart';
import 'package:pesagem_totem/features/home/home_screen.dart';
import 'package:pesagem_totem/features/weighing/weighing_screen.dart';

void main() {
  testWidgets('App abre direto na tela de pesagem, com o início por baixo', (tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: App()));
    // O bootstrap assíncrono do App (modo totem, orientação — ver
    // `app.dart`) precisa de um tempo real para resolver as chamadas
    // de plataforma (SystemChrome/Wakelock); um único `pump()` sem
    // avançar o relógio deixa isso pendente na hora do teardown.
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(WeighingScreen), findsOneWidget);
    expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);
  });
}
