import 'package:drift/drift.dart';

import '../../core/utils/app_logger.dart';
import 'app_database.dart';

/// Estratégia de migração do banco de dados.
///
/// Mantida separada de `app_database.dart` para que a evolução do
/// schema (novas colunas/tabelas) fique documentada e isolada em um
/// único lugar. Ao incrementar `DatabaseConstants.schemaVersion`,
/// adicionar aqui o passo correspondente em `onUpgrade`.
MigrationStrategy buildMigrationStrategy(AppDatabase db) {
  return MigrationStrategy(
    onCreate: (Migrator m) async {
      AppLogger.i('Criando schema do banco de dados (primeira execução).');
      await m.createAll();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      AppLogger.i('Migrando banco de dados da versão $from para $to.');
      if (from < 2) {
        await m.createTable(db.auditLog);
      }
      if (from < 3) {
        await m.createTable(db.employees);
        await m.createTable(db.weighingEmployees);
        await m.addColumn(db.weighingHistory, db.weighingHistory.comandaNumero);
      }
      if (from < 4) {
        // `produto_id` do histórico passa a aceitar nulo (ON DELETE SET
        // NULL), para a sincronização pela rede poder excluir produtos
        // que já foram vendidos sem perder o histórico. O SQLite não
        // altera restrições de coluna: a tabela é recriada com os mesmos
        // dados (as chaves estrangeiras ainda estão desligadas aqui —
        // só são ligadas no `beforeOpen`).
        await m.alterTable(TableMigration(db.weighingHistory));
      }
    },
    beforeOpen: (details) async {
      await db.customStatement('PRAGMA foreign_keys = ON');
      if (details.wasCreated) {
        AppLogger.i('Banco de dados criado com sucesso.');
      }
    },
  );
}
