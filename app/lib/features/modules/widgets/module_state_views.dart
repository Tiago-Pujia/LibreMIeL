import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app_providers.dart';
import '../../../core/models/miel_models.dart';
import '../../../core/network/miel_client.dart';
import '../../../core/network/miel_server_status_classifier.dart';
import '../../../core/theme/libremiel_brand.dart';
import '../../../core/theme/miel_theme.dart';
import '../../../platform/file_download_service.dart';
import '../../historico/historico_providers.dart';
import '../module_providers.dart';

/// Encabezado `h1` Light (`30px`, `FontWeight.w300`) fiel a los módulos de MIeL.
class MielModuleHeader extends StatelessWidget {
  const MielModuleHeader({
    super.key,
    required this.title,
    this.badgeCount = 0,
    this.trailing,
  });

  final String title;
  final int badgeCount;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 10,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                title,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 8),
              MielRedBadge(
                count: badgeCount,
                backgroundColor: palette.badgeRed,
              ),
            ],
          ],
        ),
        ?trailing,
      ],
    );
  }
}

/// Avatar autenticado fiel a `.fotoPerfil`, `.fotoRemitente`, `.foro-fotoPerfil` y modales de MIeL.
class MielAvatar extends ConsumerWidget {
  const MielAvatar({
    super.key,
    required this.avatarUrl,
    this.radius = 20,
    this.width,
    this.height,
    this.borderRadius,
    this.fallbackBackgroundColor,
    this.fallbackIconColor = Colors.white,
    this.fallbackIconSize,
  });

  final String avatarUrl;
  final double radius;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final Color? fallbackBackgroundColor;
  final Color fallbackIconColor;
  final double? fallbackIconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = MielPalette.of(context);
    final bg =
        fallbackBackgroundColor ?? palette.textMuted.withValues(alpha: 0.45);
    final iconSz = fallbackIconSize ?? (radius * 1.15);
    final w = width ?? (radius * 2);
    final h = height ?? (radius * 2);

    Widget buildFallback() {
      if (borderRadius != null) {
        return Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: bg, borderRadius: borderRadius),
          alignment: Alignment.center,
          child: Icon(Icons.person, size: iconSz, color: fallbackIconColor),
        );
      }
      return CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        child: Icon(Icons.person, size: iconSz, color: fallbackIconColor),
      );
    }

    final cleanUrl = avatarUrl.trim();
    if (cleanUrl.isEmpty) {
      return buildFallback();
    }

    final bytesAsync = ref.watch(authenticatedImageBytesProvider(cleanUrl));
    return bytesAsync.maybeWhen(
      data: (bytes) {
        if (bytes.isEmpty) {
          return buildFallback();
        }
        return Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            shape: borderRadius != null ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: borderRadius,
            color: bg,
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.memory(
            bytes,
            width: w,
            height: h,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => buildFallback(),
          ),
        );
      },
      orElse: buildFallback,
    );
  }
}

/// Enlace interactivo con cursor `SystemMouseCursors.click` y subrayado en hover,
/// fiel a `a.link:hover` y `.tabla-mensajes tr a:hover` de MIeL.
class MielHoverLink extends StatefulWidget {
  const MielHoverLink({
    super.key,
    required this.text,
    required this.onTap,
    this.color,
    this.hoverColor,
    this.fontSize = 13,
    this.fontWeight = FontWeight.w400,
    this.leadingIcon,
    this.leadingIconSize = 17,
    this.leadingIconColor,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final VoidCallback? onTap;
  final Color? color;
  final Color? hoverColor;
  final double fontSize;
  final FontWeight fontWeight;
  final IconData? leadingIcon;
  final double leadingIconSize;
  final Color? leadingIconColor;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  State<MielHoverLink> createState() => _MielHoverLinkState();
}

class _MielHoverLinkState extends State<MielHoverLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final baseColor = widget.color ?? palette.linkAccent;
    final activeColor = _hovered ? (widget.hoverColor ?? baseColor) : baseColor;

    final textWidget = Text(
      widget.text,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      style: TextStyle(
        fontSize: widget.fontSize,
        fontWeight: widget.fontWeight,
        color: activeColor,
        decoration: _hovered ? TextDecoration.underline : TextDecoration.none,
        decorationColor: activeColor,
      ),
    );

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.leadingIcon == null
            ? textWidget
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.leadingIcon,
                    size: widget.leadingIconSize,
                    color: widget.leadingIconColor ?? palette.textMuted,
                  ),
                  const SizedBox(width: 4),
                  Flexible(child: textWidget),
                ],
              ),
      ),
    );
  }
}

/// Fila de tabla con resaltado de fondo en hover (`.w3-hoverable`) pero manteniendo
/// el cursor normal en la fila para que solo los botones/enlaces cambien a mano (`click`).
class MielHoverRow extends StatefulWidget {
  const MielHoverRow({
    super.key,
    required this.child,
    this.backgroundColor = Colors.transparent,
    this.hoverColor,
    this.border,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
  });

  final Widget child;
  final Color backgroundColor;
  final Color? hoverColor;
  final BoxBorder? border;
  final EdgeInsetsGeometry padding;

  @override
  State<MielHoverRow> createState() => _MielHoverRowState();
}

class _MielHoverRowState extends State<MielHoverRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final effectiveHover =
        widget.hoverColor ?? palette.cardHover.withValues(alpha: 0.45);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        padding: widget.padding,
        decoration: BoxDecoration(
          color: _hovered ? effectiveHover : widget.backgroundColor,
          border:
              widget.border ??
              Border(bottom: BorderSide(color: palette.divider)),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Campo de búsqueda unificado (`36px` exactos de alto) con botón `Buscar` acoplado,
/// perfectamente alineado en vertical y expandible al ancho máximo disponible.
class MielSearchBarField extends StatefulWidget {
  const MielSearchBarField({
    super.key,
    required this.controller,
    required this.query,
    required this.hintText,
    required this.onChanged,
    required this.onSubmitted,
    required this.onCleared,
    this.buttonLabel = 'Buscar',
    this.focusNode,
  });

  final TextEditingController controller;
  final String query;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final VoidCallback onCleared;
  final String buttonLabel;
  final FocusNode? focusNode;

  @override
  State<MielSearchBarField> createState() => _MielSearchBarFieldState();
}

class _MielSearchBarFieldState extends State<MielSearchBarField> {
  FocusNode? _internalFocusNode;
  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _effectiveFocusNode.addListener(_handleFocusChange);
  }

  void _handleFocusChange() {
    if (mounted) {
      setState(() => _focused = _effectiveFocusNode.hasFocus);
    }
  }

  @override
  void didUpdateWidget(covariant MielSearchBarField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalFocusNode)?.removeListener(
        _handleFocusChange,
      );
      _effectiveFocusNode.addListener(_handleFocusChange);
      _focused = _effectiveFocusNode.hasFocus;
    }
  }

  @override
  void dispose() {
    _effectiveFocusNode.removeListener(_handleFocusChange);
    _internalFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);

    return SizedBox(
      height: 36,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.only(left: 10, right: 4),
              decoration: BoxDecoration(
                color: palette.inputBackground,
                border: Border.all(
                  color: _focused ? palette.primary : palette.inputBorder,
                ),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(2),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _effectiveFocusNode,
                      onChanged: widget.onChanged,
                      onSubmitted: (_) => widget.onSubmitted(),
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.textPrimary,
                      ),
                      decoration: InputDecoration.collapsed(
                        hintText: widget.hintText,
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: palette.textMuted,
                        ),
                      ),
                    ),
                  ),
                  if (widget.query.isNotEmpty)
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: widget.onCleared,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(
                            Icons.clear,
                            size: 16,
                            color: palette.textMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Material(
            color: const Color(0xFF616161),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(2),
            ),
            child: InkWell(
              onTap: widget.onSubmitted,
              mouseCursor: SystemMouseCursors.click,
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(2),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.search, size: 16, color: Colors.white),
                    const SizedBox(width: 5),
                    Text(
                      widget.buttonLabel,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Botón de acción plano (`border-radius: 3px`) fiel a `.w3-btn` de MIeL.
class MielActionButton extends StatelessWidget {
  const MielActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final bg = primary ? palette.primary : palette.buttonSecondaryBackground;
    final fg = primary ? Colors.white : palette.textPrimary;
    final hover = primary ? palette.primaryHover : palette.buttonSecondaryHover;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(3),
      child: InkWell(
        onTap: onPressed,
        mouseCursor: onPressed != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        borderRadius: BorderRadius.circular(3),
        hoverColor: hover,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vista de carga unificada para módulos de Fase 2.
class MielModuleLoadingView extends StatelessWidget {
  const MielModuleLoadingView({
    super.key,
    this.message = 'Cargando desde MIeL…',
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: palette.primary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: TextStyle(fontSize: 13.5, color: palette.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vista de estado vacío fiel a los mensajes `<p>` de MIeL.
class MielModuleEmptyView extends StatelessWidget {
  const MielModuleEmptyView({
    super.key,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.action,
  });

  final String message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: palette.cardBackground,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 22, color: palette.textMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(fontSize: 13.5, color: palette.textPrimary),
                ),
              ),
            ],
          ),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }
}

/// Vista de error con botón de reintento, estado amigable ante caídas de MIeL
/// (Fase 9) y apertura directa en MIeL web.
class MielModuleErrorView extends ConsumerWidget {
  const MielModuleErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.mielWebUrl,
  });

  final String message;
  final VoidCallback onRetry;
  final String? mielWebUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = MielPalette.of(context);
    final session = ref.watch(appSessionProvider);
    final isOffline = session.serverStatus != MielServerStatus.online;
    final isMielDown = session.serverStatus == MielServerStatus.mielDown;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final String effectiveMessage;
    if (isOffline) {
      final baseMsg = isMielDown
          ? 'Los servidores de MIeL no responden y esta sección no tiene una copia local guardada. Se habilitará automáticamente cuando MIeL vuelva a estar en línea.'
          : 'No hay conexión a internet y esta sección no cuenta con una copia local guardada.';
      effectiveMessage = session.offlineModeEnabled
          ? baseMsg
          : '$baseMsg\nTip: activá el Modo sin conexión en Ajustes para conservar copias locales de las secciones que visitás.';
    } else {
      effectiveMessage = message;
    }

    final bgColor = isOffline
        ? (isMielDown
              ? (isDark ? const Color(0xFF332200) : const Color(0xFFFFF8E1))
              : (isDark ? const Color(0xFF1E2836) : const Color(0xFFE3F2FD)))
        : palette.paleRedBackground;

    final borderColor = isOffline
        ? (isMielDown ? const Color(0xFFFFB300) : const Color(0xFF64B5F6))
        : palette.paleRedBorder;

    final iconColor = isOffline
        ? (isMielDown ? const Color(0xFFF57C00) : const Color(0xFF1976D2))
        : palette.badgeRed;

    final iconData = isOffline
        ? (isMielDown ? Icons.cloud_off_rounded : Icons.wifi_off_rounded)
        : Icons.error_outline;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(iconData, color: iconColor, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  effectiveMessage,
                  style: TextStyle(fontSize: 13.5, color: palette.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              MielActionButton(
                label: 'Reintentar',
                icon: Icons.refresh,
                primary: true,
                onPressed: onRetry,
              ),
              if (mielWebUrl != null && mielWebUrl!.isNotEmpty)
                MielActionButton(
                  label: 'Abrir en MIeL web',
                  icon: Icons.open_in_new,
                  onPressed: () => openMielExternalUrl(mielWebUrl!),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Abre una URL externa en el navegador del sistema.
Future<void> openMielExternalUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri != null) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

SnackBar _buildMielDownloadSnackBar({
  required Widget leading,
  required String message,
  required VoidCallback onClose,
  List<Widget> actions = const [],
  Color borderColor = const Color(0xFF009688),
  Duration duration = const Duration(seconds: 4),
}) {
  return SnackBar(
    backgroundColor: const Color(0xFF1F2421),
    behavior: SnackBarBehavior.floating,
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    elevation: 6,
    duration: duration,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(4),
      side: BorderSide(color: borderColor, width: 1.2),
    ),
    content: LayoutBuilder(
      builder: (context, constraints) {
        final stackActions = actions.isNotEmpty && constraints.maxWidth < 420;
        final closeButton = MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onClose,
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close, size: 17, color: Colors.white70),
            ),
          ),
        );

        if (stackActions) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  leading,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 4),
                  closeButton,
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: actions,
              ),
            ],
          );
        }

        return Row(
          children: [
            leading,
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
            for (final action in actions) ...[const SizedBox(width: 6), action],
            const SizedBox(width: 4),
            closeButton,
          ],
        );
      },
    ),
  );
}

/// Acción elegida por el usuario al hacer clic en un archivo PDF.
enum MielPdfClickAction { openNow, download }

/// Muestra un selector limpio adaptado al sistema operativo para elegir entre
/// abrir un PDF directamente con el visor nativo o descargarlo en `Descargas`.
Future<MielPdfClickAction?> showMielPdfActionChooser(
  BuildContext context, {
  required String fileName,
  required String osOpenDescription,
  bool isPdf = true,
  bool hasLocalCopy = false,
}) {
  final isCompact = MediaQuery.sizeOf(context).width < 520;
  final content = _MielPdfActionChooserContent(
    fileName: fileName,
    osOpenDescription: osOpenDescription,
    isPdf: isPdf,
    hasLocalCopy: hasLocalCopy,
    isSheet: isCompact,
  );

  if (isCompact) {
    return showModalBottomSheet<MielPdfClickAction>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => content,
    );
  }

  return showDialog<MielPdfClickAction>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: content,
      ),
    ),
  );
}

class _MielPdfActionChooserContent extends StatelessWidget {
  const _MielPdfActionChooserContent({
    required this.fileName,
    required this.osOpenDescription,
    required this.isPdf,
    required this.hasLocalCopy,
    required this.isSheet,
  });

  final String fileName;
  final String osOpenDescription;
  final bool isPdf;
  final bool hasLocalCopy;
  final bool isSheet;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final openSubtitle = hasLocalCopy
        ? '$osOpenDescription usando tu copia local.'
        : '$osOpenDescription sin guardarlo en Descargas.';
    final badgeBg = isPdf
        ? const Color(0xFFD32F2F).withValues(alpha: 0.14)
        : palette.primary.withValues(alpha: 0.14);
    final badgeIcon = isPdf
        ? Icons.picture_as_pdf_rounded
        : Icons.description_outlined;
    final badgeColor = isPdf ? const Color(0xFFE53935) : palette.linkAccent;

    return Container(
      decoration: BoxDecoration(
        color: palette.cardBackground,
        borderRadius: isSheet
            ? const BorderRadius.vertical(top: Radius.circular(14))
            : BorderRadius.circular(8),
        border: Border.all(color: palette.cardBorder),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(badgeIcon, size: 20, color: badgeColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isPdf
                              ? '¿Qué querés hacer con este PDF?'
                              : '¿Qué querés hacer con este archivo?',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, size: 19, color: palette.textMuted),
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.divider),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PdfActionOptionTile(
                    icon: Icons.open_in_new_rounded,
                    title: isPdf ? 'Abrir PDF' : 'Abrir archivo',
                    subtitle: openSubtitle,
                    highlight: true,
                    palette: palette,
                    onTap: () =>
                        Navigator.of(context).pop(MielPdfClickAction.openNow),
                  ),
                  const SizedBox(height: 10),
                  _PdfActionOptionTile(
                    icon: Icons.download_rounded,
                    title: 'Descargar archivo',
                    subtitle:
                        'Guarda una copia permanente en Descargas/LibreMIeL.',
                    highlight: false,
                    palette: palette,
                    onTap: () =>
                        Navigator.of(context).pop(MielPdfClickAction.download),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PdfActionOptionTile extends StatelessWidget {
  const _PdfActionOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.highlight,
    required this.palette,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool highlight;
  final MielPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlight
          ? palette.primary.withValues(alpha: 0.12)
          : palette.inputBackground,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        hoverColor: highlight
            ? palette.primary.withValues(alpha: 0.18)
            : palette.cardHover,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: highlight
                  ? palette.primary.withValues(alpha: 0.5)
                  : palette.cardBorder,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 21,
                color: highlight ? palette.linkAccent : palette.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: palette.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Descarga (o abre con el visor nativo del sistema operativo si es PDF) un
/// archivo autenticado desde MIeL mostrando una notificación flotante oscura
/// con cierre automático garantizado y botón manual de cierre (`✕`).
Future<void> triggerMielFileDownload(
  BuildContext context,
  WidgetRef ref, {
  required String url,
  String? fallbackFileName,
  String? fileType,
  bool allowPdfOpenPrompt = true,
  bool promptOpenChoice = false,
  String? existingLocalPath,
  VoidCallback? onDownloaded,
  FutureOr<void> Function(DownloadedFileResult result)? onDownloadedResult,
}) async {
  final downloadService = ref.read(fileDownloadServiceProvider);
  final label = (fallbackFileName != null && fallbackFileName.trim().isNotEmpty)
      ? fallbackFileName.trim()
      : 'archivo';

  final isPdf = FileDownloadService.isPdfFile(
    fileType: fileType,
    fileName: fallbackFileName,
    url: url,
  );
  final hasExistingCopy = await downloadService.doesDownloadedFileExist(
    existingLocalPath,
  );
  if (!context.mounted) return;

  final shouldPromptOpen =
      downloadService.supportsSystemFileOpen &&
      (promptOpenChoice || (allowPdfOpenPrompt && isPdf));

  var openDirectly = false;
  if (shouldPromptOpen) {
    final action = await showMielPdfActionChooser(
      context,
      fileName: label,
      osOpenDescription: downloadService.currentOsOpenDescription,
      isPdf: isPdf,
      hasLocalCopy: hasExistingCopy,
    );
    if (action == null) return;
    if (!context.mounted) return;
    openDirectly = action == MielPdfClickAction.openNow;
  }

  // Si eligió "Abrir" y ya existe una copia local en disco, abrirla directo sin red.
  if (openDirectly && hasExistingCopy && existingLocalPath != null) {
    final opened = await downloadService.openDownloadedFile(
      existingLocalPath,
      mimeType: isPdf ? 'application/pdf' : null,
    );
    if (context.mounted) {
      showMielStatusToast(
        context,
        message: opened ? 'Abriendo $label…' : 'No se encontró una aplicación del sistema para abrir este archivo.',
        isError: !opened,
      );
    }
    return;
  }

  String? historicoTermId = extractHistoricoTermIdFromUrl(url);
  if (historicoTermId == null) {
    try {
      historicoTermId = ref.read(activeHistoricoTermIdProvider);
    } catch (_) {}
  }
  final isHistorical = historicoTermId != null && historicoTermId.isNotEmpty;

  if (!isHistorical) {
    try {
      final status = ref.read(appSessionProvider).serverStatus;
      if (status != MielServerStatus.online) {
        showMielStatusToast(
          context,
          message: status == MielServerStatus.mielDown
              ? 'No se puede descargar: los servidores de MIeL no responden en este momento.'
              : 'No se puede descargar: no tenés conexión a internet.',
          isError: true,
        );
        return;
      }
    } catch (_) {}
  }

  final messenger = ScaffoldMessenger.maybeOf(context);

  messenger?.clearSnackBars();
  final progressCtrl = messenger?.showSnackBar(
    _buildMielDownloadSnackBar(
      leading: const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: Color(0xFF4DB6AC),
        ),
      ),
      message: openDirectly ? 'Abriendo $label…' : 'Descargando $label…',
      onClose: () => messenger.clearSnackBars(),
    ),
  );

  try {
    final MielInteractiveReader reader = isHistorical
        ? ref
              .read(historicoSessionsProvider.notifier)
              .readerForTermId(historicoTermId)
        : await ref.read(mielInteractiveReaderProvider.future);

    Future<DownloadedFileResult> runFetch() {
      if (openDirectly) {
        return downloadService.downloadForPreview(
          reader: reader,
          urlOrPath: url,
          fallbackFileName: fallbackFileName,
        );
      }
      return downloadService.downloadFromMiel(
        reader: reader,
        urlOrPath: url,
        fallbackFileName: fallbackFileName,
      );
    }

    DownloadedFileResult result;
    try {
      result = await runFetch();
    } on MielSessionExpiredException {
      final bool ok;
      if (isHistorical) {
        final activeTerm =
            ref.read(activeHistoricoTermProvider) ??
            MielHistoricalTerm(
              termId: historicoTermId,
              label: historicoTermId,
              shortLabel: historicoTermId,
              groupTitle: 'MIeL Histórico',
              baseUrl: '$kMielHistoricoBaseUrl/$historicoTermId',
            );
        ok = await ref
            .read(historicoSessionsProvider.notifier)
            .recoverSessionIfNeeded(activeTerm);
      } else {
        ok = await ref
            .read(appSessionProvider.notifier)
            .ensureActiveSession(forceRelogin: true);
      }
      if (!ok) rethrow;
      result = await runFetch();
    }

    onDownloaded?.call();
    if (!openDirectly && onDownloadedResult != null) {
      await onDownloadedResult(result);
    }
    try {
      progressCtrl?.close();
    } catch (_) {}
    messenger?.clearSnackBars();

    if (openDirectly) {
      final opened = await downloadService.openDownloadedFile(
        result.filePath,
        mimeType: isPdf ? 'application/pdf' : null,
      );
      if (messenger != null) {
        final doneCtrl = messenger.showSnackBar(
          _buildMielDownloadSnackBar(
            leading: Icon(
              opened ? Icons.open_in_new_rounded : Icons.error_outline,
              size: 19,
              color: opened ? const Color(0xFF4DB6AC) : const Color(0xFFEF5350),
            ),
            borderColor: opened
                ? const Color(0xFF4DB6AC)
                : const Color(0xFFEF5350),
            message: opened ? 'Abierto: ${result.fileName}' : 'No se encontró una aplicación del sistema para abrir el archivo.',
            onClose: messenger.clearSnackBars,
          ),
        );
        Timer(const Duration(seconds: 4), () {
          try {
            doneCtrl.close();
          } catch (_) {}
        });
      }
      return;
    }

    if (messenger != null) {
      final savedInPublicDownloads =
          result.filePath.startsWith('content://') ||
          result.filePath.contains('/Download/LibreMIeL') ||
          result.filePath.contains('/Downloads/LibreMIeL') ||
          result.filePath.contains(r'\Downloads\LibreMIeL');
      final savedLabel = savedInPublicDownloads
          ? 'Guardado en Descargas/LibreMIeL: ${result.fileName}'
          : 'Guardado: ${result.fileName}';
      final doneCtrl = messenger.showSnackBar(
        _buildMielDownloadSnackBar(
          leading: const Icon(
            Icons.check_circle_outline,
            size: 19,
            color: Color(0xFF4DB6AC),
          ),
          message: savedLabel,
          duration: const Duration(seconds: 6),
          onClose: messenger.clearSnackBars,
          actions: [
            TextButton(
              onPressed: () async {
                messenger.clearSnackBars();
                final opened = await downloadService.openDownloadedFile(
                  result.filePath,
                  mimeType: isPdf ? 'application/pdf' : null,
                );
                if (!opened && context.mounted) {
                  showMielStatusToast(
                    context,
                    message: 'No se encontró una aplicación del sistema para abrir este archivo.',
                    isError: true,
                  );
                }
              },
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF4DB6AC),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Abrir',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: () async {
                messenger.clearSnackBars();
                final opened = await downloadService.openContainingFolder(
                  result.filePath,
                );
                if (!opened && context.mounted) {
                  showMielStatusToast(
                    context,
                    message: 'No se encontró una aplicación para abrir la carpeta de descargas.',
                    isError: true,
                  );
                }
              },
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Carpeta', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
      );
      Timer(const Duration(seconds: 6), () {
        try {
          doneCtrl.close();
        } catch (_) {}
      });
    }
  } catch (e) {
    final isNetErr =
        e is DioException ||
        e is SocketException ||
        e is TimeoutException ||
        e is HandshakeException ||
        e is TlsException ||
        e is HttpException;
    if (isNetErr && !isHistorical) {
      try {
        ref
            .read(appSessionProvider.notifier)
            .reportServerStatus(classifyMielNetworkError(e));
      } catch (_) {}
    }

    try {
      progressCtrl?.close();
    } catch (_) {}
    messenger?.clearSnackBars();

    if (messenger != null) {
      final friendlyErr = isNetErr
          ? 'No se pudo descargar: MIeL no responde o se perdió la conexión.'
          : 'No se pudo descargar el archivo: $e';
      final errCtrl = messenger.showSnackBar(
        _buildMielDownloadSnackBar(
          leading: const Icon(
            Icons.error_outline,
            size: 19,
            color: Color(0xFFEF5350),
          ),
          borderColor: const Color(0xFFEF5350),
          message: friendlyErr,
          onClose: messenger.clearSnackBars,
          actions: [
            TextButton(
              onPressed: () {
                messenger.clearSnackBars();
                openMielExternalUrl(url);
              },
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFEF9A9A),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Abrir en web',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
      Timer(const Duration(seconds: 5), () {
        try {
          errCtrl.close();
        } catch (_) {}
      });
    }
  }
}

/// Muestra un aviso flotante estilizado con auto-cierre y botón cerrar.
void showMielStatusToast(
  BuildContext context, {
  required String message,
  bool isError = false,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.clearSnackBars();
  final ctrl = messenger.showSnackBar(
    _buildMielDownloadSnackBar(
      leading: Icon(
        isError ? Icons.error_outline : Icons.check_circle_outline,
        size: 19,
        color: isError ? const Color(0xFFEF5350) : const Color(0xFF4DB6AC),
      ),
      borderColor: isError ? const Color(0xFFEF5350) : const Color(0xFF009688),
      message: message,
      onClose: messenger.clearSnackBars,
      duration: duration,
    ),
  );
  Timer(duration, () {
    try {
      ctrl.close();
    } catch (_) {}
  });
}

/// Abre el selector nativo de archivos (`file_selector`) y valida extensión y tamaño
/// contra las reglas oficiales de MIeL (`helpers.js`).
Future<({String path, String name})?> pickValidatedMielAttachment(
  BuildContext context, {
  required int maxSizeMb,
}) async {
  final file = await openFile();
  if (file == null || file.path.isEmpty) return null;

  final error = validateMielUploadFile(
    filePath: file.path,
    maxSizeMb: maxSizeMb,
  );
  if (error != null) {
    if (context.mounted) {
      showMielStatusToast(context, message: error, isError: true);
    }
    return null;
  }
  return (path: file.path, name: file.name);
}
