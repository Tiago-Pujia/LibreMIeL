import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/app_providers.dart';
import '../../core/downloads/bulk_download_manager.dart';
import '../../core/models/miel_models.dart';
import '../../core/network/miel_client.dart';
import '../../core/storage/app_database.dart';
import '../../core/theme/miel_theme.dart';
import '../../platform/file_download_service.dart';
import '../historico/historico_providers.dart';
import '../modules/widgets/module_state_views.dart';

/// Abre el respaldo offline en diálogo amplio (compatibilidad para invocaciones
/// fuera de `HomeShell`). Dentro de `HomeShell` se utiliza [BulkDownloadScreen]
/// a pantalla completa para aprovechar todo el ancho de la ventana.
Future<void> showBulkDownloadDialog(
  BuildContext context, {
  Subject? initialSubject,
}) {
  final isMobile = MediaQuery.of(context).size.width < 640;
  if (isMobile) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.9,
        decoration: BoxDecoration(
          color: MielPalette.of(ctx).pageBackground,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        ),
        child: BulkDownloadScreen(
          initialSubjectId: initialSubject?.idComision,
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => Dialog(
      backgroundColor: MielPalette.of(ctx).pageBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980, maxHeight: 740),
        child: BulkDownloadScreen(
          initialSubjectId: initialSubject?.idComision,
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    ),
  );
}

/// Pantalla completa de Respaldo offline / descarga masiva de materias.
/// Aprovecha el ancho de la ventana con un layout de dos columnas en escritorio
/// y una sola columna en dispositivos móviles, siguiendo la estética plana de LibreMIeL.
class BulkDownloadScreen extends ConsumerStatefulWidget {
  const BulkDownloadScreen({
    super.key,
    this.initialSubjectId,
    this.historicoTermId,
    this.scrollController,
    this.onClose,
  });

  final String? initialSubjectId;
  final String? historicoTermId;
  final ScrollController? scrollController;
  final VoidCallback? onClose;

  bool get isHistorical =>
      historicoTermId != null && historicoTermId!.trim().isNotEmpty;

  @override
  ConsumerState<BulkDownloadScreen> createState() => _BulkDownloadScreenState();
}

class _BulkDownloadScreenState extends ConsumerState<BulkDownloadScreen> {
  BulkDownloadManager? _manager;
  StreamSubscription<BulkDownloadProgress>? _progressSub;
  BulkDownloadProgress _progress = const BulkDownloadProgress();

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  String _destinationPath = '';
  bool _includeContenidos = true;
  bool _includeForos = true;
  bool _exportMarkdown = true;
  bool _exportJson = true;
  bool _exportHtml = true;
  static const bool _downloadForumAttachments = true;
  bool _incremental = true;

  bool _selectionInitialized = false;
  final Set<String> _selectedCommissionIds = {};

  @override
  void initState() {
    super.initState();
    _initDefaultDestination();
  }

  @override
  void didUpdateWidget(covariant BulkDownloadScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.initialSubjectId != widget.initialSubjectId ||
            oldWidget.historicoTermId != widget.historicoTermId) &&
        !_progress.isRunning) {
      _selectionInitialized = false;
      _selectedCommissionIds.clear();
      if (oldWidget.historicoTermId != widget.historicoTermId) {
        _initDefaultDestination();
      }
    }
  }

  void _ensureInitialSelection(List<Subject> allSubjects) {
    if (_selectionInitialized || allSubjects.isEmpty) return;
    _selectionInitialized = true;
    final initialId = widget.initialSubjectId;
    if (initialId != null &&
        allSubjects.any((s) => s.idComision == initialId)) {
      _selectedCommissionIds.add(initialId);
    } else {
      final visible = allSubjects.where((s) => !s.isEffectivelyHidden).toList();
      final targets = visible.isNotEmpty ? visible : allSubjects;
      _selectedCommissionIds.addAll(targets.map((s) => s.idComision));
    }
  }

  Future<void> _initDefaultDestination() async {
    try {
      const downloadService = FileDownloadService();
      final defaultDir = await downloadService.resolveDownloadsDirectory();
      final target = widget.isHistorical
          ? Directory(
              p.join(
                defaultDir.path,
                'Respaldos',
                'Historico',
                widget.historicoTermId!.trim(),
              ),
            )
          : Directory(p.join(defaultDir.path, 'Respaldos'));
      if (mounted) {
        setState(() {
          _destinationPath = target.path;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _destinationPath = widget.isHistorical
              ? p.join('Respaldos', 'Historico', widget.historicoTermId!.trim())
              : 'Respaldos';
        });
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _progressSub?.cancel();
    _manager?.dispose();
    super.dispose();
  }

  Future<void> _pickDestinationFolder() async {
    final selected = await getDirectoryPath(
      confirmButtonText: 'Seleccionar carpeta de respaldo',
    );
    if (selected != null && selected.isNotEmpty && mounted) {
      setState(() {
        _destinationPath = selected;
      });
    }
  }

  Future<void> _startDownload(List<Subject> allSubjects) async {
    final subjectsToBackup = allSubjects
        .where((s) => _selectedCommissionIds.contains(s.idComision))
        .toList();

    if (subjectsToBackup.isEmpty) {
      showMielStatusToast(
        context,
        message: 'Seleccioná al menos una materia para respaldar.',
        isError: true,
      );
      return;
    }

    if (!_includeContenidos && !_includeForos) {
      showMielStatusToast(
        context,
        message: 'Activá al menos un módulo (Contenidos o Foros).',
        isError: true,
      );
      return;
    }

    final termId = widget.historicoTermId?.trim();
    final isHistorical = termId != null && termId.isNotEmpty;
    final MielInteractiveReader client = isHistorical
        ? ref.read(historicoSessionsProvider.notifier).readerForTermId(termId)
        : await ref.read(mielInteractiveReaderProvider.future);
    final database = ref.read(databaseProvider);

    await _progressSub?.cancel();
    _manager?.dispose();

    _manager = BulkDownloadManager(
      client: client,
      database: database,
      ensureActiveSession: () async {
        if (isHistorical) {
          final term =
              ref.read(activeHistoricoTermProvider) ??
              MielHistoricalTerm(
                termId: termId,
                label: termId,
                shortLabel: termId,
                groupTitle: 'MIeL Histórico',
                baseUrl: '$kMielHistoricoBaseUrl/$termId',
              );
          await ref
              .read(historicoSessionsProvider.notifier)
              .recoverSessionIfNeeded(term);
        } else {
          await ref
              .read(appSessionProvider.notifier)
              .ensureActiveSession(forceRelogin: true);
        }
      },
    );

    _progressSub = _manager!.progressStream.listen((prog) {
      if (mounted) {
        setState(() {
          _progress = prog;
        });
      }
    });

    final options = BulkDownloadOptions(
      subjects: subjectsToBackup,
      baseDirectory: _destinationPath,
      includeContenidos: _includeContenidos,
      includeForos: _includeForos,
      exportMarkdown: _exportMarkdown,
      exportJson: _exportJson,
      exportHtml: _exportHtml,
      downloadForumAttachments: _downloadForumAttachments,
      incremental: _incremental,
      historicoTermId: termId,
      baseUrl: isHistorical ? '$kMielHistoricoBaseUrl/$termId' : kMielBaseUrl,
    );

    await _manager!.start(options);
  }

  Future<void> _openDestinationFolder() async {
    if (_destinationPath.isEmpty) return;
    final dir = Directory(_destinationPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final opened = await ref
        .read(fileDownloadServiceProvider)
        .openFolder(_destinationPath);
    if (!opened && mounted) {
      showMielStatusToast(
        context,
        message:
            'No se pudo abrir la carpeta de descargas en este dispositivo.',
        isError: true,
      );
    }
  }

  void _resetAfterFinished() {
    setState(() {
      _progress = const BulkDownloadProgress();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final List<Subject> allSubjects;
    if (widget.isHistorical) {
      final histState = ref.watch(
        historicoTermStateProvider(widget.historicoTermId!.trim()),
      );
      allSubjects = histState?.subjects ?? const <Subject>[];
    } else {
      final subjectsAsync = ref.watch(subjectsStreamProvider);
      allSubjects = subjectsAsync.value ?? const <Subject>[];
    }
    _ensureInitialSelection(allSubjects);

    final validSelectedCount = allSubjects
        .where((s) => _selectedCommissionIds.contains(s.idComision))
        .length;
    final canStart =
        validSelectedCount > 0 &&
        (_includeContenidos || _includeForos) &&
        _destinationPath.isNotEmpty;

    final isRunning = _progress.isRunning;
    final isFinished = _progress.isFinished;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isCompact = width < 680;
        final isTwoColumn = width >= 880;
        final hPad = isCompact ? 16.0 : 28.0;

        return SingleChildScrollView(
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(hPad, 20, hPad, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Encabezado limpio estilo LibreMIeL (h1 Light + acciones rápidas)
              _buildPageHeader(
                context: context,
                palette: palette,
                isCompact: isCompact,
                isRunning: isRunning,
                isFinished: isFinished,
                canStart: canStart,
                allSubjects: allSubjects,
              ),
              const SizedBox(height: 18),

              if (isRunning || isFinished)
                _buildProgressDashboard(palette: palette, isCompact: isCompact)
              else if (isTwoColumn)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 12,
                      child: _buildSubjectsPanel(
                        palette: palette,
                        allSubjects: allSubjects,
                        validSelectedCount: validSelectedCount,
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      flex: 10,
                      child: _buildConfigurationColumn(
                        palette: palette,
                        allSubjects: allSubjects,
                        validSelectedCount: validSelectedCount,
                        canStart: canStart,
                      ),
                    ),
                  ],
                )
              else ...[
                _buildSubjectsPanel(
                  palette: palette,
                  allSubjects: allSubjects,
                  validSelectedCount: validSelectedCount,
                ),
                const SizedBox(height: 16),
                _buildConfigurationColumn(
                  palette: palette,
                  allSubjects: allSubjects,
                  validSelectedCount: validSelectedCount,
                  canStart: canStart,
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildPageHeader({
    required BuildContext context,
    required MielPalette palette,
    required bool isCompact,
    required bool isRunning,
    required bool isFinished,
    required bool canStart,
    required List<Subject> allSubjects,
  }) {
    final actions = Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!isRunning && _destinationPath.isNotEmpty)
          _FlatActionButton(
            icon: Icons.folder_open_outlined,
            label: 'Abrir carpeta',
            palette: palette,
            isPrimary: false,
            onTap: _openDestinationFolder,
          ),
        if (!isRunning && !isFinished)
          _FlatActionButton(
            icon: Icons.download_rounded,
            label: 'Iniciar respaldo',
            palette: palette,
            isPrimary: true,
            onTap: canStart ? () => _startDownload(allSubjects) : null,
          ),
        if (isFinished)
          _FlatActionButton(
            icon: Icons.refresh_rounded,
            label: 'Nuevo respaldo',
            palette: palette,
            isPrimary: true,
            onTap: _resetAfterFinished,
          ),
        if (widget.onClose != null && !isRunning)
          IconButton(
            icon: const Icon(Icons.close),
            color: palette.textSecondary,
            tooltip: 'Cerrar',
            onPressed: widget.onClose,
          ),
      ],
    );

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.isHistorical
              ? 'Respaldo offline · ${widget.historicoTermId}'
              : 'Respaldo offline',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 4),
        Text(
          widget.isHistorical
              ? 'Descargá apuntes y foros del período histórico ${widget.historicoTermId} en una subcarpeta dedicada sin mezclar con tu cursada actual.'
              : 'Descargá archivos de cátedra y foros completos de MIeL en una carpeta local organizada.',
          style: TextStyle(fontSize: 13.5, color: palette.textSecondary),
        ),
      ],
    );

    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [titleBlock, const SizedBox(height: 12), actions],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: titleBlock),
        const SizedBox(width: 16),
        actions,
      ],
    );
  }

  Widget _buildSubjectsPanel({
    required MielPalette palette,
    required List<Subject> allSubjects,
    required int validSelectedCount,
  }) {
    final query = _searchQuery.trim().toLowerCase();
    final filteredSubjects = query.isEmpty
        ? allSubjects
        : allSubjects.where((s) {
            return s.name.toLowerCase().contains(query) ||
                s.subjectCode.toLowerCase().contains(query) ||
                s.commissionCode.toLowerCase().contains(query);
          }).toList();

    return _WorkspaceCard(
      palette: palette,
      icon: Icons.school_outlined,
      title: 'Materias a respaldar',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: palette.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '$validSelectedCount / ${allSubjects.length}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: palette.linkAccent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          MielHoverLink(
            text: 'Todas',
            fontSize: 12,
            onTap: () {
              setState(() {
                _selectedCommissionIds
                  ..clear()
                  ..addAll(allSubjects.map((s) => s.idComision));
              });
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '·',
              style: TextStyle(color: palette.textMuted, fontSize: 12),
            ),
          ),
          MielHoverLink(
            text: 'Ninguna',
            fontSize: 12,
            onTap: () {
              setState(() {
                _selectedCommissionIds.clear();
              });
            },
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (allSubjects.length > 4)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val),
                style: TextStyle(fontSize: 13, color: palette.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Filtrar por materia o código...',
                  hintStyle: TextStyle(color: palette.textMuted, fontSize: 13),
                  prefixIcon: Icon(
                    Icons.search,
                    size: 18,
                    color: palette.textMuted,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.close,
                            size: 16,
                            color: palette.textMuted,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: palette.inputBackground,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: BorderSide(color: palette.inputBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: BorderSide(color: palette.inputBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: BorderSide(color: palette.primary, width: 1.4),
                  ),
                ),
              ),
            ),
          if (allSubjects.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Todavía no hay materias sincronizadas en esta cuenta.',
                style: TextStyle(fontSize: 13, color: palette.textSecondary),
              ),
            )
          else if (filteredSubjects.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No se encontraron materias que coincidan con "$_searchQuery".',
                style: TextStyle(fontSize: 13, color: palette.textSecondary),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredSubjects.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: palette.divider),
              itemBuilder: (context, idx) {
                final subj = filteredSubjects[idx];
                final isSelected = _selectedCommissionIds.contains(
                  subj.idComision,
                );
                return _SubjectSelectionRow(
                  subject: subj,
                  selected: isSelected,
                  palette: palette,
                  onToggle: () {
                    setState(() {
                      if (isSelected) {
                        _selectedCommissionIds.remove(subj.idComision);
                      } else {
                        _selectedCommissionIds.add(subj.idComision);
                      }
                    });
                  },
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildConfigurationColumn({
    required MielPalette palette,
    required List<Subject> allSubjects,
    required int validSelectedCount,
    required bool canStart,
  }) {
    final activeModules = <String>[
      if (_includeContenidos) 'Contenidos',
      if (_includeForos) 'Foros',
    ];
    final activeFormats = <String>[
      if (_exportMarkdown) 'MD',
      if (_exportHtml) 'HTML',
      if (_exportJson) 'JSON',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Módulos y formatos
        _WorkspaceCard(
          palette: palette,
          icon: Icons.layers_outlined,
          title: 'Contenido a incluir',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _OptionSwitchRow(
                icon: Icons.folder_copy_outlined,
                title: 'Contenidos de cátedra',
                subtitle: 'Archivos, PDFs, carpetas e índice de enlaces externos (Drive, YouTube, etc.).',
                value: _includeContenidos,
                palette: palette,
                onChanged: (val) => setState(() => _includeContenidos = val),
              ),
              Divider(height: 1, color: palette.divider),
              _OptionSwitchRow(
                icon: Icons.forum_outlined,
                title: 'Foros de debate',
                subtitle: 'Hilos completos, respuestas y archivos adjuntos.',
                value: _includeForos,
                palette: palette,
                onChanged: (val) => setState(() => _includeForos = val),
              ),
              if (_includeForos) ...[
                Divider(height: 1, color: palette.divider),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Formatos de exportación de foros',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _FormatTogglePill(
                            label: 'Markdown (.md)',
                            selected: _exportMarkdown,
                            palette: palette,
                            onTap: () => setState(
                              () => _exportMarkdown = !_exportMarkdown,
                            ),
                          ),
                          _FormatTogglePill(
                            label: 'HTML offline (.html)',
                            selected: _exportHtml,
                            palette: palette,
                            onTap: () =>
                                setState(() => _exportHtml = !_exportHtml),
                          ),
                          _FormatTogglePill(
                            label: 'JSON (.json)',
                            selected: _exportJson,
                            palette: palette,
                            onTap: () =>
                                setState(() => _exportJson = !_exportJson),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. Modo y destino
        _WorkspaceCard(
          palette: palette,
          icon: Icons.folder_outlined,
          title: 'Destino y modo de descarga',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _OptionSwitchRow(
                icon: Icons.bolt_outlined,
                title: 'Modo incremental',
                subtitle: 'Omite archivos ya respaldados para descargar solo material nuevo o modificado.',
                value: _incremental,
                palette: palette,
                onChanged: (val) => setState(() => _incremental = val),
              ),
              Divider(height: 1, color: palette.divider),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Carpeta de destino',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: palette.inputBackground,
                              border: Border.all(color: palette.inputBorder),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.folder_outlined,
                                  size: 16,
                                  color: palette.linkAccent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _destinationPath.isNotEmpty
                                        ? _destinationPath
                                        : 'Resolviendo carpeta…',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: palette.textPrimary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _FlatActionButton(
                          icon: Icons.drive_folder_upload_outlined,
                          label: 'Examinar',
                          palette: palette,
                          isPrimary: false,
                          onTap: _pickDestinationFolder,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. Resumen y botón principal
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.primary.withValues(alpha: 0.07),
            border: Border.all(color: palette.primary.withValues(alpha: 0.28)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    size: 18,
                    color: palette.linkAccent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Resumen del respaldo',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _SummaryChip(
                    label:
                        '$validSelectedCount ${validSelectedCount == 1 ? 'materia' : 'materias'}',
                    palette: palette,
                  ),
                  _SummaryChip(
                    label: activeModules.isEmpty
                        ? 'Sin módulos'
                        : activeModules.join(' + '),
                    palette: palette,
                  ),
                  if (_includeForos && activeFormats.isNotEmpty)
                    _SummaryChip(
                      label: 'Foros: ${activeFormats.join(', ')}',
                      palette: palette,
                    ),
                  _SummaryChip(
                    label: _incremental ? 'Incremental' : 'Completo',
                    palette: palette,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 42,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.download_rounded, size: 19),
                  label: const Text(
                    'Iniciar respaldo',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: palette.primary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: palette.primary.withValues(
                      alpha: 0.35,
                    ),
                    disabledForegroundColor: Colors.white70,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  onPressed: canStart
                      ? () => _startDownload(allSubjects)
                      : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProgressDashboard({
    required MielPalette palette,
    required bool isCompact,
  }) {
    final frac = _progress.progressFraction;
    final pct = (frac * 100).toInt();
    final mb = (_progress.totalBytesDownloaded / (1024 * 1024)).toStringAsFixed(
      1,
    );
    final isRunning = _progress.isRunning;
    final isFinished = _progress.isFinished;

    final statusTitle = isFinished
        ? 'Respaldo completado'
        : _progress.isPaused
        ? 'Respaldo pausado'
        : 'Descargando respaldo…';
    final statusSubtitle = isFinished
        ? 'Los archivos y foros quedaron organizados en tu carpeta local.'
        : _progress.isPaused
        ? 'Podés reanudar cuando quieras o cancelar el proceso.'
        : 'Mantené esta ventana abierta mientras se descargan los recursos de MIeL.';
    final statusIcon = isFinished
        ? Icons.check_circle_outline_rounded
        : _progress.isPaused
        ? Icons.pause_circle_outline_rounded
        : Icons.downloading_rounded;

    final metricCards = <Widget>[
      _MetricStatCard(
        icon: Icons.check_circle_outline,
        label: 'Completados',
        value: '${_progress.completedItems}',
        accent: palette.primary,
        palette: palette,
      ),
      _MetricStatCard(
        icon: Icons.fast_forward_outlined,
        label: 'Omitidos',
        value: '${_progress.skippedItems}',
        accent: palette.textSecondary,
        palette: palette,
      ),
      _MetricStatCard(
        icon: Icons.sd_storage_outlined,
        label: 'Descargado',
        value: '$mb MB',
        accent: palette.linkAccent,
        palette: palette,
      ),
      _MetricStatCard(
        icon: Icons.error_outline,
        label: 'Errores',
        value: '${_progress.failedItems}',
        accent: _progress.failedItems > 0
            ? palette.badgeRed
            : palette.textSecondary,
        palette: palette,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Banner de estado y barra de progreso
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: palette.cardBackground,
            border: Border.all(
              color: isFinished
                  ? palette.primary.withValues(alpha: 0.5)
                  : palette.cardBorder,
            ),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: palette.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(statusIcon, color: palette.primary, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          statusTitle,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          statusSubtitle,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '$pct%',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: palette.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: _progress.totalItems > 0 ? frac : null,
                  minHeight: 8,
                  backgroundColor: palette.divider,
                  valueColor: AlwaysStoppedAnimation<Color>(palette.primary),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: palette.inputBackground,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: palette.cardBorder),
                ),
                child: Row(
                  children: [
                    if (isRunning && !_progress.isPaused)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              palette.primary,
                            ),
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Icon(
                          isFinished ? Icons.done_all : Icons.pause,
                          size: 16,
                          color: palette.linkAccent,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        _progress.currentItemLabel.isNotEmpty
                            ? _progress.currentItemLabel
                            : 'Procesando recursos…',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textPrimary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Grid de métricas
        if (isCompact)
          Column(
            children: [
              Row(
                children: [
                  Expanded(child: metricCards[0]),
                  const SizedBox(width: 12),
                  Expanded(child: metricCards[1]),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: metricCards[2]),
                  const SizedBox(width: 12),
                  Expanded(child: metricCards[3]),
                ],
              ),
            ],
          )
        else
          Row(
            children: [
              for (var i = 0; i < metricCards.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: metricCards[i]),
              ],
            ],
          ),
        const SizedBox(height: 16),

        // Barra inferior de destino + controles
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: palette.cardBackground,
            border: Border.all(color: palette.cardBorder),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.folder_outlined,
                    size: 17,
                    color: palette.linkAccent,
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Text(
                      _destinationPath,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isRunning) ...[
                    _FlatActionButton(
                      icon: Icons.stop_rounded,
                      label: 'Cancelar',
                      palette: palette,
                      isPrimary: false,
                      danger: true,
                      onTap: () => _manager?.cancel(),
                    ),
                    const SizedBox(width: 10),
                    _FlatActionButton(
                      icon: _progress.isPaused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                      label: _progress.isPaused ? 'Reanudar' : 'Pausar',
                      palette: palette,
                      isPrimary: true,
                      onTap: () {
                        if (_progress.isPaused) {
                          _manager?.resume();
                        } else {
                          _manager?.pause();
                        }
                      },
                    ),
                  ] else ...[
                    _FlatActionButton(
                      icon: Icons.folder_open_outlined,
                      label: 'Abrir carpeta',
                      palette: palette,
                      isPrimary: false,
                      onTap: _openDestinationFolder,
                    ),
                    const SizedBox(width: 10),
                    _FlatActionButton(
                      icon: Icons.refresh_rounded,
                      label: 'Configurar otro respaldo',
                      palette: palette,
                      isPrimary: true,
                      onTap: _resetAfterFinished,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WorkspaceCard extends StatelessWidget {
  const _WorkspaceCard({
    required this.palette,
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
  });

  final MielPalette palette;
  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.cardBackground,
        border: Border.all(color: palette.cardBorder),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 18, color: palette.linkAccent),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          Divider(height: 1, color: palette.divider),
          child,
        ],
      ),
    );
  }
}

class _SubjectSelectionRow extends StatefulWidget {
  const _SubjectSelectionRow({
    required this.subject,
    required this.selected,
    required this.palette,
    required this.onToggle,
  });

  final Subject subject;
  final bool selected;
  final MielPalette palette;
  final VoidCallback onToggle;

  @override
  State<_SubjectSelectionRow> createState() => _SubjectSelectionRowState();
}

class _SubjectSelectionRowState extends State<_SubjectSelectionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final subj = widget.subject;
    final metaParts = <String>[
      if (subj.subjectCode.isNotEmpty) subj.subjectCode,
      if (subj.commissionCode.isNotEmpty) 'Com. ${subj.commissionCode}',
    ];

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onToggle,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          decoration: BoxDecoration(
            color: _hovered
                ? palette.cardHover
                : (widget.selected
                      ? palette.primary.withValues(alpha: 0.06)
                      : Colors.transparent),
            border: Border(
              left: BorderSide(
                color: widget.selected ? palette.primary : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(13, 11, 16, 11),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: widget.selected ? palette.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: widget.selected
                        ? palette.primary
                        : palette.inputBorder,
                    width: 1.5,
                  ),
                ),
                child: widget.selected
                    ? const Icon(Icons.check, size: 13, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subj.displayName,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: palette.textPrimary,
                      ),
                    ),
                    if (metaParts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        metaParts.join(' · '),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 6,
                children: [
                  if (subj.hasContenidos)
                    _MiniCapabilityBadge(
                      icon: Icons.folder_outlined,
                      tooltip: 'Tiene Contenidos',
                      palette: palette,
                    ),
                  if (subj.hasForo)
                    _MiniCapabilityBadge(
                      icon: Icons.forum_outlined,
                      tooltip: 'Tiene Foros',
                      palette: palette,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniCapabilityBadge extends StatelessWidget {
  const _MiniCapabilityBadge({
    required this.icon,
    required this.tooltip,
    required this.palette,
  });

  final IconData icon;
  final String tooltip;
  final MielPalette palette;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: palette.inputBackground,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: palette.cardBorder),
        ),
        child: Icon(icon, size: 14, color: palette.textSecondary),
      ),
    );
  }
}

class _OptionSwitchRow extends StatelessWidget {
  const _OptionSwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.palette,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final MielPalette palette;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      hoverColor: palette.cardHover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: palette.linkAccent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: palette.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(
              value: value,
              activeThumbColor: Colors.white,
              activeTrackColor: palette.primary,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _FormatTogglePill extends StatelessWidget {
  const _FormatTogglePill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final MielPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? palette.primary.withValues(alpha: 0.14)
                : palette.inputBackground,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: selected ? palette.primary : palette.inputBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_rounded : Icons.add_rounded,
                size: 14,
                color: selected ? palette.linkAccent : palette.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? palette.linkAccent : palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({required this.label, required this.palette});

  final String label;
  final MielPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: palette.cardBackground,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: palette.textPrimary,
        ),
      ),
    );
  }
}

class _MetricStatCard extends StatelessWidget {
  const _MetricStatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
    required this.palette,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color accent;
  final MielPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.cardBackground,
        border: Border.all(color: palette.cardBorder),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _FlatActionButton extends StatelessWidget {
  const _FlatActionButton({
    required this.icon,
    required this.label,
    required this.palette,
    required this.isPrimary,
    this.danger = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final MielPalette palette;
  final bool isPrimary;
  final bool danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = isPrimary
        ? (onTap != null
              ? palette.primary
              : palette.primary.withValues(alpha: 0.35))
        : palette.buttonSecondaryBackground;
    final fg = isPrimary
        ? Colors.white
        : (danger ? palette.badgeRed : palette.textPrimary);
    final borderColor = isPrimary
        ? Colors.transparent
        : (danger
              ? palette.badgeRed.withValues(alpha: 0.5)
              : palette.cardBorder);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        hoverColor: isPrimary
            ? palette.primaryHover
            : palette.buttonSecondaryHover,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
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
