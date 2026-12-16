import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/miel_models.dart';
import '../../core/theme/miel_theme.dart';
import 'historico_providers.dart';

/// Diálogo dedicado para ingresar la contraseña histórica de un cuatrimestre pasado
/// cuando las credenciales actuales devuelven `estado: 1` o `2` en `mielhistorico.unlam.edu.ar`.
///
/// - Nunca sobrescribe las credenciales principales de `miel.unlam.edu.ar`.
/// - Nunca reintenta en bucle: ejecuta un único intento explícito por envío del usuario.
Future<bool> showHistoricoPasswordDialog(
  BuildContext context,
  WidgetRef ref, {
  required MielHistoricalTerm term,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _HistoricoPasswordDialog(term: term),
  );
  return result == true;
}

class _HistoricoPasswordDialog extends ConsumerStatefulWidget {
  const _HistoricoPasswordDialog({required this.term});

  final MielHistoricalTerm term;

  @override
  ConsumerState<_HistoricoPasswordDialog> createState() =>
      _HistoricoPasswordDialogState();
}

class _HistoricoPasswordDialogState
    extends ConsumerState<_HistoricoPasswordDialog> {
  final TextEditingController _passwordCtrl = TextEditingController();
  bool _obscureText = true;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pwd = _passwordCtrl.text;
    if (pwd.isEmpty) {
      setState(() {
        _errorMessage = 'Ingresá la contraseña que utilizabas en este período.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final res = await ref
        .read(historicoSessionsProvider.notifier)
        .authenticateWithCustomPassword(
          term: widget.term,
          historicalPassword: pwd,
        );

    if (!mounted) return;

    if (res.isSuccess) {
      Navigator.of(context).pop(true);
      return;
    }

    if (res.status == MielAuthStatus.accountBlocked) {
      Navigator.of(context).pop(false);
      return;
    }

    setState(() {
      _submitting = false;
      _errorMessage = res.status == MielAuthStatus.invalidCredentials
          ? 'Contraseña incorrecta para ${widget.term.displayShortLabel} (código ${res.rawCode ?? 1}). Verificá si usabas otra clave en ese cuatrimestre.'
          : (res.message ?? 'No se pudo validar la clave histórica.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);

    return AlertDialog(
      backgroundColor: palette.cardBackground,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      title: Row(
        children: [
          Icon(Icons.history_edu_outlined, size: 22, color: palette.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Contraseña de ${widget.term.displayShortLabel}',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: palette.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Cada cuatrimestre archivado en MIeL Histórico conserva la contraseña que tenías vigente en ese momento. '
              'Si la cambiaste después, ingresá la clave que usabas en ${widget.term.label}.',
              style: TextStyle(
                fontSize: 13,
                color: palette.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: palette.inputBackground,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: palette.divider),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 16,
                    color: palette.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Se conserva solo en memoria durante esta sesión y nunca modifica tus credenciales principales de MIeL actual.',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _passwordCtrl,
              autofocus: true,
              enabled: !_submitting,
              obscureText: _obscureText,
              onSubmitted: (_) {
                if (!_submitting) _submit();
              },
              decoration: InputDecoration(
                labelText: 'Contraseña histórica',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: _obscureText
                      ? 'Mostrar contraseña'
                      : 'Ocultar contraseña',
                  icon: Icon(
                    _obscureText ? Icons.visibility : Icons.visibility_off,
                    size: 19,
                  ),
                  onPressed: () => setState(() => _obscureText = !_obscureText),
                ),
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorMessage!,
                style: TextStyle(fontSize: 12.5, color: palette.badgeRed),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _submitting ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: palette.primary,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Ingresar'),
        ),
      ],
    );
  }
}
