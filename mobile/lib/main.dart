import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_config.dart';
import 'core/app_constants.dart';
import 'core/error_log_service.dart';
import 'data/repositories/app_state.dart';
import 'data/repositories/shop_repository.dart';
import 'data/services/local_db.dart';
import 'ui/core/app_drawer.dart';
import 'ui/core/app_theme.dart';
import 'ui/features/audit/stock_audit_screen.dart';
import 'ui/features/auth/login_screen.dart';
import 'ui/features/customers/customers_screen.dart';
import 'ui/features/home/home_screen.dart';
import 'ui/features/items/items_screen.dart';
import 'ui/features/orders/orders_history_screen.dart';
import 'ui/features/purchases/purchases_screen.dart';
import 'ui/features/reports/reports_screen.dart';
import 'ui/features/sale/counter_sale_screen.dart';
import 'ui/features/shops/shops_screen.dart';
import 'ui/features/sync/sync_settings_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ErrorLogService.instance.init();

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    unawaited(
      ErrorLogService.instance.record(
        'FlutterError',
        details.exceptionAsString(),
        details.stack,
      ),
    );
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    unawaited(ErrorLogService.instance.record('UncaughtError', error, stack));
    return false;
  };

  if (AppConfig.isSupabaseConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabasePublishableKey,
    );
  }

  final repository = ShopRepository(localDb: LocalDb.instance);
  final appState = AppState(repository: repository);
  await appState.init();

  runApp(IoManagerApp(appState: appState));
}

class IoManagerApp extends StatelessWidget {
  const IoManagerApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'IO Manager',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          if (!appState.initialized) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (!appState.isAuthenticated) {
            return LoginScreen(appState: appState);
          }
          return MainShell(appState: appState);
        },
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.appState});

  final AppState appState;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  AppSection _section = AppSection.home;

  void _navigate(AppSection section) {
    if (widget.appState.activeShop == null && section.requiresShop) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.createShopFirstHint)),
      );
      return;
    }
    setState(() => _section = section);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.appState;
    final shop = state.activeShop;
    final effectiveSection =
        (shop == null && _section.requiresShop) ? AppSection.home : _section;

    // Key screens only by shop ID so shop switching fully resets state,
    // while data-revision updates trigger didUpdateWidget without unmounting
    // active Scaffolds/dialogs/TextFields mid-frame.
    final shopKey = shop?.id ?? 'none';

    Widget body;
    switch (effectiveSection) {
      case AppSection.home:
        body = HomeScreen(
          key: ValueKey('home_$shopKey'),
          appState: state,
          onNavigate: _navigate,
        );
      case AppSection.sale:
        body = CounterSaleScreen(
          key: ValueKey('sale_$shopKey'),
          appState: state,
        );
      case AppSection.items:
        body = ItemsScreen(
          key: ValueKey('items_$shopKey'),
          appState: state,
        );
      case AppSection.orders:
        body = OrdersHistoryScreen(
          key: ValueKey('orders_$shopKey'),
          appState: state,
        );
      case AppSection.purchases:
        body = PurchasesScreen(
          key: ValueKey('purchases_$shopKey'),
          appState: state,
        );
      case AppSection.audit:
        body = StockAuditScreen(
          key: ValueKey('audit_$shopKey'),
          appState: state,
        );
      case AppSection.customers:
        body = CustomersScreen(
          key: ValueKey('customers_$shopKey'),
          appState: state,
        );
      case AppSection.reports:
        body = ReportsScreen(
          key: ValueKey('reports_$shopKey'),
          appState: state,
        );
      case AppSection.shops:
        body = ShopsScreen(
          key: ValueKey('shops_$shopKey'),
          appState: state,
        );
      case AppSection.sync:
        body = SyncSettingsScreen(
          key: ValueKey('sync_$shopKey'),
          appState: state,
        );
    }

    final showSyncIcon =
        !state.isDemoMode && (!state.isOnline || state.lastSyncFailed);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              effectiveSection.label,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            if (shop != null)
              Text(
                shop.name,
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
          ],
        ),
        actions: [
          if (effectiveSection != AppSection.home)
            IconButton(
              tooltip: 'Home',
              onPressed: () => _navigate(AppSection.home),
              icon: const Icon(Icons.home_outlined),
            ),
          if (showSyncIcon)
            IconButton(
              tooltip: state.lastSyncFailed
                  ? 'Sync failed — tap to retry'
                  : 'Offline — tap to retry sync',
              onPressed: state.isSyncing ? null : () => state.syncNow(),
              icon: state.isSyncing
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Badge(
                      isLabelVisible: state.pendingSyncCount > 0,
                      label: Text('${state.pendingSyncCount}'),
                      child: Icon(
                        state.lastSyncFailed ? Icons.sync_problem : Icons.sync,
                      ),
                    ),
            ),
        ],
      ),
      drawer: AppDrawer(
        appState: state,
        current: effectiveSection,
        onSelect: _navigate,
      ),
      body: body,
    );
  }
}
