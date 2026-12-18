import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesagem_totem/data/database/app_database.dart';
import 'package:pesagem_totem/data/models/product_model.dart';
import 'package:pesagem_totem/data/models/weighing_model.dart';
import 'package:pesagem_totem/data/repositories/product_repository.dart';
import 'package:pesagem_totem/data/repositories/weighing_repository.dart';

void main() {
  late AppDatabase db;
  late ProductRepository repository;

  setUp(() {
    db = AppDatabase.withExecutor(NativeDatabase.memory());
    repository = ProductRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  ProductModel buildProduct({String codigo = '00125', String? codigoBarras}) {
    final now = DateTime(2026, 1, 1);
    return ProductModel(
      codigo: codigo,
      plu: codigo,
      descricao: 'QUEIJO MUSSARELA',
      preco: 42.90,
      unidade: 'KG',
      validadeDias: 7,
      codigoBarras: codigoBarras,
      ativo: true,
      dataCriacao: now,
      dataAtualizacao: now,
    );
  }

  test('insere um novo produto e permite buscá-lo pelo código', () async {
    final id = await repository.upsert(buildProduct());
    expect(id, greaterThan(0));

    final found = await repository.getByCodigo('00125');
    expect(found, isNotNull);
    expect(found!.descricao, 'QUEIJO MUSSARELA');
    expect(found.preco, 42.90);
  });

  test('preserva o código de barras exatamente como importado', () async {
    await repository.upsert(buildProduct(codigoBarras: '2125000208105'));
    final found = await repository.getByCodigo('00125');
    expect(found!.codigoBarras, '2125000208105');
  });

  test('upsert com mesmo código atualiza em vez de duplicar', () async {
    await repository.upsert(buildProduct());
    await repository.upsert(buildProduct().copyWith(preco: 45.00));

    final all = await repository.getAll();
    expect(all.length, 1);
    expect(all.first.preco, 45.00);
  });

  test('search encontra por prefixo de código e por trecho da descrição', () async {
    await repository.upsert(buildProduct(codigo: '00125'));
    await repository.upsert(buildProduct(codigo: '00218').copyWith(descricao: 'MUSSARELA FATIADA'));

    final byCode = await repository.search('001');
    expect(byCode.map((p) => p.codigo), contains('00125'));

    final byName = await repository.search('muss');
    expect(byName.length, 2);
  });

  test('deactivate marca o produto como inativo e ele some do watchAll padrão', () async {
    final id = await repository.upsert(buildProduct());
    await repository.deactivate(id);

    final active = await repository.getAll();
    expect(active, isEmpty);

    final all = await repository.getAll(onlyActive: false);
    expect(all.length, 1);
    expect(all.first.ativo, isFalse);
  });

  group('deactivateByCodigos (EXCLITEM.txt)', () {
    test('desativa só os produtos com código na lista, mantendo os demais ativos', () async {
      await repository.upsert(buildProduct(codigo: '00125'));
      await repository.upsert(buildProduct(codigo: '00218'));

      final count = await repository.deactivateByCodigos(['00125']);

      expect(count, 1);
      final ativo = await repository.getByCodigo('00218');
      final inativo = await repository.getByCodigo('00125');
      expect(ativo!.ativo, isTrue);
      expect(inativo!.ativo, isFalse);
    });

    test('ignora códigos que não existem, sem lançar erro', () async {
      await repository.upsert(buildProduct(codigo: '00125'));
      final count = await repository.deactivateByCodigos(['99999']);
      expect(count, 0);
    });

    test('não reconta um produto já inativo', () async {
      final id = await repository.upsert(buildProduct(codigo: '00125'));
      await repository.deactivate(id);

      final count = await repository.deactivateByCodigos(['00125']);
      expect(count, 0);
    });

    test('lista vazia não faz nenhuma consulta desnecessária e retorna 0', () async {
      await repository.upsert(buildProduct(codigo: '00125'));
      final count = await repository.deactivateByCodigos([]);
      expect(count, 0);
    });
  });

  group('replaceAll (produtos recebidos pela rede)', () {
    test('mantém só os recebidos: os antigos são excluídos', () async {
      await repository.upsertAll([
        buildProduct(codigo: '1'),
        buildProduct(codigo: '2'),
        buildProduct(codigo: '3'),
      ]);
      await repository.deactivateByCodigos(['3']); // inativo também sai

      final excluidos = await repository.replaceAll([
        buildProduct(codigo: '2'),
        buildProduct(codigo: '4'),
      ]);

      expect(excluidos, 2);
      final todos = (await repository.getAll(onlyActive: false)).map((p) => p.codigo).toSet();
      expect(todos, {'2', '4'});
      expect(await repository.getByCodigo('1'), isNull);
    });

    test('produto já vendido é excluído e a pesagem fica no histórico', () async {
      final id = await repository.upsert(buildProduct(codigo: '1'));
      final weighings = WeighingRepository(db);
      await weighings.insert(WeighingModel(
        uuid: 'venda-1',
        dataHora: DateTime(2026, 1, 2),
        produtoId: id,
        codigo: '1',
        descricao: 'QUEIJO MUSSARELA',
        peso: 0.5,
        precoKg: 42.90,
        valorTotal: 21.45,
        statusImpressao: PrintStatus.impresso,
      ));

      await repository.replaceAll([buildProduct(codigo: '2')]);

      expect(await repository.getByCodigo('1'), isNull);
      final venda = (await db.select(db.weighingHistory).get()).single;
      expect(venda.produtoId, isNull);
      expect(venda.descricao, 'QUEIJO MUSSARELA');
      expect(venda.valorTotal, 21.45);
    });

    test('produto que tinha sido desativado volta ativo se vier de novo', () async {
      await repository.upsert(buildProduct(codigo: '1'));
      await repository.deactivateByCodigos(['1']);
      await repository.replaceAll([buildProduct(codigo: '1')]);

      final ativos = (await repository.getAll()).map((p) => p.codigo).toSet();
      expect(ativos, {'1'});
    });
  });
}
