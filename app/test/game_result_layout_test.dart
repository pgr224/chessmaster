import 'package:chess_master/data/models/game_config.dart';
import 'package:chess_master/domain/engine/chess_engine.dart';
import 'package:chess_master/presentation/widgets/game_over_overlay.dart';
import 'package:chess_master/presentation/widgets/game_over_reveal.dart';
import 'package:chess_master/presentation/widgets/player_info_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  for (final size in [const Size(320, 568), const Size(1280, 720)]) {
    testWidgets('checkmate fits $size and rematch works', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var restarted = false;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Stack(children: [
        GameOverReveal(
            showFinalPosition: true,
            intro: const Center(child: Text('Final board')),
            child: GameOverOverlay(
                result: GameResult.blackWins,
                playerColor: PieceColor.white,
                gameMode: GameMode.singlePlayer,
                gameReason: 'checkmate',
                xpGained: -25,
                xpPenalty: 25,
                eloChange: -12,
                evalHistory: const [0, 1, -1],
                onPlayAgain: () => restarted = true,
                onGoHome: () {},
                onShare: () {})),
      ]))));
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.text('Final board'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('CHECKMATE!'), findsOneWidget);
      expect(tester.getSize(find.byType(SingleChildScrollView)).width,
          lessThanOrEqualTo(420));
      await tester.tap(find.text('REMATCH'));
      expect(restarted, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('compact player row fits and undo expires without clock events',
      (tester) async {
    var count = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 290,
                child: PlayerInfoWidget(
                    name: 'A very long player name here',
                    color: PieceColor.white,
                    isActive: false,
                    isAI: false,
                    isThinking: false,
                    trailing: PlayerUndoButton(
                        label: 'Undo 2/2',
                        deadline:
                            DateTime.now().add(const Duration(seconds: 5)),
                        onUndo: () => count++))))));
    await tester.tap(find.text('Undo 2/2'));
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('Undo 2/2'));
    expect(count, 1);
    expect(tester.takeException(), isNull);
  });
}
