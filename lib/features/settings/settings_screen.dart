import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../data/repositories/repository_providers.dart';
import '../../services/printer/printer_providers.dart';
import '../../services/printer/printer_service.dart';
import '../../services/scale/scale_providers.dart';
import '../../services/scale/scale_service.dart';
import '../employees/employees_screen.dart';
import '../history/history_screen.dart';
import '../import/import_history_screen.dart';
import '../import/import_screen.dart';
import '../labels/barcode_settings_screen.dart';
import '../labels/label_settings_screen.dart';
import '../products/products_screen.dart';
import 'network_settings_screen.dart';
import 'printer_settings_screen.dart';
import 'scale_settings_screen.dart';
import 'system_settings_screen.dart';

/// Hub de configurações do sistema (ver escopo, item 46), no formato de
/// painel: indicadores ao vivo no topo, os equipamentos em destaque e
/// as demais opções numa grade uniforme.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _maxContentWidth = 1400.0;

  static final _options = <_Option>[
    _Option(
      icon: Icons.inventory_2_rounded,
      title: 'Produtos',
      subtitle: 'Consultar os produtos cadastrados',
      category: 'Cadastros',
      color: const Color(0xFF43A047),
      builder: (_) => const ProductsScreen(),
    ),
    _Option(
      icon: Icons.badge_rounded,
      title: 'Funcionários',
      subtitle: 'Atendentes vinculados às vendas por comanda',
      category: 'Cadastros',
      color: const Color(0xFFE91E63),
      builder: (_) => const EmployeesScreen(),
    ),
    _Option(
      icon: Icons.receipt_long_rounded,
      title: 'Histórico de Vendas',
      subtitle: 'Pesagens impressas, filtros e reimpressão',
      category: 'Vendas',
      color: const Color(0xFF1E88E5),
      builder: (_) => const HistoryScreen(),
    ),
    _Option(
      icon: Icons.label_rounded,
      title: 'Etiquetas',
      subtitle: 'Perfis de layout e editor visual das etiquetas',
      category: 'Impressão',
      color: const Color(0xFFF57C00),
      builder: (_) => const LabelSettingsScreen(),
    ),
    _Option(
      icon: Icons.qr_code_2_rounded,
      title: 'Código de Barras',
      subtitle: 'Prefixo, dígitos do código e o que o valor representa',
      category: 'Impressão',
      color: const Color(0xFF8E24AA),
      builder: (_) => const BarcodeSettingsScreen(),
    ),
    _Option(
      icon: Icons.cloud_upload_rounded,
      title: 'Importação',
      subtitle: 'Importar o arquivo de produtos manualmente',
      category: 'Importação',
      color: const Color(0xFF00ACC1),
      builder: (_) => const ImportScreen(),
    ),
    _Option(
      icon: Icons.history_rounded,
      title: 'Histórico de Importações',
      subtitle: 'Arquivos já importados e seus resultados',
      category: 'Importação',
      color: const Color(0xFF8D6E63),
      builder: (_) => const ImportHistoryScreen(),
    ),
    _Option(
      icon: Icons.lan_rounded,
      title: 'Rede',
      subtitle: 'Sincronização pela rede e pasta compartilhada',
      category: 'Rede',
      color: const Color(0xFF3949AB),
      builder: (_) => const NetworkSettingsScreen(),
    ),
    _Option(
      icon: Icons.tune_rounded,
      title: 'Sistema',
      subtitle: 'Modo totem, orientação da tela e auditoria',
      category: 'Sistema',
      color: const Color(0xFF546E7A),
      builder: (_) => const SystemSettingsScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F3),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final padding = width >= 900 ? 32.0 : 16.0;
          return SingleChildScrollView(
            child: Column(
              children: [
                _Header(padding: padding),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _maxContentWidth),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(padding, 28, padding, 40),
                      child: _Body(options: _options),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Option {
  final IconData icon;
  final String title;
  final String subtitle;
  final String category;
  final Color color;
  final WidgetBuilder builder;

  const _Option({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.color,
    required this.builder,
  });
}

void _open(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context).push(MaterialPageRoute(builder: builder));

String _formatKg(double kg) => '${kg.toStringAsFixed(3).replaceAll('.', ',')} kg';

// ---------------------------------------------------------------------------
// Estado dos equipamentos
// ---------------------------------------------------------------------------

class _StatusInfo {
  final String label;
  final Color color;
  final IconData icon;
  final bool ok;
  const _StatusInfo(this.label, this.color, this.icon, {this.ok = false});
}

_StatusInfo _scaleStatus(WidgetRef ref) {
  final status = ref.watch(scaleConnectionStatusProvider).valueOrNull ??
      ref.read(scaleServiceProvider).currentStatus;
  return switch (status) {
    ScaleConnectionStatus.conectada => const _StatusInfo(
        'Conectada',
        AppColors.statusOk,
        Icons.check_circle_rounded,
        ok: true,
      ),
    ScaleConnectionStatus.conectando =>
      const _StatusInfo('Conectando', AppColors.statusWarning, Icons.sync_rounded),
    ScaleConnectionStatus.semBalanca =>
      const _StatusInfo('Não configurada', AppColors.textSecondary, Icons.help_rounded),
    ScaleConnectionStatus.erro =>
      const _StatusInfo('Com erro', AppColors.statusError, Icons.error_rounded),
  };
}

_StatusInfo _printerStatus(WidgetRef ref) {
  final status = ref.watch(printerConnectionStatusProvider).valueOrNull ??
      ref.read(printerServiceProvider).currentStatus;
  return switch (status) {
    PrinterConnectionStatus.conectada => const _StatusInfo(
        'Conectada',
        AppColors.statusOk,
        Icons.check_circle_rounded,
        ok: true,
      ),
    PrinterConnectionStatus.conectando =>
      const _StatusInfo('Conectando', AppColors.statusWarning, Icons.sync_rounded),
    PrinterConnectionStatus.desconectada =>
      const _StatusInfo('Desconectada', AppColors.textSecondary, Icons.link_off_rounded),
    PrinterConnectionStatus.erro =>
      const _StatusInfo('Com erro', AppColors.statusError, Icons.error_rounded),
  };
}

final _productCountProvider = FutureProvider.autoDispose<int>(
  (ref) => ref.watch(productRepositoryProvider).count(),
);

// ---------------------------------------------------------------------------
// Cabeçalho com indicadores
// ---------------------------------------------------------------------------

class _Header extends ConsumerWidget {
  final double padding;
  const _Header({required this.padding});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = _scaleStatus(ref);
    final printer = _printerStatus(ref);
    final weight = ref.watch(scaleWeightStreamProvider).valueOrNull?.kg;
    final products = ref.watch(_productCountProvider).valueOrNull;

    final kpis = [
      _Kpi(
        icon: Icons.scale_rounded,
        label: 'BALANÇA',
        value: scale.ok && weight != null ? _formatKg(weight) : scale.label,
        status: scale,
      ),
      _Kpi(
        icon: Icons.print_rounded,
        label: 'IMPRESSORA',
        value: printer.label,
        status: printer,
      ),
      _Kpi(
        icon: Icons.inventory_2_rounded,
        label: 'PRODUTOS',
        value: products == null ? '—' : '$products cadastrados',
        status: const _StatusInfo('Ativos', AppColors.statusOk, Icons.check_circle_rounded, ok: true),
      ),
    ];

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B2E13), Color(0xFF145A24), Color(0xFF1E7A34)],
        ),
      ),
      child: Stack(
        children: [
          // Formas decorativas suaves.
          Positioned(
            right: -80,
            top: -120,
            child: _Blob(size: 320, color: Colors.white.withValues(alpha: 0.05)),
          ),
          Positioned(
            right: 180,
            bottom: -140,
            child: _Blob(size: 260, color: Colors.white.withValues(alpha: 0.04)),
          ),
          SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: SettingsScreen._maxContentWidth),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(padding - 8, 12, padding, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Voltar',
                            color: Colors.white,
                            iconSize: 26,
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Configurações',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Painel de controle do sistema de pesagem',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.75),
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: LayoutBuilder(
                          builder: (context, c) {
                            if (c.maxWidth < 700) {
                              return Column(
                                children: [
                                  for (final k in kpis) ...[k, const SizedBox(height: 12)],
                                ],
                              );
                            }
                            return Row(
                              children: [
                                for (var i = 0; i < kpis.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 16),
                                  Expanded(child: kpis[i]),
                                ],
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  final double size;
  final Color color;
  const _Blob({required this.size, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );
}

class _Kpi extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final _StatusInfo status;

  const _Kpi({
    required this.icon,
    required this.label,
    required this.value,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final dot = status.ok ? const Color(0xFF7CF29A) : status.color;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: dot.withValues(alpha: 0.7), blurRadius: 6)],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Corpo: equipamentos em destaque + grade de opções
// ---------------------------------------------------------------------------

class _Body extends ConsumerWidget {
  final List<_Option> options;
  const _Body({required this.options});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = _scaleStatus(ref);
    final printer = _printerStatus(ref);
    final weight = ref.watch(scaleWeightStreamProvider).valueOrNull?.kg;

    final scaleCard = _EquipmentCard(
      icon: Icons.scale_rounded,
      title: 'Balança',
      subtitle: 'Porta serial, velocidade, modo demanda (05h) e recorte do peso',
      colors: const [Color(0xFF00897B), Color(0xFF00695C)],
      status: scale,
      highlight: scale.ok && weight != null ? _formatKg(weight) : null,
      onTap: () => _open(context, (_) => const ScaleSettingsScreen()),
    );
    final printerCard = _EquipmentCard(
      icon: Icons.print_rounded,
      title: 'Impressora',
      subtitle: 'Etiquetas e cupom: USB, Bluetooth, linguagem e impressão de teste',
      colors: const [Color(0xFF3F51B5), Color(0xFF283593)],
      status: printer,
      onTap: () => _open(context, (_) => const PrinterSettingsScreen()),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const gap = 20.0;
        final columns = width >= 1000
            ? 3
            : width >= 620
                ? 2
                : 1;
        final tileWidth = (width - gap * (columns - 1)) / columns;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionTitle(
              title: 'Equipamentos',
              caption: 'Conexão e ajustes da balança e da impressora',
            ),
            if (width >= 760)
              Row(
                children: [
                  Expanded(child: scaleCard),
                  const SizedBox(width: gap),
                  Expanded(child: printerCard),
                ],
              )
            else ...[
              scaleCard,
              const SizedBox(height: gap),
              printerCard,
            ],
            const SizedBox(height: 36),
            const _SectionTitle(
              title: 'Configurações gerais',
              caption: 'Etiquetas, cadastros, vendas, importação e sistema',
            ),
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final option in options)
                  SizedBox(width: tileWidth, child: _OptionTile(option: option)),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String caption;
  const _SectionTitle({required this.title, required this.caption});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

/// Mouse por cima: levanta o bloco e acende a cor dele.
mixin _HoverState<T extends StatefulWidget> on State<T> {
  bool hover = false;

  Widget hoverable(Widget child) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: child,
      );
}

class _EquipmentCard extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> colors;
  final _StatusInfo status;
  final String? highlight;
  final VoidCallback onTap;

  const _EquipmentCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.status,
    required this.onTap,
    this.highlight,
  });

  @override
  State<_EquipmentCard> createState() => _EquipmentCardState();
}

class _EquipmentCardState extends State<_EquipmentCard> with _HoverState {
  @override
  Widget build(BuildContext context) {
    final w = widget;
    final base = w.colors.first;
    return hoverable(
      AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        height: 210,
        transform: Matrix4.translationValues(0, hover ? -4 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: w.colors,
          ),
          boxShadow: [
            BoxShadow(
              color: base.withValues(alpha: hover ? 0.45 : 0.28),
              blurRadius: hover ? 30 : 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: w.onTap,
              child: Stack(
                children: [
                  Positioned(
                    right: -40,
                    top: -60,
                    child: _Blob(size: 220, color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  Positioned(
                    right: 40,
                    bottom: -90,
                    child: _Blob(size: 180, color: Colors.white.withValues(alpha: 0.06)),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                              ),
                              child: Icon(w.icon, color: Colors.white, size: 34),
                            ),
                            const SizedBox(width: 18),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    w.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 26,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    w.subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.82),
                                      fontSize: 14,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (w.highlight != null) ...[
                              const SizedBox(width: 12),
                              Text(
                                w.highlight!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ],
                        ),
                        const Spacer(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: _StatusPill(
                                status: w.status,
                                background: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 12),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                              decoration: BoxDecoration(
                                color: hover ? Colors.white : Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'CONFIGURAR',
                                    style: TextStyle(
                                      color: hover ? base : Colors.white,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.8,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 18,
                                    color: hover ? base : Colors.white,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionTile extends StatefulWidget {
  final _Option option;
  const _OptionTile({required this.option});

  @override
  State<_OptionTile> createState() => _OptionTileState();
}

class _OptionTileState extends State<_OptionTile> with _HoverState {
  @override
  Widget build(BuildContext context) {
    final o = widget.option;
    final color = o.color;
    final light = Color.lerp(color, Colors.white, 0.3)!;

    return hoverable(
      AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        constraints: const BoxConstraints(minHeight: 128),
        transform: Matrix4.translationValues(0, hover ? -3 : 0, 0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: hover ? color.withValues(alpha: 0.55) : const Color(0xFFE3EAE6),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: hover ? color.withValues(alpha: 0.18) : const Color(0x0F0B2E13),
              blurRadius: hover ? 24 : 10,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _open(context, o.builder),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [light, color],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: hover ? 0.45 : 0.3),
                          blurRadius: hover ? 14 : 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(o.icon, color: Colors.white, size: 30),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          o.category.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          o.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          o.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13.5,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: hover ? color : const Color(0xFFF1F5F3),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: hover ? Colors.white : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final _StatusInfo status;
  final Color? background;
  const _StatusPill({required this.status, this.background});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background ?? status.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(status.icon, size: 16, color: status.color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              status.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: status.color,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
