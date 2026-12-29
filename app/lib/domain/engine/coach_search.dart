import '../../data/models/game_config.dart';
import 'ai_engine.dart';
import 'chess_engine.dart';

Future<List<(Move, int)>> coachSearch(
        ChessEngine engine, AIDifficulty difficulty,
        {int count = 3,
        Duration timeout = const Duration(milliseconds: 350)}) =>
    AIEngine.getTopMoves(engine, difficulty, count: count, timeout: timeout);
