import 'package:chess_master/data/models/coach_model.dart';
import 'package:chess_master/data/models/game_config.dart';
import 'package:chess_master/data/models/user_model.dart';
import 'package:chess_master/domain/engine/chess_engine.dart';
import 'package:chess_master/presentation/blocs/game/game_bloc.dart';
import 'package:chess_master/presentation/blocs/settings/settings_bloc.dart';
import 'package:chess_master/presentation/blocs/theme/theme_bloc.dart';
import 'package:chess_master/presentation/screens/game/game_setup_screen.dart';
import 'package:chess_master/presentation/widgets/game_over_overlay.dart';
import 'package:chess_master/presentation/widgets/game_over_reveal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('UserModel parses XP from xp, total_xp, and stats.xp', () {
    expect(UserModel.fromJson({'id': 'u', 'xp': 420}).xp, 420);
    expect(UserModel.fromJson({'id': 'u', 'total_xp': 310}).xp, 310);
    expect(
      UserModel.fromJson({
        'id': 'u',
        'stats': {'xp': 250}
      }).xp,
      250,
    );
  });

  test('two-player GameState tracks Black accuracy and includes it in props', () {
    final m1 = Move.fromAlgebraic('e2e4');
    final m2 = Move.fromAlgebraic('e7e5');
    final base = GameState(
      board: ChessEngine().board,
      currentTurn: PieceColor.white,
      mode: GameMode.twoPlayer,
      moveHistory: [m1, m2],
    );
    final updated = base.copyWith(
      moveAnalysisByIndex: {
        0: CoachFeedback(
          classification: MoveClassification.best,
          message: 'Best',
          centipawnLoss: 0,
          timestamp: DateTime(2026),
        ),
        1: CoachFeedback(
          classification: MoveClassification.mistake,
          message: 'Mistake',
          centipawnLoss: 200,
          timestamp: DateTime(2026),
        ),
      },
    );
    expect(updated.accuracy, 100.0);
    expect(updated.opponentAccuracy, 80.0);
    expect(updated.opponentMistakes, 1);
    expect(updated.opponentBlunders, 0);

    final changedOppOnly = updated.copyWith(opponentAccuracy: 65.0);
    expect(changedOppOnly == updated, isFalse);
  });

  testWidgets('GameOverReveal honors custom delay and introDuration',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: GameOverReveal(
        showFinalPosition: true,
        delay: Duration(milliseconds: 1800),
        introDuration: Duration(milliseconds: 1200),
        intro: Text('mate banner'),
        child: Text('overlay'),
      ),
    ));

    expect(find.text('mate banner'), findsNothing);
    expect(find.text('overlay'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1799));
    expect(find.text('mate banner'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('mate banner'), findsOneWidget);
    expect(find.text('overlay'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('overlay'), findsOneWidget);
  });

  testWidgets('GameSetupScreen shows opponent name and time mode in two-player',
      (tester) async {
    final themeBloc = ThemeBloc();
    final settingsBloc = SettingsBloc();
    addTearDown(themeBloc.close);
    addTearDown(settingsBloc.close);

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: themeBloc),
          BlocProvider.value(value: settingsBloc),
        ],
        child: const MaterialApp(
          home: GameSetupScreen(initialMode: GameMode.twoPlayer),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('👥 Two Player Setup'), findsOneWidget);
    expect(find.text('👤 Opponent Name'), findsOneWidget);
    expect(find.text('⏱️ Time Mode'), findsOneWidget);
    expect(find.text('5+0'), findsOneWidget);
    expect(find.text('10+5'), findsOneWidget);
    expect(find.text('🧠 Difficulty'), findsNothing);
  });

  testWidgets('GameOverOverlay shows custom Black name and accuracy in 2P',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GameOverOverlay(
            result: GameResult.whiteWins,
            gameMode: GameMode.twoPlayer,
            opponentName: 'Alex',
            accuracy: 92.5,
            opponentAccuracy: 74.0,
            onPlayAgain: () {},
            onGoHome: () {},
            onShare: () {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('92.5%'), findsOneWidget);
    expect(find.text('74.0%'), findsOneWidget);
  });
}
