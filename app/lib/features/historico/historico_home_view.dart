import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/miel_models.dart';
import '../../core/storage/app_database.dart';
import '../../core/theme/miel_theme.dart';
import '../modules/widgets/module_state_views.dart';
import '../subjects/miel_home_view.dart';
import 'historico_password_dialog.dart';
import 'historico_providers.dart';

/// Vista principal de un cuatrimestre archivado en **MIeL Histórico**.
///
/// Gestiona la autenticación aislada (sin reintentos ante `estado: 1/2/3`),
/// el diálogo opcional de contraseña histórica y delega la grilla de materias
/// a [MielHomeView] en modo estrictamente `readOnly: true`.
class HistoricoHomeView extends ConsumerStatefulWidget {
  const HistoricoHomeView({
    super.key,
    required this.term,
    required this.onOpenModule,
    required this.onChangeTerm,
    this.scrollController,
    this.inPageFindQuery = '',
  });

  final MielHistoricalTerm term;
  final void Function(Subject subject, MielToolKind tool) onOpenModule;
  final VoidCallback onChangeTerm;
  final ScrollController? scrollController;
  final String inPageFindQuery;

  @override
  ConsumerState<HistoricoHomeView> createState() => _HistoricoHomeViewState();
}

class _HistoricoHomeViewState extends ConsumerState<HistoricoHomeView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(historicoSessionsProvider.notifier).loadTerm(widget.term),
      );
    });
  }

  @override
  void didUpdateWidget(covariant HistoricoHomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.term.termId != widget.term.termId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          ref.read(historicoSessionsProvider.notifier).loadTerm(widget.term),
        );
      });
    }
  }

  Future<void> _openPasswordPrompt() async {
    await showHistoricoPasswordDialog(context, ref, term: widget.term);
  }

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final termState = ref.watch(historicoTermStateProvider(widget.term.termId));

    if (termState == null ||
        termState.status == HistoricoTermAuthStatus.idle ||
        termState.status == HistoricoTermAuthStatus.loading) {
      return SingleChildScrollView(
        controller: widget.scrollController,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Materias — ${widget.term.displayShortLabel}',
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 20),
            MielModuleLoadingView(
              message: 'Conectando con MIeL Histórico (${widget.term.label})…',
            ),
          ],
        ),
      );
    }

    if (termState.needsPassword) {
      return SingleChildScrollView(
        controller: widget.scrollController,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Materias — ${widget.term.displayShortLabel}',
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: palette.cardBackground,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: palette.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.vpn_key_outlined,
                        size: 22,
                        color: palette.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Se requiere la contraseña de ${widget.term.displayShortLabel}',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    termState.errorMessage ??
                        'Tus credenciales actuales no coinciden con la clave vigente en ${widget.term.label}. '
                            'Se detuvo el inicio automático para evitar bloqueos.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: palette.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      MielActionButton(
                        label: 'Ingresar contraseña histórica',
                        icon: Icons.lock_open,
                        primary: true,
                        onPressed: _openPasswordPrompt,
                      ),
                      MielActionButton(
                        label: 'Cambiar período',
                        icon: Icons.swap_horiz,
                        onPressed: widget.onChangeTerm,
                      ),
                      MielActionButton(
                        label: 'Abrir en navegador',
                        icon: Icons.open_in_new,
                        onPressed: () =>
                            openMielExternalUrl('${widget.term.baseUrl}/'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (termState.isBlocked) {
      return SingleChildScrollView(
        controller: widget.scrollController,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Materias — ${widget.term.displayShortLabel}',
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: palette.paleRedBackground,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: palette.paleRedBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.block_outlined,
                        size: 22,
                        color: palette.badgeRed,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Cuenta bloqueada en ${widget.term.displayShortLabel}',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    termState.errorMessage ?? 'MIeL Histórico respondió estado 3 (cuenta bloqueada). No se realizarán más intentos automáticos.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: palette.textPrimary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 14),
                  MielActionButton(
                    label: 'Elegir otro período',
                    icon: Icons.swap_horiz,
                    onPressed: widget.onChangeTerm,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (termState.status == HistoricoTermAuthStatus.error) {
      return SingleChildScrollView(
        controller: widget.scrollController,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Materias — ${widget.term.displayShortLabel}',
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 18),
            MielModuleErrorView(
              message:
                  termState.errorMessage ??
                  'No se pudo cargar ${widget.term.label} desde MIeL Histórico.',
              mielWebUrl: '${widget.term.baseUrl}/',
              onRetry: () => ref
                  .read(historicoSessionsProvider.notifier)
                  .loadTerm(widget.term, forceRefresh: true),
            ),
          ],
        ),
      );
    }

    return MielHomeView(
      readOnly: true,
      baseUrl: widget.term.baseUrl,
      subjectsOverride: termState.subjects,
      headingTitle: 'Materias — ${widget.term.displayShortLabel}',
      emptyStateMessage:
          'No registrás materias cursadas en ${widget.term.label}.',
      scrollController: widget.scrollController,
      inPageFindQuery: widget.inPageFindQuery,
      onOpenModule: widget.onOpenModule,
      onOpenNotifications: () {},
      onRefreshOverride: () => ref
          .read(historicoSessionsProvider.notifier)
          .loadTerm(widget.term, forceRefresh: true),
    );
  }
}
