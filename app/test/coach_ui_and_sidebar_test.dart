import 'package:chess_master/data/models/coach_model.dart';
import 'package:chess_master/data/models/game_config.dart';
import 'package:chess_master/domain/engine/chess_engine.dart';
import 'package:chess_master/presentation/blocs/game/game_bloc.dart';
import 'package:chess_master/presentation/widgets/move_history_widget.dart';
import 'package:chess_master/presentation/widgets/reacting_robot_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CoachFeedback computes accuracy percentage and better-move flag', () {
    final best = CoachFeedback(
      classification: MoveClassification.best,
      message: 'Best!',
      centipawnLoss: 0,
      bestMoveAlgebraic: 'e2e4',
      timestamp: DateTime(2026),
    );
    expect(best.accuracyPercent, 100.0);
    expect(best.hasBetterMove, false);

    final mistake = CoachFeedback(
      classification: MoveClassification.mistake,
      message: 'Oops!',
      centipawnLoss: 240,
      bestMoveAlgebraic: 'c3d5',
      timestamp: DateTime(2026),
    );
    expect(mistake.accuracyPercent, 76.0);
    expect(mistake.hasBetterMove, true);

    final hugeBlunder = CoachFeedback(
      classification: MoveClassification.blunder,
      message: 'Blunder!',
      centipawnLoss: 1500,
      bestMoveAlgebraic: 'g1f3',
      timestamp: DateTime(2026),
    );
    expect(hugeBlunder.accuracyPercent, 0.0);
    expect(hugeBlunder.hasBetterMove, true);
  });

  testWidgets('ReactingRobotWidget shows concise hint bubble that auto-hides',
      (tester) async {
    final hint = HintResult(
      bestMoveAlgebraic: 'c3d5',
      level1: 'Try to move your knight to d5 — great fork!',
      level2: 'Try to move your knight to d5 — great fork!',
      level3: 'Try to move your knight to d5 — great fork!',
      currentLevel: 3,
    );
    final state = GameState(
      board: ChessEngine().board,
      currentTurn: PieceColor.white,
      playerColor: PieceColor.white,
      mode: GameMode.singlePlayer,
      activeHint: hint,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReactingRobotWidget(state: state),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Try to move your knight to d5 — great fork!'),
        findsOneWidget);
    expect(find.textContaining('HINT LVL'), findsNothing);
    expect(find.textContaining('Alternative:'), findsNothing);

    // Bubble auto-disappears after 6 seconds.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Try to move your knight to d5 — great fork!'),
        findsNothing);

    // Widget (blinking icon) remains present so user can tap to re-open.
    expect(find.byType(ReactingRobotWidget), findsOneWidget);
    await tester.tap(find.descendant(
      of: find.byType(ReactingRobotWidget),
      matching: find.byType(GestureDetector),
    ).first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Try to move your knight to d5 — great fork!'),
        findsOneWidget);
  });

  testWidgets(
      'MoveHistoryWidget displays accuracy % and better move below each move',
      (tester) async {
    final m1 = Move.fromAlgebraic('e2e4')..algebraic = 'e4';
    final m2 = Move.fromAlgebraic('e7e5')..algebraic = 'e5';

    final analysis = <int, CoachFeedback>{
      0: CoachFeedback(
        classification: MoveClassification.best,
        message: 'Great',
        centipawnLoss: 0,
        bestMoveAlgebraic: 'e2e4',
        timestamp: DateTime(2026),
      ),
      1: CoachFeedback(
        classification: MoveClassification.mistake,
        message: 'Oops',
        centipawnLoss: 220,
        bestMoveAlgebraic: 'c7c5',
        timestamp: DateTime(2026),
      ),
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 400,
            child: MoveHistoryWidget(
              moves: [m1, m2],
              moveAnalysisByIndex: analysis,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('100%'), findsOneWidget);
    expect(find.text('78%'), findsOneWidget);
    expect(find.text('Better: c7→c5'), findsOneWidget);
    expect(find.text('Better: e2→e4'), findsNothing);
  });
}
