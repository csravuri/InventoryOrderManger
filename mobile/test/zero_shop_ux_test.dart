import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/core/app_constants.dart';
import 'package:iomanager/data/repositories/app_state.dart';
import 'package:iomanager/data/repositories/shop_repository.dart';
import 'package:iomanager/data/services/local_db.dart';
import 'package:iomanager/ui/core/app_drawer.dart';
import 'package:iomanager/ui/features/home/home_screen.dart';
import 'package:iomanager/ui/features/shops/shops_screen.dart';
import 'package:iomanager/ui/features/sync/sync_settings_screen.dart';

AppState _makeEmptyOnlineState() {
  final state = AppState(repository: ShopRepository(localDb: LocalDb.instance));
  state.isAuthenticated = true;
  state.isOnline = true;
  return state;
}

void main() {
  testWidgets('HomeScreen with no shops shows onboarding and Create First Shop', (tester) async {
    final state = _makeEmptyOnlineState();
    AppSection? navigatedTo;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            appState: state,
            onNavigate: (s) => navigatedTo = s,
          ),
        ),
      ),
    );

    expect(find.text('Welcome to IO Manager'), findsOneWidget);
    expect(find.text(AppStrings.appTagline), findsOneWidget);
    expect(find.text('Create First Shop'), findsOneWidget);

    await tester.tap(find.text('Create First Shop'));
    expect(navigatedTo, AppSection.shops);
  });

  testWidgets('ShopsScreen with no shops explains to create a shop instead of offline message', (tester) async {
    final state = _makeEmptyOnlineState();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShopsScreen(appState: state),
        ),
      ),
    );

    expect(
      find.text('No shops yet. Tap "New Shop" to create your first shop.'),
      findsOneWidget,
    );
    expect(
      find.text('Create or select a shop to view and manage members.'),
      findsOneWidget,
    );
    expect(
      find.text('Connect online to view shop members.'),
      findsNothing,
    );
  });

  testWidgets('AppDrawer allows Home/Shops/Sync and locks shop-only sections when no shops exist', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = _makeEmptyOnlineState();
    final selected = <AppSection>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppDrawer(
            appState: state,
            current: AppSection.shops,
            onSelect: selected.add,
          ),
        ),
      ),
    );

    expect(find.text(AppStrings.createShopFirstHint), findsOneWidget);

    final homeTile = tester.widget<ListTile>(find.widgetWithText(ListTile, 'Home'));
    final shopsTile = tester.widget<ListTile>(find.widgetWithText(ListTile, 'Shops & Users'));
    final syncTile = tester.widget<ListTile>(find.widgetWithText(ListTile, 'Sync & Settings'));
    final saleTile = tester.widget<ListTile>(find.widgetWithText(ListTile, 'Counter Sale'));

    expect(homeTile.enabled, isTrue);
    expect(shopsTile.enabled, isTrue);
    expect(syncTile.enabled, isTrue);
    expect(saleTile.enabled, isFalse);

    await tester.tap(find.text('Home'));
    expect(selected, [AppSection.home]);
  });

  testWidgets('SyncSettingsScreen hides diagnostics until expanded in debug mode', (tester) async {
    final state = _makeEmptyOnlineState();
    state.userPhone = '+91 98765 43210';
    state.deviceId = 'dev-123';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SyncSettingsScreen(appState: state),
        ),
      ),
    );

    expect(find.text('Account: +91 98765 43210'), findsOneWidget);
    expect(find.text('Shop: None yet'), findsOneWidget);
    expect(find.text('Check for Shops'), findsOneWidget);
    expect(
      find.text('Create or select a shop to view its sync queue.'),
      findsOneWidget,
    );
    expect(find.text('Queue is empty.'), findsNothing);

    // Technical details are collapsed inside the debug-only Troubleshooting card.
    expect(find.text('Device ID: dev-123'), findsNothing);
    expect(find.text('Troubleshooting (Debug)'), findsOneWidget);

    await tester.tap(find.text('Troubleshooting (Debug)'));
    await tester.pumpAndSettle();

    expect(find.text('Device ID: dev-123'), findsOneWidget);
    expect(find.text('Copy Details'), findsOneWidget);
  });
}
