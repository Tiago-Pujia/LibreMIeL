import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_providers.dart';
import '../../core/models/miel_models.dart';
import '../../core/network/miel_client.dart';
import '../../core/storage/app_database.dart';
import '../../core/theme/libremiel_brand.dart';
import '../../core/theme/miel_theme.dart';
import '../../platform/android_widget_service.dart';
import '../../platform/notification_service.dart';
import '../../platform/updater/updater_controller.dart';
import '../feed/feed_screen.dart';
import '../historico/historico_home_view.dart';
import '../historico/historico_providers.dart';
import '../historico/historico_widgets.dart';
import '../modules/module_providers.dart';
import '../modules/module_reader_host.dart';
import '../modules/module_sections.dart';
import '../modules/widgets/module_state_views.dart';
import '../navigation/browser_find_bar.dart';
import '../navigation/browser_find_controller.dart';
import '../navigation/browser_navigation_host.dart';
import '../navigation/browser_zoom_viewport.dart';
import '../navigation/draft_dirty_registry.dart';
import '../navigation/navigation_history_controller.dart';
import '../navigation/navigation_history_entry.dart';
import '../settings/settings_screen.dart';
import '../subjects/miel_home_view.dart';
import '../downloads/bulk_download_sheet.dart';
import '../updates/update_dialog.dart';
import 'widgets/miel_status_banner.dart';

/// Shell principal de LibreMIeL fiel al layout de MIeL UNLaM:
/// - Fila 1: Barra de marca superior (`#FFFFFF` / `#121212`) con usuario y links.
/// - Fila 2: Barra verde `#menu-principal` (`#009674` / `#128268`) con breadcrumbs y acciones.
/// - Menú lateral izquierdo (`230px` fijo en `>992px`, Drawer deslizable en `<=992px`).
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  final ScrollController _contentScrollController = ScrollController();
  final FocusNode _nativeSearchFocusNode = FocusNode(
    debugLabel: 'NativeSearchFocus',
  );
  int _moduleSectionNavTick = 0;
  int _findFocusTick = 0;
  MielProfileTab _settingsInitialTab = MielProfileTab.datosPersonales;

  StreamSubscription<NotificationTapPayload>? _notifTapSub;
  StreamSubscription<NotificationTapPayload>? _widgetTapSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notifTapSub = NotificationService.onNotificationTapped.stream.listen((
      payload,
    ) {
      if (!mounted) return;
      unawaited(_handleNotificationPayloadTap(payload));
    });
    _widgetTapSub = AndroidWidgetService.onWidgetTapped.stream.listen((
      payload,
    ) {
      if (!mounted) return;
      unawaited(_handleNotificationPayloadTap(payload));
    });
    unawaited(ref.read(androidWidgetServiceProvider).initialize());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkInitialNotification());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notifTapSub?.cancel();
    _widgetTapSub?.cancel();
    _contentScrollController.dispose();
    _nativeSearchFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !kIsWeb && Platform.isAndroid) {
      // WorkManager ejecuta en un motor Flutter independiente: al volver a
      // primer plano notificamos a Drift para refrescar streams de novedades y materias.
      ref.read(databaseProvider).notifyExternalTableUpdates();
      unawaited(
        ref.read(appSessionProvider.notifier).syncAndroidWidgetFromDb(),
      );
    }
  }

  Future<void> _checkInitialNotification() async {
    final details = await ref
        .read(notificationServiceProvider)
        .getLaunchDetails();
    if (!mounted) return;
    if (details != null && details.didNotificationLaunchApp) {
      final raw = details.notificationResponse?.payload;
      if (raw != null && raw.isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            await _handleNotificationPayloadTap(
              NotificationTapPayload.fromJson(decoded),
            );
            return;
          }
        } catch (_) {}
      }
    }

    final widgetPayload = await ref
        .read(androidWidgetServiceProvider)
        .consumeInitialTapPayload();
    if (!mounted || widgetPayload == null) return;
    await _handleNotificationPayloadTap(widgetPayload);
  }

  String? _extractForoTopicId(String targetUrl) {
    if (targetUrl.isEmpty) return null;
    final match = RegExp(
      r'/(?:idTema|tema)/(\d+)',
      caseSensitive: false,
    ).firstMatch(targetUrl);
    return match?.group(1);
  }

  Future<void> _handleNotificationPayloadTap(
    NotificationTapPayload payload,
  ) async {
    if (!mounted) return;

    if (payload.notificationId != null) {
      unawaited(
        ref
            .read(databaseProvider)
            .markNotificationRead(payload.notificationId!)
            .catchError((_) {}),
      );
    }

    if (payload.module == 'app_update' ||
        payload.targetUrl.startsWith('libremiel://update')) {
      final updater = ref.read(updaterProvider);
      if (updater.availableRelease == null && !updater.isChecking) {
        unawaited(
          ref.read(updaterProvider.notifier).checkForUpdates(manual: true),
        );
      }
      UpdateDialog.show(context);
      return;
    }

    if (payload.module == 'home' || payload.idComision == 'home') {
      _goHome();
      return;
    }

    if (payload.module == 'novedades' ||
        payload.idComision.isEmpty ||
        payload.idComision == 'global' ||
        payload.idComision == 'sistema') {
      _goNovedades();
      return;
    }

    var subjects = ref.read(subjectsStreamProvider).value ?? const <Subject>[];
    if (subjects.isEmpty) {
      // En arranques en frío (app cerrada) el StreamProvider puede no haber
      // emitido todavía: consultar SQLite directamente para no perder el toque.
      try {
        subjects = await ref.read(databaseProvider).getAllSubjects();
      } catch (_) {
        subjects = const <Subject>[];
      }
      if (!mounted) return;
    }

    final tool = switch (payload.module) {
      'contenidos' => MielToolKind.contenidos,
      'portafolio' => MielToolKind.portafolio,
      'mensajeria' => MielToolKind.mensajeria,
      'foros' || 'foro' => MielToolKind.foro,
      'evaluacion' => MielToolKind.evaluacion,
      _ => null,
    };

    if (tool != null) {
      final topicId = tool == MielToolKind.foro
          ? _extractForoTopicId(payload.targetUrl)
          : null;
      final opened = _openModuleById(
        subjects,
        payload.idComision,
        tool,
        foroTopicId: topicId,
      );
      if (!opened) {
        _goNovedades();
      }
    } else {
      _goNovedades();
    }
  }

  Future<void> _navigateTo(
    NavigationHistoryEntry next, {
    bool replace = false,
  }) async {
    final canProceed = await confirmDiscardDirtyDraftsIfNeeded(
      context,
      ref.read(draftDirtyRegistryProvider),
    );
    if (!canProceed) return;

    if (_contentScrollController.hasClients) {
      ref
          .read(navigationHistoryProvider.notifier)
          .saveScrollOffset(_contentScrollController.offset);
    }
    ref.read(browserFindProvider.notifier).close();

    ref
        .read(navigationHistoryProvider.notifier)
        .navigateTo(next, replace: replace);
    _closeDrawerIfOpen();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_contentScrollController.hasClients) {
        _contentScrollController.jumpTo(next.scrollOffset);
      }
    });
  }

  Future<void> _goBack() async {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _closeDrawerIfOpen();
      return;
    }
    if (ref.read(browserFindProvider).isOpen) {
      ref.read(browserFindProvider.notifier).close();
      return;
    }
    final canProceed = await confirmDiscardDirtyDraftsIfNeeded(
      context,
      ref.read(draftDirtyRegistryProvider),
    );
    if (!canProceed) return;

    if (_contentScrollController.hasClients) {
      ref
          .read(navigationHistoryProvider.notifier)
          .saveScrollOffset(_contentScrollController.offset);
    }
    ref.read(browserFindProvider.notifier).close();

    final prev = ref.read(navigationHistoryProvider.notifier).goBack();
    if (prev != null) {
      markBfCacheRestoreKeys([prev.locationKey]);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_contentScrollController.hasClients) {
          _contentScrollController.jumpTo(prev.scrollOffset);
        }
      });
    }
  }

  Future<void> _goForward() async {
    final canProceed = await confirmDiscardDirtyDraftsIfNeeded(
      context,
      ref.read(draftDirtyRegistryProvider),
    );
    if (!canProceed) return;

    if (_contentScrollController.hasClients) {
      ref
          .read(navigationHistoryProvider.notifier)
          .saveScrollOffset(_contentScrollController.offset);
    }
    ref.read(browserFindProvider.notifier).close();

    final next = ref.read(navigationHistoryProvider.notifier).goForward();
    if (next != null) {
      markBfCacheRestoreKeys([next.locationKey]);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_contentScrollController.hasClients) {
          _contentScrollController.jumpTo(next.scrollOffset);
        }
      });
    }
  }

  void _reloadActiveRoute({bool forceLive = false}) {
    final current = ref.read(navigationHistoryProvider).current;
    if (forceLive) {
      markForceLiveCacheKeys([current.locationKey]);
    }
    invalidateRouteProviders(ref, current, forceLive: forceLive);
  }

  void _goHome() {
    _navigateTo(const NavigationHistoryEntry.home());
  }

  void _goNovedades() {
    _navigateTo(const NavigationHistoryEntry.novedades());
  }

  void _goAjustes({
    MielProfileTab initialTab = MielProfileTab.ajustesLibreMiel,
  }) {
    setState(() {
      _settingsInitialTab = initialTab;
    });
    _navigateTo(const NavigationHistoryEntry.ajustes());
  }

  void _goRespaldo({String? initialSubjectId, String? historicoTermId}) {
    _navigateTo(
      NavigationHistoryEntry.respaldo(
        subjectId: initialSubjectId,
        historicoTermId: historicoTermId,
      ),
    );
  }

  void _goHistoricoTerm(MielHistoricalTerm term) {
    _navigateTo(NavigationHistoryEntry.historico(termId: term.termId));
    unawaited(ref.read(historicoSessionsProvider.notifier).loadTerm(term));
  }

  Future<void> _openHistoricoSelector() async {
    _closeDrawerIfOpen();
    final activeTerm = ref.read(activeHistoricoTermProvider);
    final result = await showHistoricoTermSelector(
      context,
      activeTermId: activeTerm?.termId,
    );
    if (!mounted || result == null) return;
    if (result.returnToCurrent) {
      _goHome();
      return;
    }
    if (result.term != null) {
      _goHistoricoTerm(result.term!);
    }
  }

  void _openUserProfile(AppSessionState session, List<Subject> subjects) {
    _goAjustes(initialTab: MielProfileTab.datosPersonales);
  }

  void _openModule(
    Subject subject,
    MielToolKind tool, {
    String? foroTopicId,
    PortfolioPractice? portafolioPractice,
    MensajeriaViewRouteState? mensajeriaState,
    String? historicoTermId,
  }) {
    _moduleSectionNavTick++;
    _navigateTo(
      NavigationHistoryEntry.module(
        subjectId: subject.idComision,
        tool: tool,
        moduleSectionIndex: defaultSectionIndexForTool(tool),
        foroTopicId: tool == MielToolKind.foro ? foroTopicId : null,
        portafolioPractice: portafolioPractice,
        mensajeriaState: mensajeriaState ?? const MensajeriaViewRouteState(),
        historicoTermId: historicoTermId,
      ),
    );
  }

  bool _openModuleById(
    List<Subject> subjects,
    String idComision,
    MielToolKind tool, {
    String? foroTopicId,
  }) {
    final match = subjects.where((s) => s.idComision == idComision).firstOrNull;
    if (match == null) return false;
    _openModule(match, tool, foroTopicId: foroTopicId);
    return true;
  }

  void _selectModuleSection(int idx) {
    final current = ref.read(navigationHistoryProvider).current;
    _moduleSectionNavTick++;
    _navigateTo(
      current.copyWith(
        moduleSectionIndex: idx,
        clearForoTopicId: true,
        clearPortafolioPractice: true,
        mensajeriaState: const MensajeriaViewRouteState(),
      ),
    );
  }

  void _closeDrawerIfOpen() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openExternal(String url) async {
    _closeDrawerIfOpen();
    final uri = Uri.tryParse(url);
    if (uri != null) {
      try {
        final launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!launched) {
          await launchUrl(uri);
        }
      } catch (_) {
        try {
          await launchUrl(uri);
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final session = ref.watch(appSessionProvider);
    final subjects = ref.watch(subjectsStreamProvider).value ?? const [];
    final unreadCount = ref.watch(unreadNotificationsCountProvider).value ?? 0;
    final historyState = ref.watch(navigationHistoryProvider);
    final currentEntry = historyState.current;
    final findState = ref.watch(browserFindProvider);
    final activeHistoricoTerm = ref.watch(activeHistoricoTermProvider);
    final activeHistoricoState = activeHistoricoTerm != null
        ? ref.watch(historicoTermStateProvider(activeHistoricoTerm.termId))
        : null;
    final effectiveSubjects = currentEntry.isHistorical
        ? (activeHistoricoState?.subjects ?? const <Subject>[])
        : subjects;

    final width = MediaQuery.sizeOf(context).width;
    final hasDesktopSidebar = width > 992;
    final isMobileHeader = width <= 600;

    Subject? activeSubject;
    if (currentEntry.section == BrowserShellSection.module &&
        currentEntry.subjectId != null) {
      activeSubject = effectiveSubjects
          .where((s) => s.idComision == currentEntry.subjectId)
          .firstOrNull;
    }

    final effectiveSection =
        (currentEntry.section == BrowserShellSection.module &&
            activeSubject == null)
        ? (currentEntry.isHistorical
              ? BrowserShellSection.historico
              : BrowserShellSection.home)
        : currentEntry.section;

    final activeTool = currentEntry.tool;
    final activeModuleSectionIndex = currentEntry.moduleSectionIndex;
    final activeForoTopicId = currentEntry.foroTopicId;

    final sidebarWidget = _MielSidebar(
      section: effectiveSection,
      activeSubject: activeSubject,
      activeTool: activeTool,
      activeModuleSectionIndex: activeModuleSectionIndex,
      activeForoTopicId: activeForoTopicId,
      activeHistoricoTerm: activeHistoricoTerm,
      unreadAlertsCount: unreadCount,
      openWebUrl: currentEntry.canonicalMielUrl(),
      onSelectNovedades: _goNovedades,
      onSelectAjustes: _goAjustes,
      onOpenHistoricoSelector: _openHistoricoSelector,
      onSelectModuleSection: _selectModuleSection,
      onSelectForoTopic: (topicId) {
        _navigateTo(
          currentEntry.copyWith(
            tool: MielToolKind.foro,
            foroTopicId: topicId,
            clearForoTopicId: topicId == null,
          ),
        );
      },
      onOpenBulkDownload: () {
        _goRespaldo(
          initialSubjectId: activeSubject?.idComision,
          historicoTermId: activeHistoricoTerm?.termId,
        );
      },
      onOpenExternal: _openExternal,
    );

    final mainView = switch (effectiveSection) {
      BrowserShellSection.home => MielHomeView(
        onOpenModule: _openModule,
        onOpenNotifications: _goNovedades,
        scrollController: _contentScrollController,
        inPageFindQuery: findState.query,
      ),
      BrowserShellSection.historico => HistoricoHomeView(
        term:
            activeHistoricoTerm ??
            MielHistoricalTerm(
              termId: currentEntry.historicoTermId ?? '1C2026',
              label: currentEntry.historicoTermId ?? 'MIeL Histórico',
              shortLabel: currentEntry.historicoTermId ?? 'MIeL Histórico',
              groupTitle: 'MIeL Histórico',
              baseUrl: currentEntry.effectiveBaseUrl,
            ),
        onOpenModule: (subject, tool) => _openModule(
          subject,
          tool,
          historicoTermId:
              activeHistoricoTerm?.termId ?? currentEntry.historicoTermId,
        ),
        onChangeTerm: _openHistoricoSelector,
        scrollController: _contentScrollController,
        inPageFindQuery: findState.query,
      ),
      BrowserShellSection.novedades => FeedScreen(
        onOpenSubjectModule: (idComision, tool) =>
            _openModuleById(subjects, idComision, tool),
        scrollController: _contentScrollController,
        inPageFindQuery: findState.query,
      ),
      BrowserShellSection.ajustes => SettingsScreen(
        initialTab: _settingsInitialTab,
        onGoHome: _goHome,
      ),
      BrowserShellSection.respaldo => BulkDownloadScreen(
        initialSubjectId: currentEntry.subjectId,
        historicoTermId: currentEntry.historicoTermId,
        scrollController: _contentScrollController,
      ),
      BrowserShellSection.module => ModuleReaderHost(
        subject: activeSubject!,
        tool: activeTool,
        sectionIndex: activeModuleSectionIndex,
        sectionResetTick: _moduleSectionNavTick,
        onSelectSection: _selectModuleSection,
        selectedForoTopicId: activeForoTopicId,
        onSelectForoTopic: (topicId) {
          _navigateTo(
            currentEntry.copyWith(
              tool: MielToolKind.foro,
              foroTopicId: topicId,
              clearForoTopicId: topicId == null,
            ),
          );
        },
        mensajeriaState: currentEntry.mensajeriaState,
        onMensajeriaStateChanged: (nextState) {
          _navigateTo(currentEntry.copyWith(mensajeriaState: nextState));
        },
        selectedPortafolioPractice: currentEntry.portafolioPractice,
        hasControlledPortafolioPractice:
            currentEntry.portafolioPractice != null,
        onSelectPortafolioPractice: (practice) {
          _navigateTo(
            currentEntry.copyWith(
              portafolioPractice: practice,
              clearPortafolioPractice: practice == null,
            ),
          );
        },
        scrollController: _contentScrollController,
        inPageFindQuery: findState.query,
        nativeSearchFocusNode: _nativeSearchFocusNode,
        findFocusTick: _findFocusTick,
        readOnly: currentEntry.isHistorical,
        baseUrl: currentEntry.effectiveBaseUrl,
      ),
    };

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: palette.pageBackground,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
    );

    final contentArea = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (findState.isOpen)
          BrowserFindBar(
            initialQuery: findState.query,
            onQueryChanged: (query) {
              ref.read(browserFindProvider.notifier).setQuery(query);
            },
            onClose: () {
              ref.read(browserFindProvider.notifier).close();
            },
          ),
        Expanded(child: mainView),
      ],
    );

    final scaffold = Scaffold(
      key: _scaffoldKey,
      backgroundColor: palette.pageBackground,
      drawer: hasDesktopSidebar
          ? null
          : Drawer(
              width: 248,
              backgroundColor: palette.sidebarBackground,
              shape: const RoundedRectangleBorder(),
              child: SafeArea(child: sidebarWidget),
            ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            _MielDoubleHeader(
              isMobileHeader: isMobileHeader,
              hasDesktopSidebar: hasDesktopSidebar,
              section: effectiveSection,
              session: session,
              subjects: effectiveSubjects,
              activeSubject: activeSubject,
              activeTool: activeTool,
              activeHistoricoTerm: activeHistoricoTerm,
              unreadAlertsCount: unreadCount,
              canGoBack: historyState.canGoBack,
              canGoForward: historyState.canGoForward,
              onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              onGoHome: _goHome,
              onGoHistoricoHome: activeHistoricoTerm != null
                  ? () => _goHistoricoTerm(activeHistoricoTerm)
                  : null,
              onGoNovedades: _goNovedades,
              onGoBack: _goBack,
              onGoForward: _goForward,
              onReload: ({bool forceLive = false}) =>
                  _reloadActiveRoute(forceLive: forceLive),
              onOpenProfile: () => _openUserProfile(session, subjects),
              onSelectSubject: (subject) {
                final tools = subject.enabledTools;
                final nextTool = tools.contains(activeTool)
                    ? activeTool
                    : (tools.isNotEmpty
                          ? tools.first
                          : MielToolKind.contenidos);
                _openModule(
                  subject,
                  nextTool,
                  historicoTermId: activeHistoricoTerm?.termId,
                );
              },
              onSelectTool: (tool) {
                if (activeSubject != null) {
                  _openModule(
                    activeSubject,
                    tool,
                    historicoTermId: activeHistoricoTerm?.termId,
                  );
                }
              },
              onToggleTheme: () => ref
                  .read(appSessionProvider.notifier)
                  .toggleThemeMode(Theme.of(context).brightness),
              onLogout: () => ref.read(appSessionProvider.notifier).logout(),
            ),

            const MielStatusBanner(),

            if (activeHistoricoTerm != null)
              HistoricoContextBanner(
                term: activeHistoricoTerm,
                onChangeTerm: _openHistoricoSelector,
                onReturnToCurrentMiel: _goHome,
              ),

            if (session.authPausedReason != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: palette.paleRedBackground,
                  border: Border(
                    bottom: BorderSide(color: palette.paleRedBorder),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 20,
                      color: palette.badgeRed,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Sincronización pausada: ${session.authPausedReason}',
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          ref.read(appSessionProvider.notifier).logout(),
                      child: Text(
                        'Actualizar clave',
                        style: TextStyle(
                          color: palette.badgeRed,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            Expanded(
              child: BrowserZoomViewport(
                zoomScale: session.uiZoomScale,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasDesktopSidebar)
                      Container(
                        width: 230,
                        decoration: BoxDecoration(
                          color: palette.sidebarBackground,
                          border: Border(
                            right: BorderSide(color: palette.sidebarBorder),
                          ),
                        ),
                        child: sidebarWidget,
                      ),
                    Expanded(child: contentArea),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
            _closeDrawerIfOpen();
            return;
          }
          if (ref.read(browserFindProvider).isOpen) {
            ref.read(browserFindProvider.notifier).close();
            return;
          }
          final canProceed = await confirmDiscardDirtyDraftsIfNeeded(
            context,
            ref.read(draftDirtyRegistryProvider),
          );
          if (!canProceed) return;

          if (ref.read(navigationHistoryProvider).canGoBack) {
            await _goBack();
            return;
          }
          if (context.mounted) {
            SystemNavigator.pop();
          }
        },
        child: BrowserNavigationHost(
          onBack: _goBack,
          onForward: _goForward,
          onReload: ({bool forceLive = false}) =>
              _reloadActiveRoute(forceLive: forceLive),
          onEscape: () {
            if (ref.read(browserFindProvider).isOpen) {
              ref.read(browserFindProvider.notifier).close();
              return;
            }
            if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
              _closeDrawerIfOpen();
              return;
            }
          },
          onFindInPage: () {
            ref.read(browserFindProvider.notifier).open();
            _findFocusTick++;
            _nativeSearchFocusNode.requestFocus();
          },
          onGoHome: _goHome,
          onStepZoom: (delta) =>
              ref.read(appSessionProvider.notifier).stepUiZoomScale(delta),
          onResetZoom: () =>
              ref.read(appSessionProvider.notifier).resetUiZoomScale(),
          contentScrollController: _contentScrollController,
          child: scaffold,
        ),
      ),
    );
  }
}

/// Barra doble superior fiel a MIeL con hovers visibles en todos los controles:
/// 1) Barra de marca blanca/negra (`54px`) con perfil de usuario
/// 2) Barra de navegación verde esmeralda `#menu-principal` (`40px`) con sombra
class _MielDoubleHeader extends StatelessWidget {
  const _MielDoubleHeader({
    required this.isMobileHeader,
    required this.hasDesktopSidebar,
    required this.section,
    required this.session,
    required this.subjects,
    required this.activeSubject,
    required this.activeTool,
    required this.activeHistoricoTerm,
    required this.unreadAlertsCount,
    required this.canGoBack,
    required this.canGoForward,
    required this.onOpenDrawer,
    required this.onGoHome,
    required this.onGoHistoricoHome,
    required this.onGoNovedades,
    required this.onGoBack,
    required this.onGoForward,
    required this.onReload,
    required this.onOpenProfile,
    required this.onSelectSubject,
    required this.onSelectTool,
    required this.onToggleTheme,
    required this.onLogout,
  });

  final bool isMobileHeader;
  final bool hasDesktopSidebar;
  final BrowserShellSection section;
  final AppSessionState session;
  final List<Subject> subjects;
  final Subject? activeSubject;
  final MielToolKind activeTool;
  final MielHistoricalTerm? activeHistoricoTerm;
  final int unreadAlertsCount;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onOpenDrawer;
  final VoidCallback onGoHome;
  final VoidCallback? onGoHistoricoHome;
  final VoidCallback onGoNovedades;
  final VoidCallback onGoBack;
  final VoidCallback onGoForward;
  final void Function({bool forceLive}) onReload;
  final VoidCallback onOpenProfile;
  final ValueChanged<Subject> onSelectSubject;
  final ValueChanged<MielToolKind> onSelectTool;
  final VoidCallback onToggleTheme;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final displayName = session.studentName.isNotEmpty
        ? session.studentName.toUpperCase()
        : 'ESTUDIANTE';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Fila 1: Barra de marca (54px) usando Material para hovers reales
        Material(
          color: palette.topBarBackground,
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: isMobileHeader ? 62 : 58,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: isMobileHeader
                    ? Center(
                        child: _HoverableBrandButton(onTap: onGoHome, size: 34),
                      )
                    : Row(
                        children: [
                          _HoverableBrandButton(onTap: onGoHome, size: 36),
                          const Spacer(),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                displayName,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textPrimary,
                                  height: 1.25,
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _TopLink(
                                    label: 'Mi perfil',
                                    color: palette.linkAccent,
                                    onTap: onOpenProfile,
                                  ),
                                  _TopLinkDot(color: palette.textMuted),
                                  _TopLink(
                                    label: 'Cerrar sesión',
                                    color: palette.linkAccent,
                                    onTap: onLogout,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(width: 12),
                          _HoverableAvatarButton(
                            palette: palette,
                            avatarUrl: session.studentAvatarUrl,
                            onTap: onOpenProfile,
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),

        // Fila 2: Barra verde esmeralda #menu-principal con soporte responsivo
        // (en móvil/angosto separa los breadcrumbs de materia y módulo en una
        // sub-barra dedicada para evitar desbordes y mantener visibles los
        // controles de navegación y cuenta).
        LayoutBuilder(
          builder: (context, constraints) {
            final barWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final showModuleBreadcrumbs =
                section == BrowserShellSection.module && activeSubject != null;
            final stackModuleBreadcrumbs =
                showModuleBreadcrumbs && (isMobileHeader || barWidth < 720);

            final leftButtonCount =
                (!hasDesktopSidebar ? 1 : 0) +
                (session.showBrowserNavControls ? 3 : 0) +
                1; // home
            final rightButtonCount = 1 + (isMobileHeader ? 2 : 0);
            final totalIconButtons = leftButtonCount + rightButtonCount;
            final horizontalPad = barWidth < 340 ? 4.0 : 6.0;
            final iconWidth =
                (stackModuleBreadcrumbs || !showModuleBreadcrumbs) &&
                    totalIconButtons > 0
                ? ((barWidth - horizontalPad * 2) / totalIconButtons).clamp(
                    28.0,
                    40.0,
                  )
                : 40.0;
            final iconSize = iconWidth < 34 ? 18.0 : 21.0;

            return Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: palette.primary,
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x29000000),
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 40,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: horizontalPad),
                      child: Row(
                        children: [
                          // Izquierda: menú móvil + navegación + home + breadcrumbs (escritorio)
                          if (!hasDesktopSidebar)
                            _NavIconAction(
                              tooltip: 'Menú lateral',
                              icon: Icons.menu,
                              width: iconWidth,
                              iconSize: iconSize,
                              onTap: onOpenDrawer,
                            ),
                          if (session.showBrowserNavControls) ...[
                            _NavIconAction(
                              tooltip: canGoBack
                                  ? 'Atrás (Alt+← / Mouse 4)'
                                  : 'Atrás (deshabilitado)',
                              icon: Icons.arrow_back,
                              width: iconWidth,
                              iconSize: iconSize,
                              onTap: canGoBack ? onGoBack : null,
                            ),
                            _NavIconAction(
                              tooltip: canGoForward
                                  ? 'Adelante (Alt+→ / Mouse 5)'
                                  : 'Adelante (deshabilitado)',
                              icon: Icons.arrow_forward,
                              width: iconWidth,
                              iconSize: iconSize,
                              onTap: canGoForward ? onGoForward : null,
                            ),
                            _NavIconAction(
                              tooltip: 'Recargar (F5 / Ctrl+R) [Shift = bypass caché]',
                              icon: Icons.refresh,
                              width: iconWidth,
                              iconSize: iconSize,
                              onTap: () => onReload(forceLive: false),
                            ),
                          ],
                          _NavIconAction(
                            tooltip: 'Menú principal (Materias activas)',
                            icon: Icons.home,
                            width: iconWidth,
                            iconSize: iconSize,
                            onTap: onGoHome,
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                if (showModuleBreadcrumbs &&
                                    !stackModuleBreadcrumbs) ...[
                                  Flexible(
                                    child: _SubjectBreadcrumbDropdown(
                                      activeSubject: activeSubject!,
                                      subjects: subjects,
                                      maxWidth: 280,
                                      onSelected: onSelectSubject,
                                    ),
                                  ),
                                  _ToolBreadcrumbDropdown(
                                    activeTool: activeTool,
                                    availableTools: activeSubject!.enabledTools,
                                    onSelected: onSelectTool,
                                  ),
                                ] else if (!showModuleBreadcrumbs &&
                                    !isMobileHeader) ...[
                                  _NavTextAction(
                                    label: switch (section) {
                                      BrowserShellSection.home =>
                                        'Menú principal',
                                      BrowserShellSection.historico =>
                                        activeHistoricoTerm != null
                                            ? 'MIeL Histórico · ${activeHistoricoTerm!.displayShortLabel}'
                                            : 'MIeL Histórico',
                                      BrowserShellSection.novedades =>
                                        'Notificaciones',
                                      BrowserShellSection.ajustes =>
                                        'Menú principal',
                                      BrowserShellSection.respaldo =>
                                        activeHistoricoTerm != null
                                            ? 'Respaldo · ${activeHistoricoTerm!.displayShortLabel}'
                                            : 'Respaldo offline',
                                      BrowserShellSection.module =>
                                        'Menú principal',
                                    },
                                    onTap:
                                        (section ==
                                                    BrowserShellSection
                                                        .historico ||
                                                activeHistoricoTerm != null) &&
                                            onGoHistoricoHome != null
                                        ? onGoHistoricoHome!
                                        : onGoHome,
                                  ),
                                ],
                              ],
                            ),
                          ),

                          // Derecha: Contraste claro/oscuro (+ Usuario/Salir en móvil)
                          _NavIconAction(
                            tooltip: 'Cambiar modo claro / oscuro',
                            icon: Icons.brightness_4,
                            width: iconWidth,
                            iconSize: iconSize,
                            onTap: onToggleTheme,
                          ),

                          if (isMobileHeader) ...[
                            _NavIconAction(
                              tooltip: 'Mi perfil',
                              icon: Icons.person,
                              width: iconWidth,
                              iconSize: iconSize,
                              onTap: onOpenProfile,
                            ),
                            _NavIconAction(
                              tooltip: 'Cerrar sesión',
                              icon: Icons.logout,
                              width: iconWidth,
                              iconSize: iconSize,
                              onTap: onLogout,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (stackModuleBreadcrumbs)
                    Container(
                      height: 36,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.14),
                        border: const Border(
                          top: BorderSide(color: Colors.white12, width: 1),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: _SubjectBreadcrumbDropdown(
                              activeSubject: activeSubject!,
                              subjects: subjects,
                              height: 36,
                              onSelected: onSelectSubject,
                            ),
                          ),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: (barWidth * 0.44).clamp(108.0, 180.0),
                            ),
                            child: _ToolBreadcrumbDropdown(
                              activeTool: activeTool,
                              availableTools: activeSubject!.enabledTools,
                              height: 36,
                              onSelected: onSelectTool,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        if (session.isSyncing)
          LinearProgressIndicator(
            minHeight: 2,
            backgroundColor: palette.primary,
            valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
          ),
      ],
    );
  }
}

class _HoverableBrandButton extends StatefulWidget {
  const _HoverableBrandButton({required this.onTap, required this.size});

  final VoidCallback onTap;
  final double size;

  @override
  State<_HoverableBrandButton> createState() => _HoverableBrandButtonState();
}

class _HoverableBrandButtonState extends State<_HoverableBrandButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: _hovered ? 0.80 : 1.0,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: LibreMielMark(size: widget.size),
          ),
        ),
      ),
    );
  }
}

class _HoverableAvatarButton extends StatefulWidget {
  const _HoverableAvatarButton({
    required this.palette,
    required this.avatarUrl,
    required this.onTap,
  });

  final MielPalette palette;
  final String avatarUrl;
  final VoidCallback onTap;

  @override
  State<_HoverableAvatarButton> createState() => _HoverableAvatarButtonState();
}

class _HoverableAvatarButtonState extends State<_HoverableAvatarButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Mi perfil',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: _hovered
                    ? widget.palette.linkAccent
                    : Colors.transparent,
                width: 2,
              ),
            ),
            child: MielAvatar(
              avatarUrl: widget.avatarUrl,
              radius: 17,
              fallbackBackgroundColor: _hovered
                  ? widget.palette.primary.withValues(alpha: 0.85)
                  : widget.palette.textMuted.withValues(alpha: 0.35),
              fallbackIconColor: _hovered
                  ? Colors.white
                  : widget.palette.pageBackground,
              fallbackIconSize: 24,
            ),
          ),
        ),
      ),
    );
  }
}

class _TopLink extends StatefulWidget {
  const _TopLink({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  State<_TopLink> createState() => _TopLinkState();
}

class _TopLinkState extends State<_TopLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(
            color: _hovered
                ? palette.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: widget.color,
              decoration: _hovered
                  ? TextDecoration.underline
                  : TextDecoration.none,
              decorationColor: widget.color,
            ),
          ),
        ),
      ),
    );
  }
}

class _TopLinkDot extends StatelessWidget {
  const _TopLinkDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Text('·', style: TextStyle(color: color, fontSize: 12)),
    );
  }
}

/// Contenedor reutilizable con estado hover claro para todos los ítems de la barra verde superior.
class _HoverableGreenNavTile extends StatefulWidget {
  const _HoverableGreenNavTile({required this.child, this.onTap, this.tooltip});

  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  State<_HoverableGreenNavTile> createState() => _HoverableGreenNavTileState();
}

class _HoverableGreenNavTileState extends State<_HoverableGreenNavTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    Widget content = MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) {
        if (widget.onTap != null) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (widget.onTap != null) setState(() => _hovered = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        color: _hovered && widget.onTap != null
            ? Colors.black.withValues(alpha: 0.18)
            : Colors.transparent,
        child: widget.onTap != null
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                child: widget.child,
              )
            : widget.child,
      ),
    );

    if (widget.tooltip != null) {
      content = Tooltip(message: widget.tooltip!, child: content);
    }
    return content;
  }
}

class _NavIconAction extends StatelessWidget {
  const _NavIconAction({
    required this.tooltip,
    required this.icon,
    this.onTap,
    this.width = 40,
    this.iconSize = 21,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final double width;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return _HoverableGreenNavTile(
      tooltip: tooltip,
      onTap: onTap,
      child: SizedBox(
        height: 40,
        width: width,
        child: Icon(
          icon,
          size: iconSize,
          color: onTap != null ? Colors.white : Colors.white38,
        ),
      ),
    );
  }
}

class _NavTextAction extends StatelessWidget {
  const _NavTextAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _HoverableGreenNavTile(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

class _SubjectBreadcrumbDropdown extends StatelessWidget {
  const _SubjectBreadcrumbDropdown({
    required this.activeSubject,
    required this.subjects,
    required this.onSelected,
    this.maxWidth,
    this.height = 40,
  });

  final Subject activeSubject;
  final List<Subject> subjects;
  final double? maxWidth;
  final double height;
  final ValueChanged<Subject> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final activeList = subjects.where((s) => !s.isEffectivelyHidden).toList();
    final itemsList = activeList.isNotEmpty ? activeList : subjects;

    Widget trigger = SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                activeSubject.breadcrumbLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.left,
                style: const TextStyle(color: Colors.white, fontSize: 13.5),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.arrow_drop_down, size: 20, color: Colors.white),
          ],
        ),
      ),
    );

    if (maxWidth != null) {
      trigger = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth!),
        child: trigger,
      );
    }

    return _HoverableGreenNavTile(
      child: PopupMenuButton<String>(
        tooltip: 'Cambiar de materia',
        color: palette.dropdownBackground,
        offset: Offset(0, height),
        onSelected: (id) {
          final found = itemsList.where((s) => s.idComision == id).firstOrNull;
          if (found != null) onSelected(found);
        },
        itemBuilder: (_) => [
          for (final s in itemsList)
            PopupMenuItem<String>(
              value: s.idComision,
              child: Text(
                s.breadcrumbLabel,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: s.idComision == activeSubject.idComision
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: palette.textPrimary,
                ),
              ),
            ),
        ],
        child: trigger,
      ),
    );
  }
}

class _ToolBreadcrumbDropdown extends StatelessWidget {
  const _ToolBreadcrumbDropdown({
    required this.activeTool,
    required this.availableTools,
    required this.onSelected,
    this.height = 40,
  });

  final MielToolKind activeTool;
  final List<MielToolKind> availableTools;
  final double height;
  final ValueChanged<MielToolKind> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final options = availableTools.isNotEmpty ? availableTools : [activeTool];

    return _HoverableGreenNavTile(
      child: PopupMenuButton<MielToolKind>(
        tooltip: 'Cambiar de herramienta',
        color: palette.dropdownBackground,
        offset: Offset(0, height),
        onSelected: onSelected,
        itemBuilder: (_) => [
          for (final t in options)
            PopupMenuItem<MielToolKind>(
              value: t,
              child: Row(
                children: [
                  Icon(t.icon, size: 18, color: palette.textSecondary),
                  const SizedBox(width: 8),
                  Text(
                    t.fullLabel,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: t == activeTool
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: palette.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
        ],
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  activeTool.fullLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                ),
              ),
              const SizedBox(width: 2),
              const Icon(Icons.arrow_drop_down, size: 20, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

/// Menú lateral `#menu-lateral` fiel a MIeL (`230px`, fondo `#F3F9F6` / `#262626`).
class _MielSidebar extends ConsumerWidget {
  const _MielSidebar({
    required this.section,
    required this.activeSubject,
    required this.activeTool,
    required this.activeModuleSectionIndex,
    required this.activeForoTopicId,
    required this.activeHistoricoTerm,
    required this.unreadAlertsCount,
    required this.openWebUrl,
    required this.onSelectNovedades,
    required this.onSelectAjustes,
    required this.onOpenHistoricoSelector,
    required this.onSelectModuleSection,
    required this.onSelectForoTopic,
    required this.onOpenBulkDownload,
    required this.onOpenExternal,
  });

  final BrowserShellSection section;
  final Subject? activeSubject;
  final MielToolKind activeTool;
  final int activeModuleSectionIndex;
  final String? activeForoTopicId;
  final MielHistoricalTerm? activeHistoricoTerm;
  final int unreadAlertsCount;
  final String openWebUrl;
  final VoidCallback onSelectNovedades;
  final VoidCallback onSelectAjustes;
  final VoidCallback onOpenHistoricoSelector;
  final VoidCallback onOpenBulkDownload;
  final ValueChanged<int> onSelectModuleSection;
  final ValueChanged<String?> onSelectForoTopic;
  final ValueChanged<String> onOpenExternal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = MielPalette.of(context);
    final isHistorical = activeHistoricoTerm != null;
    final isInModule =
        section == BrowserShellSection.module && activeSubject != null;

    final moduleItems = isInModule ? mielSectionsForTool(activeTool) : const [];

    // En Foros, listar los temas abiertos de la materia (en vivo; desde caché SQLite solo en MIeL actual)
    final liveForoTopics = isInModule && activeTool == MielToolKind.foro
        ? (ref.watch(foroTemasProvider(activeSubject!.idComision)).value ??
              const <ForumTopicSummary>[])
        : const <ForumTopicSummary>[];
    final cachedForoTopics =
        (!isHistorical &&
            isInModule &&
            activeTool == MielToolKind.foro &&
            liveForoTopics.isEmpty)
        ? (ref
                  .watch(
                    subjectSnapshotsProvider((
                      idComision: activeSubject!.idComision,
                      module: 'foro_temas',
                    )),
                  )
                  .value ??
              const <SnapshotEntry>[])
        : const <SnapshotEntry>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 14),
            children: [
              if (isInModule) ...[
                _SidebarHeading(title: activeTool.fullLabel, palette: palette),
                const SizedBox(height: 6),
                for (var i = 0; i < moduleItems.length; i++)
                  if (!isHistorical ||
                      !(activeTool == MielToolKind.mensajeria &&
                          (moduleItems[i].id == 'nuevo' ||
                              moduleItems[i].id == 'borradores')))
                    _SidebarItem(
                      icon: moduleItems[i].icon,
                      label: moduleItems[i].label,
                      selected:
                          i == activeModuleSectionIndex &&
                          activeForoTopicId == null,
                      onTap: () => onSelectModuleSection(i),
                    ),
                if (liveForoTopics.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final topic in liveForoTopics)
                    _SidebarItem(
                      icon: Icons.message,
                      label: topic.title,
                      selected: activeForoTopicId == topic.idTema,
                      onTap: () => onSelectForoTopic(topic.idTema),
                    ),
                ] else if (cachedForoTopics.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final topic in cachedForoTopics.take(15))
                    _SidebarItem(
                      icon: Icons.message,
                      label: topic.summary.isNotEmpty
                          ? topic.summary
                          : 'Tema #${topic.itemId}',
                      selected: activeForoTopicId == topic.itemId,
                      onTap: () => onSelectForoTopic(topic.itemId),
                    ),
                ],
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Divider(color: palette.divider, height: 1),
                ),
                const SizedBox(height: 14),
              ],
              _SidebarHeading(title: 'Funcionalidades', palette: palette),
              const SizedBox(height: 6),
              _SidebarItem(
                icon: Icons.tune,
                label: 'Ajustes',
                selected: section == BrowserShellSection.ajustes,
                onTap: onSelectAjustes,
              ),
              _SidebarItem(
                icon: Icons.notifications_active,
                label: 'Notificaciones',
                selected: section == BrowserShellSection.novedades,
                badgeCount: unreadAlertsCount,
                onTap: onSelectNovedades,
              ),
              _SidebarItem(
                icon: Icons.download_for_offline_outlined,
                label: 'Respaldo offline',
                selected: section == BrowserShellSection.respaldo,
                onTap: onOpenBulkDownload,
              ),
              _SidebarItem(
                icon: Icons.history_edu_outlined,
                label: 'MIeL Histórico',
                selected:
                    section == BrowserShellSection.historico ||
                    (isHistorical && section == BrowserShellSection.module),
                onTap: onOpenHistoricoSelector,
              ),
            ],
          ),
        ),
        Divider(color: palette.divider, height: 1),
        _SidebarFooterLinks(
          openWebUrl: openWebUrl,
          onOpenExternal: onOpenExternal,
        ),
      ],
    );
  }
}

const String _kLibreMielRepoUrl = 'https://github.com/Tiago-Pujia/LibreMIeL';
const String _kLibreMielWebsiteUrl = 'https://tiago-pujia.github.io/LibreMIeL/';
const String _kLibreMielReportIssuesUrl = 'https://wa.me/5491135201875';

class _SidebarFooterLinks extends StatelessWidget {
  const _SidebarFooterLinks({
    required this.openWebUrl,
    required this.onOpenExternal,
  });

  final String openWebUrl;
  final ValueChanged<String> onOpenExternal;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SidebarItem(
            icon: Icons.open_in_new,
            label: 'Abrir MIeL web',
            selected: false,
            onTap: () => onOpenExternal(
              openWebUrl.isNotEmpty
                  ? openWebUrl
                  : '$kMielBaseUrl/principal/interno/',
            ),
          ),
          _SidebarItem(
            icon: Icons.language,
            label: 'Sitio web',
            selected: false,
            onTap: () => onOpenExternal(_kLibreMielWebsiteUrl),
          ),
          _SidebarItem(
            icon: Icons.code,
            label: 'Repositorio GitHub',
            selected: false,
            onTap: () => onOpenExternal(_kLibreMielRepoUrl),
          ),
          _SidebarItem(
            icon: Icons.bug_report_outlined,
            label: 'Reportar Bug',
            selected: false,
            onTap: () => onOpenExternal(_kLibreMielReportIssuesUrl),
          ),
        ],
      ),
    );
  }
}

class _SidebarHeading extends StatelessWidget {
  const _SidebarHeading({required this.title, required this.palette});

  final String title;
  final MielPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w300,
          height: 1.25,
          color: palette.textPrimary,
        ),
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MielPalette.of(context);
    final bg = widget.selected
        ? palette.sidebarSelected
        : _hovered
        ? palette.sidebarHover
        : Colors.transparent;
    final iconColor = (widget.selected || _hovered)
        ? palette.sidebarIconActive
        : palette.sidebarIcon;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: widget.onTap,
          onHover: (hovered) {
            if (_hovered != hovered) {
              setState(() => _hovered = hovered);
            }
          },
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(4),
          hoverColor: palette.sidebarHover,
          splashColor: palette.sidebarSelected.withValues(alpha: 0.35),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Icon(widget.icon, size: 19, color: iconColor),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: widget.selected
                          ? FontWeight.w500
                          : FontWeight.w400,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                if (widget.badgeCount > 0) ...[
                  const SizedBox(width: 6),
                  MielRedBadge(
                    count: widget.badgeCount,
                    backgroundColor: palette.badgeRed,
                    compact: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
