const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');
const {test} = require('node:test');
const vm = require('node:vm');

function search(fen, budget) {
  let result;
  const worker = vm.createContext({
    performance,
    self: {postMessage: scores => { result = scores; }},
    importScripts: file => vm.runInContext(
      readFileSync(join(__dirname, '../../web/engine', file), 'utf8'), worker),
  });
  worker.importScripts('coach.worker.js');
  worker.self.onmessage({data: {fen, budget}});
  return result;
}

test('even an expired coach search ranks a complete set of moves', () => {
  const scores = search('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1', 0);
  assert.equal(new Set(scores.map(([move]) => move)).size, 20);
  assert.ok(scores.every(([,score], i) => Number.isFinite(score) && (!i || scores[i-1][1] >= score)));
});

test('coach scores from the mover perspective and recognizes mate', () => {
  const scores = search('rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq g3 0 2', 500);
  assert.equal(scores[0][0], 'd8h4');
  assert.ok(scores[0][1] >= 100000);
});
