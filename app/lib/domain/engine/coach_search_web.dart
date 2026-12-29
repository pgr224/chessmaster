import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import '../../data/models/game_config.dart';
import 'ai_engine.dart';
import 'chess_engine.dart';

Future<List<(Move, int)>> coachSearch(
    ChessEngine engine, AIDifficulty difficulty,
    {int count = 3,
    Duration timeout = const Duration(milliseconds: 350)}) async {
  web.Worker? worker;
  try {
    worker = web.Worker('engine/coach.worker.js'.toJS);
    final result = Completer<List>();
    worker.onmessage = ((web.MessageEvent event) {
      result.complete(event.data.dartify() as List);
    }).toJS;
    worker.onerror = ((web.Event _) {
      if (!result.isCompleted)
        result.completeError(StateError('Coach worker failed'));
    }).toJS;
    worker.postMessage(
        {'fen': engine.toFEN(), 'budget': timeout.inMilliseconds}.jsify());
    final scores =
        await result.future.timeout(timeout + const Duration(seconds: 1));
    final legal = {
      for (final move in engine.allLegalMoves()) move.toAlgebraic(): move
    };
    final ranked = <(Move, int)>[
      for (final row in scores)
        if (legal.containsKey(row[0])) (legal[row[0]]!, row[1] as int),
    ];
    if (ranked.isNotEmpty || legal.isEmpty) return ranked.take(count).toList();
  } catch (_) {
    // Very short fallback for browsers that block workers.
  } finally {
    worker?.terminate();
  }
  return AIEngine.getTopMoves(engine, difficulty,
      count: count, timeout: const Duration(milliseconds: 8));
}
