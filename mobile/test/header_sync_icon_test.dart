import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iomanager/data/repositories/app_state.dart';
import 'package:iomanager/data/repositories/shop_repository.dart';
import 'package:iomanager/data/services/local_db.dart';
import 'package:iomanager/main.dart';

AppState _makeState({
  required bool isOnline,
  bool lastSyncFailed = false,
  bool isDemoMode = false,
}) {
  final state = AppState(repository: ShopRepository(localDb: LocalDb.instance));
  state.initialized = true;
  state.isAuthenticated = true;
  state.isOnline = isOnline;
  state.lastSyncFailed = lastSyncFailed;
  state.isDemoMode = isDemoMode;
  return state;
}

void main() {
  testWidgets('hides header sync icon when online and last sync succeeded', (tester) async {
    final state = _makeState(isOnline: true, lastSyncFailed: false);
    await tester.pumpWidget(MaterialApp(home: MainShell(appState: state)));

    expect(find.byIcon(Icons.sync), findsNothing);
    expect(find.byIcon(Icons.sync_problem), findsNothing);
  });

  testWidgets('shows header sync icon when offline', (tester) async {
    final state = _makeState(isOnline: false, lastSyncFailed: false);
    await tester.pumpWidget(MaterialApp(home: MainShell(appState: state)));

    expect(find.byIcon(Icons.sync), findsOneWidget);
    expect(find.byIcon(Icons.sync_problem), findsNothing);
  });

  testWidgets('shows sync_problem icon in header when online after sync failed', (tester) async {
    final state = _makeState(isOnline: true, lastSyncFailed: true);
    await tester.pumpWidget(MaterialApp(home: MainShell(appState: state)));

    expect(find.byIcon(Icons.sync_problem), findsOneWidget);
  });

  testWidgets('hides header sync icon in demo mode even when offline', (tester) async {
    final state = _makeState(isOnline: false, isDemoMode: true);
    await tester.pumpWidget(MaterialApp(home: MainShell(appState: state)));

    expect(find.byIcon(Icons.sync), findsNothing);
    expect(find.byIcon(Icons.sync_problem), findsNothing);
  });
}
