import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesagem_totem/core/constants/app_constants.dart';
import 'package:pesagem_totem/data/database/app_database.dart';
import 'package:pesagem_totem/data/database/database_provider.dart';
import 'package:pesagem_totem/data/models/barcode_config_model.dart';
import 'package:pesagem_totem/data/models/printer_model.dart';
import 'package:pesagem_totem/data/models/product_model.dart';
import 'package:pesagem_totem/data/models/scale_model.dart';
import 'package:pesagem_totem/data/models/weighing_model.dart';
import 'package:pesagem_totem/data/repositories/repository_providers.dart';
import 'package:pesagem_totem/data/repositories/settings_repository.dart';
import 'package:pesagem_totem/features/weighing/weighing_controller.dart';
import 'package:pesagem_totem/services/barcode/barcode_service.dart';
import 'package:pesagem_totem/services/printer/drivers/escpos_receipt_driver.dart';
import 'package:pesagem_totem/services/printer/print_queue_service.dart';
import 'package:pesagem_totem/services/printer/printer_service.dart';
import 'package:pesagem_totem/services/printer/receipt_printer_service.dart';
import 'package:pesagem_totem/services/scale/scale_service.dart';
import 'package:pesagem_totem/services/scale/weight_stability_service.dart';

/// Fluxo do teclado numérico (ver `WeighingController.handleEnter`):
/// código + Enter seleciona; Enter de novo imprime / adiciona ao cupom;
/// no papel contínuo, Enter duas vezes rápido finaliza o cupom.
class _FakeScale implements ScaleService {
  final _weights = StreamController<ScaleReading>.broadcast();
  final _status = StreamController<ScaleConnectionStatus>.broadcast();

  void emit(double kg) => _weights.add(ScaleReading(kg: kg, timestamp: DateTime.now()));

  @override
  Stream<ScaleReading> get weightStream => _weights.stream;
  @override
  Stream<String> get rawLineStream => const Stream.empty();
  @override
  Stream<ScaleConnectionStatus> get connectionStatusStream => _status.stream;
  @override
  ScaleConnectionStatus get currentStatus => ScaleConnectionStatus.conectada;
  @override
  Future<void> connect(ScaleModel scale) async {}
  @override
  Future<void> disconnect() async {}
  final sent = <List<int>>[];
  @override
  Future<void> sendBytes(List<int> bytes) async => sent.add(bytes);
  @override
  void dispose() {
    _weights.close();
    _status.close();
  }
}

class _FakeLabelPrinter implements PrinterService {
  final printed = <LabelPrintData>[];

  @override
  Stream<PrinterConnectionStatus> get connectionStatusStream => const Stream.empty();
  @override
  PrinterConnectionStatus get currentStatus => PrinterConnectionStatus.conectada;
  @override
  Future<void> connect(PrinterModel printer) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> printLabel(LabelPrintData data) async => printed.add(data);
  @override
  void dispose() {}
}

class _FakeReceiptPrinter extends ReceiptPrinterService {
  _FakeReceiptPrinter(super.settings);

  final printed = <ReceiptData>[];

  @override
  Future<void> printReceipt(ReceiptData data) async => printed.add(data);
  @override
  Future<String?> get printerLabel async => 'FLY-5890C';
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late _FakeScale scale;
  late _FakeLabelPrinter labelPrinter;
  late _FakeReceiptPrinter receiptPrinter;
  late WeighingController controller;

  final now = DateTime(2026, 1, 1);
  ProductModel product(String codigo, String unidade) => ProductModel(
        codigo: codigo,
        plu: codigo,
        descricao: 'PRODUTO $codigo',
        preco: 10,
        unidade: unidade,
        ativo: true,
        dataCriacao: now,
        dataAtualizacao: now,
      );

  Future<void> setUpWith(SalesMode mode, {bool demand = false}) async {
    db = AppDatabase.withExecutor(NativeDatabase.memory());
    scale = _FakeScale();
    labelPrinter = _FakeLabelPrinter();
    final settings = SettingsRepository(db);
    await settings.setSalesMode(mode);
    await settings.setScaleDemandMode(demand);
    receiptPrinter = _FakeReceiptPrinter(settings);

    final controllerProvider =
        StateNotifierProvider.autoDispose<WeighingController, WeighingState>(
      (ref) => WeighingController(
        scaleService: scale,
        stabilityService: WeightStabilityService(),
        productRepository: ref.watch(productRepositoryProvider),
        weighingRepository: ref.watch(weighingRepositoryProvider),
        printQueueService: PrintQueueService(labelPrinter),
        barcodeService: BarcodeService(),
        settingsRepository: ref.watch(settingsRepositoryProvider),
        employeeRepository: ref.watch(employeeRepositoryProvider),
        ref: ref,
      ),
    );
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      receiptPrinterServiceProvider.overrideWithValue(receiptPrinter),
    ]);
    container.listen(controllerProvider, (_, _) {});
    controller = container.read(controllerProvider.notifier);

    final products = container.read(productRepositoryProvider);
    await products.upsert(product('10', AppConstants.defaultWeightUnit));
    await products.upsert(product('20', AppConstants.defaultUnitUnit));
    await Future<void>.delayed(Duration.zero); // carrega o modo de venda
  }

  tearDown(() async {
    // Deixa terminar os carregamentos assíncronos (configuração do
    // código de barras) antes de descartar o container.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    container.dispose();
    scale.dispose();
    await db.close();
  });

  Future<void> typeCode(String code) async {
    for (final d in code.split('')) {
      controller.appendDigit(d);
    }
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> stableWeight(double kg) async {
    for (var i = 0; i < 6; i++) {
      scale.emit(kg);
    }
    await Future<void>.delayed(Duration.zero);
  }

  group('modo etiqueta', () {
    setUp(() => setUpWith(SalesMode.etiqueta));

    test('kg: código + Enter seleciona, Enter de novo imprime', () async {
      await typeCode('10');
      await controller.handleEnter();
      expect(controller.state.selectedProduct?.codigo, '10');
      expect(labelPrinter.printed, isEmpty);

      await stableWeight(0.5);
      await controller.handleEnter();
      expect(labelPrinter.printed.single.peso, 0.5);
      expect(controller.state.selectedProduct, isNull);
    });

    test('unidade: Enter seleciona e pede a quantidade; Enter imprime', () async {
      await typeCode('20');
      await controller.handleEnter();
      expect(controller.state.porUnidade, isTrue);

      await controller.handleEnter(); // sem quantidade: não imprime
      expect(labelPrinter.printed, isEmpty);
      expect(controller.state.lastError, isNotNull);

      controller.appendQuantityDigit('3');
      await controller.handleEnter();
      expect(labelPrinter.printed.single.peso, 3);
      expect(labelPrinter.printed.single.porUnidade, isTrue);
    });

    test('produto removido do cadastro não é selecionado pelo código', () async {
      await container.read(productRepositoryProvider).deactivateByCodigos(['10']);
      await typeCode('10');
      await controller.handleEnter();
      expect(controller.state.selectedProduct, isNull);
    });

    test('primeira etiqueta já usa o prefixo salvo (2), não o padrão 21', () async {
      await container.read(settingsRepositoryProvider).setBarcodeConfig(
        const BarcodeConfigModel(prefix: '2', productDigits: 6),
      );
      await typeCode('10');
      await controller.handleEnter();
      await stableWeight(0.5);
      await controller.handleEnter();
      expect(labelPrinter.printed.single.codigoBarras, startsWith('2000010'));
    });

    test('código inexistente mostra erro', () async {
      await typeCode('999');
      await controller.handleEnter();
      expect(controller.state.selectedProduct, isNull);
      expect(controller.state.lastError, contains('999'));
    });
  });

  group('modo papel contínuo', () {
    setUp(() => setUpWith(SalesMode.cupom));

    test('Enter adiciona à lista e Enter 2x rápido finaliza o cupom', () async {
      await typeCode('10');
      await controller.handleEnter();
      await stableWeight(0.5);
      await controller.handleEnter();

      await typeCode('20');
      await controller.handleEnter();
      controller.appendQuantityDigit('2');
      await controller.handleEnter();

      expect(controller.state.receiptItems, hasLength(2));
      expect(labelPrinter.printed, isEmpty);

      // Um Enter só, logo depois de adicionar, não imprime.
      await controller.handleEnter();
      expect(receiptPrinter.printed, isEmpty);

      await controller.handleEnter();
      expect(receiptPrinter.printed.single.itens, hasLength(2));
      expect(controller.state.receiptItems, isEmpty);
    });

    test('Enter que adiciona o produto não conta para o Enter 2x', () async {
      await typeCode('20');
      await controller.handleEnter();
      controller.appendQuantityDigit('1');
      await controller.handleEnter(); // adiciona
      await controller.handleEnter(); // 1º Enter sem ação
      expect(receiptPrinter.printed, isEmpty);
      expect(controller.state.receiptItems, hasLength(1));
    });

    test('primeiro item do cupom já usa o prefixo salvo (2)', () async {
      await container.read(settingsRepositoryProvider).setBarcodeConfig(
        const BarcodeConfigModel(prefix: '2', productDigits: 6),
      );
      await typeCode('10');
      await controller.handleEnter();
      await stableWeight(0.5);
      await controller.handleEnter();
      expect(controller.state.receiptItems.single.codigoBarras, startsWith('2000010'));
    });

    test('dois Enter com intervalo longo não finalizam', () async {
      await typeCode('20');
      await controller.handleEnter();
      controller.appendQuantityDigit('1');
      await controller.handleEnter();

      await controller.handleEnter();
      await Future<void>.delayed(
        WeighingController.doubleEnterWindow + const Duration(milliseconds: 100),
      );
      await controller.handleEnter();
      expect(receiptPrinter.printed, isEmpty);
    });
  });

  group('modo demanda', () {
    setUp(() => setUpWith(SalesMode.etiqueta, demand: true));

    test('produto kg é pesado com os pedidos de 05h', () async {
      await typeCode('10');
      await controller.handleEnter();
      expect(scale.sent.last, [WeighingController.enq]);

      await Future<void>.delayed(
        WeighingController.demandPollInterval * 2 + const Duration(milliseconds: 50),
      );
      expect(scale.sent.length, greaterThanOrEqualTo(2));

      await stableWeight(0.5);
      await controller.handleEnter();
      expect(labelPrinter.printed.single.peso, 0.5);

      final enviados = scale.sent.length;
      await Future<void>.delayed(
        WeighingController.demandPollInterval * 2 + const Duration(milliseconds: 50),
      );
      expect(scale.sent.length, greaterThan(enviados)); // volta a pedir depois de imprimir
    });

    test('pede o peso 4x por segundo mesmo sem produto selecionado', () async {
      scale.sent.clear();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(scale.sent.length, inInclusiveRange(4, 6));
      expect(scale.sent.every((b) => b.length == 1 && b.first == 0x05), isTrue);
    });
  });

  test('sem modo demanda não envia nada para a balança', () async {
    await setUpWith(SalesMode.etiqueta);
    await typeCode('10');
    await controller.handleEnter();
    await Future<void>.delayed(
      WeighingController.demandPollInterval + const Duration(milliseconds: 50),
    );
    expect(scale.sent, isEmpty);
  });
}
