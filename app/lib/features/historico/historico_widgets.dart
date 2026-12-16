import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../core/models/miel_models.dart';
import '../../core/storage/app_database.dart';
import '../../core/theme/miel_theme.dart';
import 'historico_providers.dart';

/// Resultado devuelto por [showHistoricoTermSelector].
///
/// - [returnToCurrent] == `true`: el usuario eligió volver a MIeL actual.
/// - [term] != `null`: el usuario seleccionó un cuatrimestre o ingreso histórico.
class HistoricoSelectionResult {
  const HistoricoSelectionResult.term(this.term) : returnToCurrent = false;
  const HistoricoSelectionResult.currentMiel()
    : term = null,
      returnToCurrent = true;

  final MielHistoricalTerm? term;
  final bool returnToCurrent;
}

/// Abre el selector agrupado de cuatrimestres de MIeL Histórico (hoja inferior en
/// pantallas móviles, diálogo limpio en escritorio).
Future<HistoricoSelectionResult?> showHistoricoTermSelector(
  BuildContext context, {
  String? activeTermId,
}) {
  final isCompact = MediaQuery.sizeOf(context).width < 600;
  if (isCompact) {
    return showModalBottomSheet<HistoricoSelectionResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        height: MediaQuery.sizeOf(ctx).height * 0.78,
        decoration: BoxDecoration(
          color: MielPalette.of(ctx).cardBackground,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        ),
        child: _HistoricoTermSelectorContent(
          activeTermId: activeTermId,
          isSheet: true,
        ),
      ),
    );
  }

  return showDialog<HistoricoSelectionResult>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: MielPalette.of(ctx).cardBackground,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
        child: _HistoricoTermSelectorContent(
          activeTermId: activeTermId,
          isSheet: false,
        ),
      ),
    ),
  );
}

class _HistoricoTermSelectorContent extends ConsumerStatefulWidget {
  const _HistoricoTermSelectorContent({
    required this.activeTermId,
    required this.isSheet,
  });

  final String? activeTermId;
  final bool isSheet;

  @override
  ConsumerState<_HistoricoTermSelectorContent> createState() =>
      _HistoricoTermSelectorContentState();
}

class _HistoricoTermSelectorContentState
    extends ConsumerState<_HistoricoTermSelectorContent> {
  bool _showExcludedTerms = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(historicoDiscoveryProvider.notifier).ensureDiscovered(),
      );
    });
  }

  Future<void> _forceRefreshTerms() async {
    try {
      await ref
          .read(databaseProvider)
          .deleteSetting(SettingKeys.historicoIndexFetchedAt);
    } catch (_) {}
    ref.invalidate(historicoTermsProvider);
    unawaited(
      ref
          .read(historicoDiscoveryProvider.notifier)
          .ensureDiscovered(forceRefresh: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final termsAsync = ref.watch(historicoTermsProvider);
    final discovery = ref.watch(historicoDiscoveryProvider);

    return SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
            child: Row(
              children: [
                Icon(
                  Icons.history_edu_outlined,
                  size: 22,
                  color: palette.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MIeL Histórico',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                          color: palette.textPrimary,
                        ),
                      ),
                      Text(
                        'Tus períodos cursados (modo solo lectura)',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar lista de períodos',
                  icon: Icon(
                    Icons.refresh,
                    size: 19,
                    color: palette.textSecondary,
                  ),
                  onPressed: discovery.isScanning ? null : _forceRefreshTerms,
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  icon: Icon(Icons.close, size: 19, color: palette.textMuted),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: palette.divider),

          // Opción rápida para volver a MIeL actual
          if (widget.activeTermId != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Material(
                color: palette.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(5),
                child: InkWell(
                  borderRadius: BorderRadius.circular(5),
                  onTap: () =>
                      Navigator.of(context)
                          .pop(const HistoricoSelectionResult.currentMiel()),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.home_outlined,
                          size: 19,
                          color: palette.linkAccent,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Volver a MIeL actual (cursada vigente)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: palette.linkAccent,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: palette.linkAccent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],

          if (discovery.isScanning) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: palette.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          discovery.totalToScan > 0
                              ? 'Detectando tus cuatrimestres cursados (${discovery.scannedCount}/${discovery.totalToScan})…'
                              : 'Detectando tus cuatrimestres cursados…',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      value: discovery.totalToScan > 0
                          ? (discovery.scannedCount / discovery.totalToScan)
                                .clamp(0.0, 1.0)
                          : null,
                      color: palette.primary,
                      backgroundColor: palette.divider,
                    ),
                  ),
                ],
              ),
            ),
          ],

          Expanded(
            child: termsAsync.when(
              loading: () => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: palette.primary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Consultando períodos en mielhistorico.unlam.edu.ar…',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              error: (err, _) => Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 20,
                          color: palette.badgeRed,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'No se pudo obtener la lista de períodos de MIeL Histórico.',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$err',
                      style: TextStyle(fontSize: 12, color: palette.textMuted),
                    ),
                    const SizedBox(height: 14),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ElevatedButton.icon(
                        onPressed: _forceRefreshTerms,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: palette.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                        ),
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Reintentar'),
                      ),
                    ),
                  ],
                ),
              ),
              data: (terms) {
                if (terms.isEmpty) {
                  return Center(
                    child: Text(
                      'No se encontraron períodos archivados disponibles.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: palette.textSecondary,
                      ),
                    ),
                  );
                }

                final enrolledTerms = terms
                    .where((t) => discovery.hasSubjects(t.termId))
                    .toList();
                final excludedCount = terms.length - enrolledTerms.length;

                final visibleTerms = _showExcludedTerms ? terms : enrolledTerms;

                if (visibleTerms.isEmpty) {
                  if (discovery.isScanning || !discovery.completed) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Verificando en qué cuatrimestres cursaste materias…',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                    );
                  }
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.history_edu_outlined,
                            size: 36,
                            color: palette.textMuted,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No detectamos períodos con materias usando tu contraseña actual.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: palette.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Si cambiaste tu contraseña en el pasado, podés ver todos los períodos para ingresar con tu clave anterior.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: palette.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: () =>
                                setState(() => _showExcludedTerms = true),
                            icon: const Icon(
                              Icons.visibility_outlined,
                              size: 17,
                            ),
                            label: Text(
                              'Ver todos los períodos (${terms.length})',
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                // Agrupar por año ("Cursos 2025:", etc.) preservando el orden
                final groups = <String, List<MielHistoricalTerm>>{};
                for (final t in visibleTerms) {
                  groups
                      .putIfAbsent(
                        _formatSelectorGroupHeading(t),
                        () => <MielHistoricalTerm>[],
                      )
                      .add(t);
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                        children: [
                          for (final entry in groups.entries) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
                              child: Text(
                                entry.key,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.15,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                for (final term in entry.value)
                                  _TermChipTile(
                                    term: term,
                                    selected:
                                        term.termId == widget.activeTermId,
                                    subjectCount: discovery.subjectCountFor(
                                      term.termId,
                                    ),
                                    dimmed:
                                        _showExcludedTerms &&
                                        !discovery.hasSubjects(term.termId),
                                    onTap: () => Navigator.of(
                                      context,
                                    ).pop(HistoricoSelectionResult.term(term)),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                          ],
                        ],
                      ),
                    ),
                    if (discovery.completed && excludedCount > 0) ...[
                      Divider(height: 1, color: palette.divider),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _showExcludedTerms
                                    ? 'Mostrando todos los períodos (${terms.length})'
                                    : 'Se ocultaron $excludedCount períodos sin cursada',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.textMuted,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(
                                () => _showExcludedTerms = !_showExcludedTerms,
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                _showExcludedTerms
                                    ? 'Solo mis cursadas'
                                    : 'Ver todos',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.linkAccent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String _formatSelectorGroupHeading(MielHistoricalTerm term) {
  if (term.isIngreso) {
    return 'Cursos de Ingreso:';
  }
  if (term.year != null) {
    return 'Cursos ${term.year}:';
  }
  final base = term.groupTitle.trim();
  return base.endsWith(':') ? base : '$base:';
}

class _TermChipTile extends StatefulWidget {
  const _TermChipTile({
    required this.term,
    required this.selected,
    required this.onTap,
    this.subjectCount,
    this.dimmed = false,
  });

  final MielHistoricalTerm term;
  final bool selected;
  final VoidCallback onTap;
  final int? subjectCount;
  final bool dimmed;

  @override
  State<_TermChipTile> createState() => _TermChipTileState();
}

class _TermChipTileState extends State<_TermChipTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.term.isIngreso
        ? (isDark ? const Color(0xFF7887D6) : const Color(0xFF3F51B5))
        : palette.primary;

    final bg = widget.selected
        ? accent
        : _hovered
        ? accent.withValues(alpha: 0.14)
        : palette.inputBackground;
    final fg = widget.selected
        ? Colors.white
        : (widget.dimmed ? palette.textMuted : palette.textPrimary);
    final border = widget.selected
        ? accent
        : (_hovered ? accent.withValues(alpha: 0.65) : palette.cardBorder);

    final shortTitle = widget.term.displayShortLabel;
    final hasCount = widget.subjectCount != null && widget.subjectCount! > 0;
    final boxLabel = hasCount
        ? '$shortTitle (${widget.subjectCount})'
        : shortTitle;

    return Tooltip(
      message: widget.term.label,
      waitDuration: const Duration(milliseconds: 450),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: border,
                  width: widget.selected ? 1.5 : 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.selected) ...[
                    const Icon(Icons.check, size: 15, color: Colors.white),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    boxLabel,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: widget.selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: fg,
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

/// Banner persistente de contexto histórico mostrado debajo de la barra verde
/// superior mientras se navega un período de MIeL Histórico (Plan 3.2).
class HistoricoContextBanner extends StatelessWidget {
  const HistoricoContextBanner({
    super.key,
    required this.term,
    required this.onChangeTerm,
    required this.onReturnToCurrentMiel,
  });

  final MielHistoricalTerm term;
  final VoidCallback onChangeTerm;
  final VoidCallback onReturnToCurrentMiel;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = term.isIngreso
        ? (isDark ? const Color(0xFF7986CB) : const Color(0xFF3949AB))
        : (isDark ? const Color(0xFFFFB74D) : const Color(0xFFBF6900));
    final bg = isDark
        ? Color.alphaBlend(
            accent.withValues(alpha: 0.14),
            palette.sidebarBackground,
          )
        : Color.alphaBlend(
            accent.withValues(alpha: 0.10),
            palette.cardBackground,
          );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          bottom: BorderSide(color: accent.withValues(alpha: 0.35)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 640;

          final labelGroup = Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Icon(Icons.history_edu_outlined, size: 17, color: accent),
              Text(
                'MIeL Histórico · ${term.label}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Text(
                  'Solo lectura',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ],
          );

          final actionsGroup = Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _BannerActionButton(
                icon: Icons.swap_horiz,
                label: 'Cambiar período',
                foreground: palette.textPrimary,
                borderColor: palette.cardBorder,
                onTap: onChangeTerm,
              ),
              _BannerActionButton(
                icon: Icons.home_outlined,
                label: 'Volver a MIeL actual',
                foreground: palette.linkAccent,
                borderColor: palette.primary.withValues(alpha: 0.45),
                onTap: onReturnToCurrentMiel,
              ),
            ],
          );

          if (isCompact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelGroup, const SizedBox(height: 6), actionsGroup],
            );
          }

          return Row(
            children: [
              Expanded(child: labelGroup),
              const SizedBox(width: 12),
              actionsGroup,
            ],
          );
        },
      ),
    );
  }
}

class _BannerActionButton extends StatelessWidget {
  const _BannerActionButton({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.borderColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color foreground;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    return Material(
      color: palette.cardBackground.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: foreground),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
