// Proactive update reminders across the shell, home desk, and profile row.
//
// `settings_update_test.dart` covers the settings row and the update sheet
// itself. This file pins the visibility surfaces that alert a user without
// forcing them to scroll to the bottom of Settings:
//
//   · the Home inline banner (shows release notes, opens the sheet, honours
//     "Not now" for optional builds and hides it for required builds),
//   · the shell navigation dot on Profile (desktop sidebar and phone tab bar),
//   · automatic opening of the update sheet for a required release,
//   · the Profile About-row badge that opens the sheet in one tap.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lexumo/app/scope.dart';
import 'package:lexumo/app/update_scope.dart';
import 'package:lexumo/data/repositories/store.dart';
import 'package:lexumo/data/repositories/update_service.dart';
import 'package:lexumo/data/services/app_installer.dart';
import 'package:lexumo/data/services/snapshot_store.dart';
import 'package:lexumo/data/services/tts.dart';
import 'package:lexumo/domain/models/seed.dart';
import 'package:lexumo/ui/core/i18n/i18n.dart';
import 'package:lexumo/ui/core/theme.dart';
import 'package:lexumo/ui/core/tokens.dart';
import 'package:lexumo/ui/features/home/views/home_page.dart';
import 'package:lexumo/ui/features/profile/views/profile_page.dart';
import 'package:lexumo/ui/features/shell/views/app_shell.dart';

import 'support/fake_tts.dart';

const String _kSha =
    '1e10ba560383b17472b4cf72fef8f9e76c66815a3e6ae8c5a9b0c5e696b0bdf8';

class _FakeNet implements UpdateNetwork {
  _FakeNet(this.manifest);

  String manifest;

  @override
  Future<String> fetchText(Uri uri) async => manifest;

  @override
  Future<int> download(
    Uri url,
    File destination, {
    void Function(int received, int? total)? onProgress,
    FutureOr<bool> Function()? onCancel,
  }) async =>
      throw const UpdateNetworkException('offline');

  @override
  void close() {}
}

String _manifestJson({
  String version = '0.2.27',
  int build = 28,
  int? minSupportedBuild,
  String? zhNotes,
}) {
  final String notesPart = zhNotes == null
      ? ''
      : ',\n  "notes": { "zh": "$zhNotes", "en": "English note." }';
  final String minPart = minSupportedBuild == null
      ? ''
      : ',\n  "minSupportedBuild": $minSupportedBuild';
  return '''
{
  "version": "$version",
  "build": $build$notesPart$minPart,
  "apk": {
    "url": "https://example.test/lexumo.apk",
    "size": 1024,
    "sha256": "$_kSha"
  }
}
''';
}

Future<({UpdateService service, MemoryUpdateStateStore stateStore})> _pump(
  WidgetTester tester,
  Widget screen, {
  String manifest = '',
  Size size = const Size(1280, 900),
}) async {
  final store = Store(
    persistence: MemoryStore(),
    seed: seedData,
    saveDelayMs: 0,
  );
  await store.init();
  await store.flush();

  final stateStore = MemoryUpdateStateStore();
  final service = UpdateService(
    installer: FakeAppInstaller(),
    network: _FakeNet(manifest),
    stateStore: stateStore,
    downloadDir: Directory('unused'),
    manifestUrl: Uri.parse('https://example.test/update.json'),
    now: () => DateTime.utc(2026, 12, 16, 9),
  );
  await service.load();
  addTearDown(service.dispose);

  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    StoreScope(
      notifier: StoreNotifier(store),
      child: UpdateScope(
        notifier: UpdateNotifier(service),
        child: I18nScope(
          i18n: I18n(store.data.settings.uiLang),
          child: ToastScope(
            show: (text, kind, {actionLabel, onAction, durationMs}) {},
            child: NavScope(
              onNavigate: (_) {},
              child: MaterialApp(
                theme: buildTheme(Palette.light),
                home: Scaffold(body: screen),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (service: service, stateStore: stateStore);
}

void main() {
  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);
  setUp(() => debugSetSpeech(silentSpeech()));
  tearDown(() => debugSetSpeech(null));

  group('home update banner', () {
    testWidgets('stays hidden when idle and appears once an update is found',
        (WidgetTester tester) async {
      final h = await _pump(
        tester,
        const HomePage(),
        manifest: _manifestJson(zhNotes: '新增更新提醒与首页优化。'),
      );

      expect(find.byKey(const ValueKey<String>('home-update-banner')), findsNothing);

      await h.service.check(force: true);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('home-update-banner')), findsOneWidget);
      expect(find.textContaining('0.2.27'), findsOneWidget);
      expect(find.textContaining('新增更新提醒与首页优化'), findsOneWidget);
    });

    testWidgets('tapping Not now dismisses the banner and records skippedBuild',
        (WidgetTester tester) async {
      final h = await _pump(
        tester,
        const HomePage(),
        manifest: _manifestJson(build: 28),
      );
      await h.service.check(force: true);
      await tester.pumpAndSettle();

      await tester.tap(find.text('稍后'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('home-update-banner')), findsNothing);
      expect(h.stateStore.skippedBuild, 28);
    });

    testWidgets('tapping update opens the update sheet',
        (WidgetTester tester) async {
      final h = await _pump(
        tester,
        const HomePage(),
        manifest: _manifestJson(),
      );
      await h.service.check(force: true);
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('home-update-banner')),
          matching: find.text('更新'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
    });

    testWidgets('a required update hides the Not now action',
        (WidgetTester tester) async {
      final h = await _pump(
        tester,
        const HomePage(),
        manifest: _manifestJson(minSupportedBuild: 10),
      );
      await h.service.check(force: true);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('home-update-banner')), findsOneWidget);
      expect(find.text('稍后'), findsNothing);
      expect(find.textContaining('需要更新'), findsOneWidget);
    });
  });

  group('shell update reminder', () {
    testWidgets('shows a dot on Profile in the desktop sidebar and clears on dismiss',
        (WidgetTester tester) async {
      final h = await _pump(
        tester,
        const AppShell(),
        manifest: _manifestJson(build: 28),
        size: const Size(1280, 900),
      );

      expect(find.byKey(kUpdateNavDotKey), findsNothing);

      await h.service.check(force: true);
      await tester.pumpAndSettle();

      expect(find.byKey(kUpdateNavDotKey), findsOneWidget);

      await h.service.dismiss(h.service.state.value.available!.manifest.version);
      await tester.pumpAndSettle();

      expect(find.byKey(kUpdateNavDotKey), findsNothing);
    });

    testWidgets('shows a dot on Profile in the phone bottom tab bar',
        (WidgetTester tester) async {
      final h = await _pump(
        tester,
        const AppShell(),
        manifest: _manifestJson(),
        size: const Size(411, 866),
      );

      await h.service.check(force: true);
      await tester.pumpAndSettle();

      expect(find.byKey(kUpdateNavDotKey), findsOneWidget);
    });

    testWidgets('a required release opens the update sheet automatically',
        (WidgetTester tester) async {
      final h = await _pump(
        tester,
        const AppShell(),
        manifest: _manifestJson(minSupportedBuild: 10),
        size: const Size(1280, 900),
      );

      await h.service.check(force: true);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
    });
  });

  group('profile update badge', () {
    testWidgets('surfaces an update badge on the About row and opens the sheet',
        (WidgetTester tester) async {
      final h = await _pump(
        tester,
        const ProfilePage(),
        manifest: _manifestJson(version: '0.2.27'),
        size: const Size(411, 866),
      );

      expect(find.byKey(const ValueKey<String>('profile-update-badge')), findsNothing);

      await h.service.check(force: true);
      await tester.pumpAndSettle();

      final Finder badge = find.byKey(const ValueKey<String>('profile-update-badge'));
      expect(badge, findsOneWidget);
      expect(find.textContaining('0.2.27'), findsOneWidget);

      await tester.ensureVisible(badge);
      await tester.pumpAndSettle();
      await tester.tap(badge);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
    });
  });
}
