import 'features/gift_cards/gift_cards_screen.dart';
import 'shared/widgets/store_review_observer.dart';
import 'data/services/watch_service.dart';
import 'data/services/gift_store_reminder_service.dart';
import 'package:quick_actions/quick_actions.dart';
import 'features/cards/card_view_screen.dart';
import 'features/gift_cards/gift_card_view_screen.dart';
import 'features/qr_codes/qr_codes_screen.dart';
import 'data/services/support_mode_service.dart';
import 'data/services/terms_service.dart';
import 'data/services/app_menu_service.dart';
import 'data/services/managed_content_service.dart';
import 'features/support/support_thread_screen.dart';
import 'data/services/support_service.dart';
import 'package:paskluis_v1/l10n/l10n.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'firebase_options.dart';
import 'data/services/locale_service.dart';
import 'data/services/tutorial_preferences.dart';
import 'l10n/generated/app_localizations.dart';
import 'features/home/home_screen.dart';
import 'features/tutorial/tutorial_screen.dart';
import 'features/shared_import/shared_import_screen.dart';
import 'core/theme/app_theme.dart';
import 'data/services/storage_service.dart';
import 'data/services/shared_import_service.dart';
import 'data/services/backup_service.dart';
import 'data/services/settings_service.dart';
import 'data/services/supabase_service.dart';
import 'data/services/notification_service.dart';
import 'data/services/card_share_service.dart';
import 'data/services/account_service.dart';
import 'data/services/purchase_service.dart';
import 'data/services/device_session_service.dart';
import 'data/services/push_notification_service.dart';
import 'features/security/app_lock_gate.dart';
import 'features/account/account_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PasKluisBootstrap());
}

class PasKluisBootstrap extends StatefulWidget {
  const PasKluisBootstrap({super.key});

  @override
  State<PasKluisBootstrap> createState() => _PasKluisBootstrapState();
}

class _PasKluisBootstrapState extends State<PasKluisBootstrap>
    with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final _reviewObserver = StoreReviewObserver(
    canPresent: () => _vaultReady && !PurchaseService.busy && !_openingPasswordRecovery,
  );
  late Future<void> _initialization;
  bool _syncingSharedCards = false;
  bool _checkingDeviceSession = false;
  Timer? _deviceSessionTimer;
  StreamSubscription<AuthState>? _authSubscription;
  bool _openingPasswordRecovery = false;
  bool _vaultReady = false;
  bool _tutorialPending = false;
  bool _finishingTutorial = false;
  bool _addFirstLoyaltyCard = false;
  bool _checkingImports = false;
  bool _checkImportsAgain = false;
  bool _backgroundStarted = false;
  bool _notificationsReady = false;
  bool _pushReady = false;
  bool _registeringPushToken = false;
  Future<void>? _notificationInitialization;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reviewObserver.start();
    _initialization = _initialize();
    LocaleService.locale.addListener(_languageChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reviewObserver.dispose();
    LocaleService.locale.removeListener(_languageChanged);
    GiftStoreReminderService.instance.dispose();
    _deviceSessionTimer?.cancel();
    _authSubscription?.cancel();
    NotificationService.onOpen = null;
    SharedImportService.channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_backgroundStarted) return;
    BackupService.setForeground(state == AppLifecycleState.resumed);
    SupportModeService.setForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) {
      WatchService.instance.schedule();
      unawaited(WatchService.instance.refresh());
      unawaited(_refreshOnline());
      _checkSharedImports();
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) => LocaleService.refreshSystemLocale();

  void _languageChanged() {
    if (mounted) setState(() {});
    GiftStoreReminderService.instance.refresh();
    if (_vaultReady) unawaited(_syncLanguage());
  }

  Future<void> _syncLanguage() async {
    try {
      await AccountService.syncLanguage();
      await PushNotificationService.syncLanguage();
      await _syncGiftNotifications();
    } catch (_) {
      // Device preference remains available offline; retry on app resume/sign-in.
    }
  }

  Future<void> _syncGiftNotifications() async {
    if (!_notificationsReady) return;
    for (final card in StorageService.cardsBox.values.whereType<Map>()) {
      await NotificationService.syncGiftCard(card);
    }
  }

  Future<void> _checkDeviceSession() async {
    if (_checkingDeviceSession || AccountService.isSigningOut || DeviceSessionService.awaitingClaim ||
        AccountService.currentUser == null) {
      return;
    }
    _checkingDeviceSession = true;
    try {
      final isCurrent = await DeviceSessionService.ensureCurrentSession();
      if (!isCurrent && AccountService.currentUser != null) {
        final notice =
            L10n.current.someoneSignedInToYourAccountOn;
        DeviceSessionService.sessionNotice.value = notice;
        await AccountService.signOut(releaseDevice: false);
        _showDeviceLogoutNotice(notice);
      }
    } catch (_) {
      // A temporary connection problem must not lock the local vault.
    } finally {
      _checkingDeviceSession = false;
    }
  }

  void _showDeviceLogoutNotice(String notice) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _navigatorKey.currentContext;
      if (!mounted || context == null) return;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.devices_rounded, size: 44),
          title:  Text(L10n.current.youHaveBeenSignedOut733),
          content: Text(notice),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child:  Text(L10n.current.gotIt),
            ),
          ],
        ),
      );
    });
  }

  Future<void> _syncSharedCards() async {
    if (_syncingSharedCards) return;
    _syncingSharedCards = true;
    try {
      await CardShareService.syncAllToLocal();
    } catch (_) {
      // The local vault remains available while the account is offline.
    } finally {
      _syncingSharedCards = false;
    }
  }

  Future<void> _registerPushToken() async {
    if (!_pushReady || _registeringPushToken || !mounted) return;
    _registeringPushToken = true;
    try {
      await PushNotificationService.registerForCurrentUser();
    } catch (_) {
      // Push is optional; cards remain available when messaging is offline.
    } finally {
      _registeringPushToken = false;
    }
  }

  Future<void> _initialize() async {
    await StorageService.init();
    final hasSavedCards = StorageService.cardsBox.isNotEmpty;
    _tutorialPending = await TutorialPreferences.isPending(
      hasSavedCards: hasSavedCards,
    );
    await LocaleService.init(hasSavedCards: hasSavedCards);
    if (_tutorialPending) await TutorialPreferences.setPending(true);
    await SettingsService.init();
    await AppMenuService.init();
    await ManagedContentService.init();
    // Restore the locally persisted account before checking ownership of cards.
    // Supabase refreshes an expired session in the background.
    await SupabaseService.init();
    await TermsService.init();
    await StorageService.reconcileAccount(AccountService.currentUser?.id);
    await BackupService.init();
    await SupportModeService.init();
    if (!mounted) return;
    _authSubscription ??= AccountService.authChanges?.listen((state) async {
      if(AccountService.isSigningOut && state.session != null) return;
      if(state.event == AuthChangeEvent.passwordRecovery) DeviceSessionService.awaitingClaim = true;
      final accountId = state.session?.user.id;
      final previousId = StorageService.accountId;
      final changed = previousId != null && previousId != accountId;
      await StorageService.reconcileAccount(accountId);
      BackupService.accountChanged();
      TermsService.accountChanged();
      if (changed && mounted) {
        _navigatorKey.currentState?.popUntil((route) => route.isFirst);
      }
      if (state.event == AuthChangeEvent.passwordRecovery) {
        _openPasswordRecovery();
      }
      if (state.event == AuthChangeEvent.signedIn ||
          state.event == AuthChangeEvent.tokenRefreshed) {
        if (!DeviceSessionService.awaitingClaim) unawaited(_refreshOnline());
      }
    });
    _vaultReady = true;
    // Render the vault (behind AppLockGate) before starting optional plugins.
    // This is also scheduled after a successful retry of local initialization.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startBackgroundServices();
    });
  }

  Future<void> _finishTutorial(bool addCard) async {
    if (!_tutorialPending || _finishingTutorial) return;
    _finishingTutorial = true;
    await TutorialPreferences.setPending(false);
    if (!mounted) return;
    setState(() {
      _tutorialPending = false;
      _addFirstLoyaltyCard = addCard;
    });
  }

  void _startBackgroundServices() {
    if (_backgroundStarted) return;
    _backgroundStarted = true;
    SharedImportService.channel.setMethodCallHandler((call) async {
      if (call.method == 'available') _checkSharedImports();
    });
    _checkSharedImports();
    NotificationService.onOpen = _openNotification;
    _notificationInitialization = _initializeNotifications();
    unawaited(_initializePushNotifications());
    unawaited(_runOptional(WatchService.instance.init));
    unawaited(_runOptional(PurchaseService.init));
    // Remove shortcuts left by the withdrawn 1.6.0 test build after opening.
    unawaited(_runOptional(const QuickActions().clearShortcutItems));
    _deviceSessionTimer ??= Timer.periodic(
      const Duration(seconds: 30), (_) {
        _checkDeviceSession();
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) unawaited(_syncSharedCards());
      },
    );
    // Opening an offline vault must not wait for remote APIs.
    unawaited(_refreshOnline());
  }

  void _checkSharedImports() {
    if (!mounted || !_vaultReady) return;
    _checkImportsAgain = true;
    if (!_checkingImports) unawaited(_drainSharedImports());
  }

  Future<void> _drainSharedImports() async {
    _checkingImports = true;
    try {
      while (mounted && _checkImportsAgain) {
        _checkImportsAgain = false;
        final drafts = await SharedImportService.pending();
        for (final draft in drafts) {
          final navigator = _navigatorKey.currentState;
          if (!mounted || navigator == null) return;
          if (SharedImportService.contains(draft.id)) {
            await StorageService.cardsBox.flush();
          } else {
            if (!draft.approved) {
              await navigator.push<void>(
                MaterialPageRoute(
                  builder: (_) => SharedImportScreen(draft: draft),
                ),
              );
            } else if (draft.gift && draft.codes.isNotEmpty) {
              await addSharedGiftCard(
                navigator.context,
                id: draft.id,
                name: draft.name,
                code: draft.codes.first,
              );
            } else if (draft.codes.isNotEmpty) {
              await SharedImportService.save(
                id: draft.id,
                name: draft.name,
                date: draft.date,
                codes: draft.codes,
              );
            }
          }
          if (!mounted) return;
          await SharedImportService.remove(draft.id);
        }
      }
    } catch (_) {
      // The pending file stays available after an interrupted read or save.
    } finally {
      _checkingImports = false;
    }
  }

  Future<void> _runOptional(FutureOr<void> Function() task) async {
    try {
      await task();
    } catch (_) {
      // Optional integrations must never turn a usable vault into a startup error.
    }
  }

  Future<void> _initializeNotifications() async {
    await _runOptional(() async {
      await NotificationService.init();
      if (!mounted) return;
      _notificationsReady = true;
      final payload = NotificationService.initialPayload;
      NotificationService.initialPayload = null;
      GiftStoreReminderService.instance.start();
      if (payload != null) {
        unawaited(_runOptional(() => _openNotification(payload)));
      }
      await _syncGiftNotifications();
    });
  }

  Future<void> _initializePushNotifications() async {
    await _runOptional(() async {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      await _notificationInitialization;
      if (!mounted) return;
      await PushNotificationService.init(
        onSharedCardChanged: _syncSharedCards,
        onSupportOpened: _openSupportThread,
      );
      if (!mounted) return;
      _pushReady = true;
      unawaited(_refreshOnline());
    });
  }

  bool _refreshingOnline = false;
  Future<void> _refreshOnline() async {
    if (!_backgroundStarted || _refreshingOnline) return;
    _refreshingOnline = true;
    unawaited(AppMenuService.refresh());
    unawaited(ManagedContentService.refresh());
    try {
      await _checkDeviceSession();
      unawaited(_registerPushToken());
      await TermsService.sync();
      await SettingsService.refreshRemoteConfig();
      await _syncLanguage();
      await _syncSharedCards();
      await BackupService.refresh();
    } catch (_) {
      // A retry follows on resume; local cards remain usable.
    } finally {
      _refreshingOnline = false;
    }
  }

  Future<void> _openSupportThread(String id) async {
    if(id.isEmpty)return;
    try {
      final conversation = await SupportService.loadConversation(id);
      final thread = conversation.thread;
      if(!mounted)return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted) _navigatorKey.currentState?.push(MaterialPageRoute<void>(builder:(_)=>SupportThreadScreen(thread:thread)));
      });
    } catch (_) {
      if (!mounted) return;
      final context = _navigatorKey.currentContext;
      if (context != null && context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(L10n.current.supportMessagesLoadFailed)));
      }
    }
  }

  Future<void> _openNotification(String payload) async {
    await _initialization;
    if (!mounted) return;
    if (payload == 'gift_store') {
      _navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => const GiftCardsScreen()));
      return;
    }
    if (payload.startsWith('support_reply:')) {
      await _openSupportThread(payload.substring(14));
      return;
    }
    final shared = payload.startsWith('shared_card:');
    if (!shared && !payload.startsWith('gift_card:')) return;
    final id = payload.substring(payload.indexOf(':') + 1);
    if (id.isEmpty) return;
    Iterable<Map> findMatches() => StorageService.cardsBox.values.whereType<Map>().where((card) =>
        card[shared ? 'shareMembershipId' : 'id']?.toString() == id &&
        card['isArchived'] != true && card['isArchived'] != 'true');
    if (shared) {
      if (findMatches().isEmpty) {
        // Only a card that has not arrived on this device needs a download.
        await _syncSharedCards();
      } else {
        unawaited(_syncSharedCards());
      }
    }
    if (!mounted) return;
    final matches = findMatches();
    if (matches.isEmpty) return;
    final card = Map<String, dynamic>.from(matches.first);
    final Widget screen = switch(card['type']) {
      'Cadeaukaart' => GiftCardViewScreen(items:[card],initialIndex:0),
      'QR-code' || 'QR-set' => QrCodeViewScreen(items:[card],initialIndex:0),
      _ => CardViewScreen(items:[card],initialIndex:0),
    };
    _navigatorKey.currentState?.push(MaterialPageRoute(builder:(_)=>screen));
  }

  void _openPasswordRecovery() {
    if (_openingPasswordRecovery) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final navigator = _navigatorKey.currentState;
      if (!mounted || navigator == null || _openingPasswordRecovery) return;
      _openingPasswordRecovery = true;
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const AccountScreen(startPasswordRecovery: true),
        ),
      );
      _openingPasswordRecovery = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: SettingsService.extraClearNotifier,
      builder: (context, extraClear, _) => MaterialApp(
        navigatorKey: _navigatorKey,
        navigatorObservers: [_reviewObserver],
        title: 'PasKluis',
        debugShowCheckedModeBanner: false,
        locale: LocaleService.locale.value,
        supportedLocales: LocaleService.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme.copyWith(
          dividerTheme: extraClear
              ? const DividerThemeData(color: Color(0xFF303036), thickness: 1)
              : null,
        ),
        builder: (context, child) {
          Widget protectedChild = FutureBuilder<void>(
            future: _initialization,
            builder: (context, snapshot) => snapshot.connectionState == ConnectionState.done && !snapshot.hasError
                ? AppLockGate(child: child ?? const SizedBox())
                : child ?? const SizedBox(),
          );
          protectedChild = Listener(
            onPointerDown: (_) => _reviewObserver.cancelPending(),
            onPointerSignal: (_) => _reviewObserver.cancelPending(),
            child: protectedChild,
          );
          if (!extraClear || child == null) return protectedChild;
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              textScaler: media.textScaler.clamp(minScaleFactor: 1.18),
              highContrast: true,
            ),
            child: protectedChild,
          );
        },
        home: FutureBuilder<void>(
        future: _initialization,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError) {
            return _StartupError(
              onRetry: () => setState(() => _initialization = _initialize()),
            );
          }
          if (_tutorialPending) {
            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) unawaited(_finishTutorial(false));
              },
              child: TutorialScreen(onExit: _finishTutorial),
            );
          }
          return HomeScreen(addFirstLoyaltyCard: _addFirstLoyaltyCard);
        },
        ),
      ),
    );
  }
}

class _StartupError extends StatelessWidget {
  final VoidCallback onRetry;

  const _StartupError({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_reset_rounded, size: 64),
                const SizedBox(height: 18),
                 Text(
                  L10n.current.paskluisCouldNotOpenYourSecureStorage,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                 Text(
                  L10n.current.yourDataHasNotBeenDeletedTry,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: onRetry,
                  child:  Text(L10n.current.tryAgain),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
