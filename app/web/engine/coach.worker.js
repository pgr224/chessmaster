// Independent from the playing engine. Compare every legal move at the
// same depth, keeping the last complete pass when the budget expires.
importScripts('sunfish_engine.js');

self.onmessage = ({ data: { fen, budget } }) => {
  const board = new SunfishBoard();
  board.loadFEN(fen);
  const search = { deadline: searchNow() + budget, nodes: 0 };
  const positions = board.legalMoves().map(move => {
    const next = board.clone();
    next.makeMove(move);
    const uci = SunfishBoard.toAlg(move.from) + SunfishBoard.toAlg(move.to) + promoChar(move.promo);
    return [uci, next];
  });
  let scores = positions.map(([uci, next]) => [uci, -evaluate(next)]);
  for (let depth = 1; depth <= 3; depth++) {
    try {
      scores = positions.map(([uci, next]) => [
        uci, -alphaBeta(next, depth, -999999, 999999, search).score
      ]);
    } catch (error) {
      if (error !== SEARCH_EXPIRED) throw error;
      break;
    }
  }
  self.postMessage(scores.sort((a, b) => b[1] - a[1]));
};
