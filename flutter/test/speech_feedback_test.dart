// Visual feedback on pronunciation play buttons while TTS is speaking.
//
// Uses `SilentTtsEngine(autoComplete: false)` so a test can hold an utterance
// mid-flight, inspect the active button state across Words, Flashcards, and
// Settings, and then call `engine.finish()` to prove it settles back cleanly.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lexumo/app/scope.dart';
import 'package:lexumo/data/repositories/store.dart';
import 'package:lexumo/data/services/snapshot_store.dart';
import 'package:lexumo/data/services/tts.dart';
import 'package:lexumo/domain/models/seed.dart';
import 'package:lexumo/ui/core/i18n/i18n.dart';
import 'package:lexumo/ui/core/theme.dart';
import 'package:lexumo/ui/core/tokens.dart';
import 'package:lexumo/ui/core/widgets/controls.dart';
import 'package:lexumo/ui/core/widgets/lex_icon.dart';
import 'package:lexumo/ui/core/widgets/speaking_icon.dart';
import 'package:lexumo/ui/features/flashcards/views/flashcards_page.dart';
import 'package:lexumo/ui/features/quiz/views/quiz_page.dart';
import 'package:lexumo/ui/features/settings/views/settings_page.dart';
import 'package:lexumo/ui/features/words/views/words_page.dart';

import 'support/fake_tts.dart';

Future<({Store store, SilentTtsEngine engine})> _pump(
  WidgetTester tester,
  Widget screen, {
  Size size = const Size(1280, 900),
  bool reduceMotion = false,
}) async {
  final store = Store(
    persistence: MemoryStore(),
    seed: seedData,
    saveDelayMs: 0,
  );
  await store.init();
  await store.flush();

  final engine = SilentTtsEngine(autoComplete: false);
  debugSetSpeech(silentSpeech(engine: engine));

  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size, disableAnimations: reduceMotion),
      child: StoreScope(
        notifier: StoreNotifier(store),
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
  return (store: store, engine: engine);
}

void main() {
  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);
  tearDown(() => debugSetSpeech(null));

  group('SpeakingIcon', () {
    testWidgets('uses static LexIcon at rest and animated CustomPaint while speaking',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SpeakingIcon(speaking: false, color: Paper.ink3),
          ),
        ),
      );
      expect(find.byType(LexIcon), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SpeakingIcon(speaking: true, color: Paper.accentInk),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byType(LexIcon), findsNothing);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('honours reduced motion without a running ticker',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: SpeakingIcon(speaking: true, color: Paper.accentInk),
            ),
          ),
        ),
      );
      // Settles immediately when reduced motion is enabled.
      await tester.pumpAndSettle();
      expect(find.byType(LexIcon), findsNothing);
    });
  });

  group('WordsPage row play button', () {
    testWidgets('lights only the playing word row and resets when finished',
        (WidgetTester tester) async {
      final h = await _pump(tester, const WordsPage());
      final words = h.store.data.words;
      expect(words.length, greaterThanOrEqualTo(2));

      final Finder firstPlay = find.byKey(ValueKey<String>('word-play-${words[0].id}'));
      final Finder secondPlay = find.byKey(ValueKey<String>('word-play-${words[1].id}'));
      expect(firstPlay, findsOneWidget);
      expect(secondPlay, findsOneWidget);

      SpeakingIcon iconOf(Finder parent) => tester.widget<SpeakingIcon>(
            find.descendant(of: parent, matching: find.byType(SpeakingIcon)),
          );

      expect(iconOf(firstPlay).speaking, isFalse);
      expect(iconOf(secondPlay).speaking, isFalse);

      await tester.ensureVisible(firstPlay);
      await tester.pumpAndSettle();
      await tester.tap(firstPlay);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(iconOf(firstPlay).speaking, isTrue);
      expect(iconOf(secondPlay).speaking, isFalse);

      // Tapping another word transfers the active state immediately.
      await tester.ensureVisible(secondPlay);
      await tester.pump();
      await tester.tap(secondPlay);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(iconOf(firstPlay).speaking, isFalse);
      expect(iconOf(secondPlay).speaking, isTrue);

      // Finishing playback restores both buttons to rest.
      h.engine.finish();
      await tester.pumpAndSettle();

      expect(iconOf(firstPlay).speaking, isFalse);
      expect(iconOf(secondPlay).speaking, isFalse);
    });
  });

  group('FlashcardsPage play button', () {
    testWidgets('highlights the front play button while speaking',
        (WidgetTester tester) async {
      final h = await _pump(tester, const FlashcardsPage());

      // Start the review session from the deck picker.
      await tester.tap(find.widgetWithText(LexButton, '开始复习'));
      await tester.pumpAndSettle();

      final Finder frontPlay = find.byKey(const ValueKey<String>('flashcard-front-play'));
      expect(frontPlay, findsOneWidget);

      SpeakingIcon frontIcon() => tester.widget<SpeakingIcon>(
            find.descendant(of: frontPlay, matching: find.byType(SpeakingIcon)),
          );

      expect(frontIcon().speaking, isFalse);

      await tester.tap(frontPlay);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(frontIcon().speaking, isTrue);

      h.engine.finish();
      await tester.pumpAndSettle();
      expect(frontIcon().speaking, isFalse);
    });
  });

  group('QuizPage play button', () {
    testWidgets('activates the prompt play button while speaking',
        (WidgetTester tester) async {
      final h = await _pump(tester, const QuizPage());

      await tester.tap(find.widgetWithText(LexButton, '开始测验'));
      await tester.pumpAndSettle();

      final Finder playBtn = find.byKey(const ValueKey<String>('quiz-play-button'));
      expect(playBtn, findsOneWidget);
      expect(tester.widget<LexButton>(playBtn).active, isFalse);

      await tester.tap(playBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(tester.widget<LexButton>(playBtn).active, isTrue);
      expect(
        tester
            .widget<SpeakingIcon>(
              find.descendant(of: playBtn, matching: find.byType(SpeakingIcon)),
            )
            .speaking,
        isTrue,
      );

      h.engine.finish();
      await tester.pumpAndSettle();
      expect(tester.widget<LexButton>(playBtn).active, isFalse);
    });
  });

  group('SettingsPage test voice button', () {
    testWidgets('activates the test button while speaking and resets on finish',
        (WidgetTester tester) async {
      final h = await _pump(tester, const SettingsPage());

      final Finder testBtn = find.widgetWithText(LexButton, '试听');
      await tester.ensureVisible(testBtn);
      await tester.pumpAndSettle();

      expect(tester.widget<LexButton>(testBtn).active, isFalse);

      await tester.tap(testBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(tester.widget<LexButton>(testBtn).active, isTrue);
      expect(
        tester
            .widget<SpeakingIcon>(
              find.descendant(of: testBtn, matching: find.byType(SpeakingIcon)),
            )
            .speaking,
        isTrue,
      );

      h.engine.finish();
      await tester.pumpAndSettle();
      expect(tester.widget<LexButton>(testBtn).active, isFalse);
    });
  });
}
