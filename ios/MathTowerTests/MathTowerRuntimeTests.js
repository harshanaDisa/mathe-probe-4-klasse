const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');

const gameScript = fs.readFileSync(
  path.join(__dirname, '..', 'MathTower', 'game.js'),
  'utf8'
);

function createClassList(initialClasses = []) {
  const classes = new Set(initialClasses);
  return {
    add(name) {
      classes.add(name);
    },
    remove(name) {
      classes.delete(name);
    },
    toggle(name, force) {
      const shouldAdd = force === undefined ? !classes.has(name) : force;
      if (shouldAdd) {
        classes.add(name);
      } else {
        classes.delete(name);
      }
      return shouldAdd;
    },
    contains(name) {
      return classes.has(name);
    }
  };
}

// Overlays that start hidden in index.html
const HIDDEN_AT_BOOT = new Set([
  'pauseOverlay', 'victoryOverlay', 'overOverlay', 'questionOverlay', 'feedbackCard',
  'inspector', 'buildConfirm', 'feuerPill', 'savedLine', 'cancelBtn', 'waveBtn'
]);

function createElement(id, recorder) {
  const handlers = new Map();
  const queryCache = new Map();
  const attrs = new Map();
  const element = {
    id,
    textContent: '',
    innerHTML: '',
    style: {},
    className: '',
    width: 0,
    height: 0,
    classList: createClassList(HIDDEN_AT_BOOT.has(id) ? ['hidden'] : []),
    children: [],
    appendChild(child) {
      this.children.push(child);
      return child;
    },
    addEventListener(name, handler) {
      handlers.set(name, handler);
    },
    setAttribute(name, value) {
      attrs.set(name, value);
    },
    removeAttribute(name) {
      attrs.delete(name);
    },
    getAttribute(name) {
      return attrs.has(name) ? attrs.get(name) : null;
    },
    querySelector(selector) {
      if (!queryCache.has(selector)) {
        queryCache.set(selector, { textContent: '' });
      }
      return queryCache.get(selector);
    },
    getContext() {
      return createCanvasContext(recorder);
    },
    click() {
      const handler = handlers.get('click');
      if (handler) {
        handler({ preventDefault() {}, stopPropagation() {} });
      }
    }
  };
  return element;
}

function createCanvasContext(recorder) {
  return {
    fillStyle: '',
    strokeStyle: '',
    lineWidth: 1,
    font: '',
    textAlign: '',
    textBaseline: '',
    clearRect() {},
    fillRect() {},
    strokeRect() {},
    beginPath() {},
    arc() {},
    fill() {},
    stroke() {},
    moveTo() {},
    lineTo() {},
    fillText() {},
    setTransform() {},
    drawImage(img, x, y, w, h) {
      if (recorder) recorder.push({ name: img && img.src, x, y, w, h });
    }
  };
}

function createRuntime(opts = {}) {
  let now = 0;
  let nextFrame = null;
  let timeoutID = 0;
  const timeouts = new Map();
  const messages = [];
  const drawCalls = [];
  const elements = new Map();
  const windowListeners = new Map();
  const body = createElement('body');
  const document = {
    body,
    hidden: false,
    getElementById(id) {
      if (!elements.has(id)) {
        elements.set(id, createElement(id, drawCalls));
      }
      return elements.get(id);
    },
    createElement(tag) {
      return createElement(tag, drawCalls);
    },
    querySelectorAll() {
      return [];
    },
    addEventListener() {}
  };
  const window = {
    innerWidth: 1024,
    innerHeight: 768,
    devicePixelRatio: 1,
    addEventListener(name, handler) {
      windowListeners.set(name, handler);
    }
  };

  const context = vm.createContext({
    window,
    document,
    performance: { now: () => now },
    requestAnimationFrame(callback) {
      nextFrame = callback;
      return 1;
    },
    setTimeout(fn, ms) {
      timeoutID += 1;
      timeouts.set(timeoutID, { fn, due: now + (ms || 0) });
      return timeoutID;
    },
    clearTimeout(id) {
      timeouts.delete(id);
    },
    console: { log() {} }
  });
  // Deterministic simulation: spawn order, targeting and bursts are reproducible.
  vm.runInContext('Math.random = function () { return 0.5; };', context);
  if (opts.withSprites) {
    // Sprite stub: image loads resolve immediately so baked sprites get used.
    vm.runInContext(`
      function FakeImage() { this.complete = false; this.naturalWidth = 0; this.onload = null; }
      Object.defineProperty(FakeImage.prototype, 'src', {
        set(value) {
          this._src = value;
          this.complete = true;
          this.naturalWidth = 160;
          if (typeof this.onload === 'function') this.onload();
        },
        get() { return this._src; }
      });
      Image = FakeImage;
    `, context);
  }
  window.webkit = {
    messageHandlers: {
      mathTower: {
        postMessage(message) {
          messages.push({
            ...message,
            mathTowerExposed: typeof window.MathTower === 'object'
          });
        }
      }
    }
  };
  vm.runInContext(gameScript, context, { filename: 'game.js' });

  function runDueTimeouts() {
    for (const [id, entry] of [...timeouts.entries()]) {
      if (entry.due <= now) {
        timeouts.delete(id);
        entry.fn();
      }
    }
  }

  return {
    messages,
    elements,
    window,
    body,
    drawCalls,
    advanceFrames(count) {
      for (let i = 0; i < count; i += 1) {
        assert.equal(typeof nextFrame, 'function', 'animation frame should be scheduled');
        const frame = nextFrame;
        nextFrame = null;
        now += 1000 / 60;
        frame(now);
        runDueTimeouts();
      }
    },
    fireWindow(name) {
      const handler = windowListeners.get(name);
      if (handler) handler({});
    },
    ofType(type) {
      return messages.filter((message) => message.type === type);
    }
  };
}

function makeQuestion(overrides = {}) {
  return Object.assign({
    id: 'q1',
    topicId: 'zerlegen',
    topicTitle: 'Zahlen zerlegen',
    topicEmoji: '🧩',
    prompt: 'Setze 458 000 richtig zusammen!',
    options: ['40 000 + 5 000 + 800', '400 000 + 50 000 + 8 000', '4 000 + 500 + 80'],
    correctLane: 1,
    hint: '4 = Hunderttausender, 5 = Zehntausender, 8 = Tausender.'
  }, overrides);
}

test('boots, exposes bridge API and test hook, and sends ready', () => {
  const runtime = createRuntime();

  for (const name of ['configure', 'enqueueQuestions', 'setTopicReset', 'resetGame', 'setPaused', 'flushSave']) {
    assert.equal(typeof runtime.window.MathTower[name], 'function', `MathTower.${name} should be a function`);
  }
  assert.equal(typeof runtime.window.MathTower._test, 'object', 'MathTower._test hook present');
  assert.ok(runtime.messages.some((message) =>
    message.type === 'ready' && message.mathTowerExposed
  ));

  const state = runtime.window.MathTower._test.state();
  assert.equal(state.running, false);
  assert.equal(state.gold, 130);
  assert.equal(state.hearts, 15);
  assert.equal(state.wave, 1);
  assert.equal(state.mapId, 'wiese');
});

test('maps: path tiles, castle and borders are not buildable', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;

  assert.equal(t.setMap('burggraben'), 'burggraben');
  const tiles = t.pathTiles();
  assert.ok(tiles.includes('11,0'), 'spawn tile on path');
  assert.ok(tiles.includes('0,7'), 'castle tile on path');
  assert.equal(t.tileBuildable(0, 7), false, 'castle tile blocked');
  assert.equal(t.tileBuildable(11, 0), false, 'path tile blocked');
  assert.equal(t.tileBuildable(5, 0), true, 'open tile buildable');
  assert.equal(t.tileBuildable(12, 0), false, 'outside grid blocked');
  assert.equal(t.tileBuildable(0, -1), false, 'outside grid blocked');

  t.setMap('wiese');
  assert.equal(t.tileBuildable(11, 6), false, 'wiese castle blocked');
  assert.equal(t.tileBuildable(1, 2), true);
});

test('Pillar A: waves never trigger a question — math stays player-initiated', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.startWave();
  runtime.advanceFrames(900); // 15 s of wave action

  assert.equal(runtime.ofType('requestQuestions').length, 0, 'no question request during waves');
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true);
  assert.equal(runtime.elements.get('feedbackCard').classList.contains('hidden'), true);
  assert.equal(t.state().mathSolved, 0);
  assert.equal(t.state().hearts, 15, 'first slime has not leaked yet');
});

test('wave with towers: enemies die, wave clears with bonus gold', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  assert.equal(t.selectBuild('arrow'), 'arrow');
  t.tapTile(1, 2);
  assert.equal(t.payBuild(), true);
  t.selectBuild('arrow');
  t.tapTile(5, 2);
  assert.equal(t.payBuild(), true);
  assert.equal(t.state().gold, 30);

  t.startWave();
  assert.equal(t.state().waveActive, true);
  runtime.advanceFrames(1500); // 50 s at 2× = plenty for wave 1

  const state = t.state();
  assert.equal(state.wavesCleared, 1, 'wave 1 cleared');
  assert.equal(state.wave, 2, 'next wave ready');
  assert.equal(state.hearts, 15, 'no leaks');
  assert.equal(state.gold, 30 + 6 * 8 + 26, 'kill gold + wave bonus');
  assert.equal(state.score, 6 * 10 + 50);
  assert.equal(runtime.elements.get('waveBtn').classList.contains('hidden'), false,
    'next wave button visible');
  assert.ok(runtime.ofType('soundEvent').some((m) => m.kind === 'hit'));
});

test('leaks: slimes reaching the castle cost hearts, wave still ends', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.setSpeed(2);
  t.startWave();
  runtime.advanceFrames(1500); // 50 s at 2× — every slime leaks (~31 s)

  const state = t.state();
  assert.equal(state.hearts, 15 - 6, 'six slimes leaked');
  assert.equal(state.wavesCleared, 1, 'field emptied → wave ends');
  assert.equal(state.gold, 130 + 26, 'bonus only, no kill gold');
  assert.equal(state.score, 50);
});

test('game over at zero hearts sends the session summary once', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  for (let i = 0; i < 15; i += 1) t.spawnEnemy('slime', 1);
  runtime.advanceFrames(1600); // 26.7 s at 1× — all leak (~23.6 s)

  const state = t.state();
  assert.equal(state.over, true);
  assert.equal(state.running, false);
  assert.equal(runtime.elements.get('overOverlay').classList.contains('hidden'), false);

  const summaries = runtime.ofType('sessionSummary');
  assert.equal(summaries.length, 1, 'exactly one summary');
  assert.equal(summaries[0].score, 0, 'leaks award no score');
  assert.equal(summaries[0].wavesCleared, 0, 'no wave bonus after the fall');
  assert.equal(summaries[0].won, false);

  // A finished run must not keep saving.
  const before = runtime.ofType('saveRun').length;
  runtime.window.MathTower.flushSave();
  assert.equal(runtime.ofType('saveRun').length, before, 'no saves after game over');
});

test('boss duel: correct answer shatters the Mathe-Schild, wrong answer cools down', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  const bossId = t.spawnEnemy('boss', 1);
  const boss = t.enemies().find((e) => e.id === bossId);
  assert.equal(boss.shield, true);
  assert.equal(boss.maxHp, 350);

  assert.equal(t.tapEnemy(bossId), true);
  assert.equal(t.state().queueLength, 0, 'trigger waits for the Swift batch');
  assert.ok(runtime.ofType('requestQuestions').length >= 1);
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false);
  assert.equal(runtime.elements.get('cancelBtn').classList.contains('hidden'), true,
    'boss duel cannot be dodged');

  runtime.elements.get('ans1').click(); // correctLane = 1
  const result = runtime.messages.find((message) => message.type === 'mathResult');
  assert.equal(result.correct, true);
  assert.equal(result.source, 'boss');

  const after = t.enemies().find((e) => e.id === bossId);
  assert.equal(after.shield, false, 'shield shattered');
  assert.equal(after.hp, 350 - Math.round(350 * 0.35), '35% burst damage');
  assert.equal(t.state().gold, 130 + 60, 'duel gold reward');
  assert.equal(t.state().score, 40 + 20);
  runtime.advanceFrames(120); // feedback card clears

  // Wrong duel answer: shield stays, 5 s cooldown, no punishment lock.
  const bossId2 = t.spawnEnemy('boss', 1);
  t.tapEnemy(bossId2);
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans0').click(); // wrong lane
  const wrong = runtime.messages.filter((message) => message.type === 'mathResult').pop();
  assert.equal(wrong.correct, false);
  assert.equal(wrong.streak, 0);
  assert.equal(t.enemies().find((e) => e.id === bossId2).shield, true, 'shield survives');
  assert.ok(t.state().duelCd > 4.5, 'duel on cooldown');
  runtime.advanceFrames(120); // feedback clears; cooldown keeps ticking

  // Tapping during cooldown does not open a question.
  t.tapEnemy(bossId2);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true);
  assert.equal(t.state().queueLength, 0, 'no question pulled during cooldown');
});

test('gold quest: trigger → Swift batch → question → reward, wrong answer is safe', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();

  t.openGold();
  assert.equal(t.state().queueLength, 0, 'waiting for questions');
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true);
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false);
  assert.equal(runtime.elements.get('cancelBtn').classList.contains('hidden'), false,
    'gold quest can be cancelled');
  assert.match(runtime.elements.get('qPrompt').textContent, /458 000/);
  assert.equal(runtime.elements.get('ans1').querySelector('.val').textContent,
    '400 000 + 50 000 + 8 000');

  // Wrong answer: no gold, streak reset, feedback card, then calm resume.
  runtime.elements.get('ans0').click();
  const wrong = runtime.messages.find((message) => message.type === 'mathResult');
  assert.equal(wrong.correct, false);
  assert.equal(wrong.source, 'gold');
  assert.equal(t.state().gold, 130, 'no reward for wrong answer');
  assert.equal(t.state().hearts, 15, 'wrong answer never costs hearts');
  assert.equal(runtime.elements.get('feedbackCard').classList.contains('hidden'), false);
  assert.match(runtime.elements.get('fbAnswer').textContent, /Richtig ist/);
  runtime.advanceFrames(120);
  assert.equal(runtime.elements.get('feedbackCard').classList.contains('hidden'), true);

  // Correct answer: +40 gold at wave 1.
  t.openGold();
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans1').click();
  const right = runtime.messages.filter((message) => message.type === 'mathResult').pop();
  assert.equal(right.correct, true);
  assert.equal(t.state().gold, 170);
  assert.equal(t.state().mathSolved, 1);
  assert.equal(t.state().streak, 1);
  assert.equal(t.state().score, 20);
});

test('cancel puts the question back and keeps the build panel intact', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.selectBuild('ice');
  t.tapTile(4, 0);
  assert.equal(t.mathBuild(), true);
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false);
  assert.equal(runtime.elements.get('buildConfirm').classList.contains('hidden'), false,
    'build panel stays visible behind the question');

  t.cancelQuestion();
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true);
  assert.equal(runtime.elements.get('buildConfirm').classList.contains('hidden'), false,
    'panel still there after cancel');
  assert.equal(t.state().queueLength, 1, 'question returned to the queue');
  assert.equal(t.state().gold, 130, 'cancel costs nothing');

  // Paying later still works.
  assert.equal(t.payBuild(), true);
  assert.equal(t.state().gold, 60);
  const towers = t.towers();
  assert.equal(towers.length, 1);
  assert.equal(towers[0].type, 'ice');
  assert.equal(towers[0].col, 4);
  assert.equal(towers[0].row, 0);
});

test('Feuer-Modus: 3-streak ignites 25 s of 2× gold and fire rate', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();

  for (let i = 0; i < 3; i += 1) {
    t.openGold();
    runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
    runtime.elements.get('ans1').click();
    assert.equal(t.state().streak, i + 1);
    if (i < 2) {
      assert.equal(t.state().feuer, 0, 'no fire before streak 3');
    }
    runtime.advanceFrames(120);
  }
  assert.ok(t.state().feuer > 0, 'Feuer-Modus ignited');
  assert.ok(t.state().feuer <= 25);

  runtime.advanceFrames(60);
  assert.ok(t.state().feuer < 25, 'fire timer ticks down while simulating');

  // 4th gold quest now pays double.
  const goldBefore = t.state().gold;
  t.openGold();
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans1').click();
  assert.equal(t.state().gold, goldBefore + 80, '2× gold during Feuer-Modus');
  assert.equal(t.state().streak, 4);
});

test('question pause freezes the simulation; manual pause flushes the save', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.startWave();
  runtime.advanceFrames(120);
  const distBefore = t.enemies()[0].dist;
  assert.ok(distBefore > 0);

  // Open a question: wave movement must freeze immediately.
  t.openGold();
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.advanceFrames(120);
  assert.equal(t.enemies()[0].dist, distBefore, 'sim frozen during question');

  runtime.elements.get('ans1').click();
  runtime.advanceFrames(120); // feedback clears, sim resumes
  assert.ok(t.enemies()[0].dist > distBefore, 'sim resumed after feedback');

  // Manual pause: overlay + save flush.
  runtime.window.MathTower.setPaused(true);
  assert.equal(runtime.elements.get('pauseOverlay').classList.contains('hidden'), false);
  assert.equal(runtime.body.classList.contains('paused'), true);
  assert.ok(runtime.ofType('saveRun').length >= 1, 'pause flushes save');
  const distPaused = t.enemies()[0].dist;
  runtime.advanceFrames(60);
  assert.equal(t.enemies()[0].dist, distPaused, 'sim frozen while paused');

  runtime.window.MathTower.setPaused(false);
  assert.equal(runtime.elements.get('pauseOverlay').classList.contains('hidden'), true);
  runtime.advanceFrames(60);
  assert.ok(t.enemies()[0].dist > distPaused);
});

test('tower economy: paid upgrade, free Mathe-Upgrade at L1→2, gold gate at L2→3, sell refund', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.selectBuild('arrow');
  t.tapTile(1, 2);
  assert.equal(t.payBuild(), true);
  assert.equal(t.state().gold, 80);

  assert.equal(t.upgradePaid(1, 2), true);
  assert.equal(t.state().gold, 20);
  assert.equal(t.towers()[0].level, 2);

  // L2→3 Mathe-Upgrade costs 45💰 — gated while gold is short.
  assert.equal(t.openUpgrade(1, 2), false, 'gold gate blocks the math upgrade');
  assert.equal(t.state().queueLength, 0);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true);

  // Earn gold, then the math upgrade goes through.
  t.openGold();
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans1').click();
  assert.equal(t.state().gold, 60);
  runtime.advanceFrames(120);

  assert.equal(t.openUpgrade(1, 2), true);
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans1').click();
  const upgrade = runtime.messages.filter((message) => message.type === 'mathResult').pop();
  assert.equal(upgrade.source, 'upgrade');
  assert.equal(t.state().gold, 15, '60 − 45 math upgrade cost');
  assert.equal(t.towers()[0].level, 3);
  assert.equal(t.towers()[0].invested, 50 + 60 + 45);
  runtime.advanceFrames(120);

  // Sell: 70% of invested (155 × 0.7 = 108.5 → 109).
  assert.equal(t.sellTowerAt(1, 2), true);
  assert.equal(t.state().gold, 15 + 109);
  assert.equal(t.towers().length, 0);
});

test('Direkt-Bau: correct answer builds at 50% cost', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.selectBuild('bolt');
  t.tapTile(6, 0);
  assert.equal(t.mathBuild(), true);
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans1').click();
  const build = runtime.messages.find((message) => message.type === 'mathResult');
  assert.equal(build.source, 'build');
  assert.equal(t.state().gold, 130 - 60, 'bolt costs 120 → 60 with math');
  assert.equal(t.towers()[0].type, 'bolt');
  assert.equal(t.towers()[0].level, 1);
  assert.equal(runtime.elements.get('buildConfirm').classList.contains('hidden'), true,
    'panel closes after the build');
  assert.equal(runtime.elements.get('bt_bolt').classList.contains('sel'), false,
    'build mode deselected');
});

test('Eis-Welle spell: freeze all enemies, 30 s cooldown', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.spawnEnemy('slime', 1);
  runtime.advanceFrames(30);
  assert.equal(t.castSpell('ice'), true);
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans1').click();
  const spell = runtime.messages.find((message) => message.type === 'mathResult');
  assert.equal(spell.source, 'spell');
  assert.ok(t.enemies()[0].freeze > 0, 'enemies frozen');
  assert.ok(t.state().spellIceCd > 29, 'cooldown started');
  assert.equal(t.castSpell('ice'), false, 'cooldown blocks re-cast');
});

test('Blitz-Schlag spell: 120 area damage minus armor, 25 s cooldown', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  const golemId = t.spawnEnemy('golem', 1); // 130 hp, armor 4
  assert.equal(t.castSpell('blitz'), true);
  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans1').click();
  const after = t.enemies().find((e) => e.id === golemId);
  assert.equal(after.hp, 130 - (120 - 4), 'armor soaks 4');
  assert.ok(t.state().spellBlitzCd > 24, 'cooldown started');
});

test('persistence: flushSave → configure(savedRun) restores the battlefield', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.selectBuild('arrow');
  t.tapTile(1, 2);
  assert.equal(t.payBuild(), true);
  t.startWave();
  runtime.advanceFrames(300); // one slime dies at the first tower

  runtime.window.MathTower.flushSave();
  const save = runtime.ofType('saveRun').pop();
  assert.ok(save, 'flushSave emits saveRun');
  assert.equal(save.mapId, 'wiese');
  assert.equal(save.wave, 1);
  assert.equal(save.hearts, 15);
  assert.equal(save.towers.length, 1);
  assert.equal(save.towers[0].type, 'arrow');
  assert.equal(save.towers[0].level, 1);
  const goldAtSave = save.gold;
  assert.ok(goldAtSave > 80, 'kill gold included');

  // Reload into the same map: battlefield restored, save NOT wiped.
  const clearedBefore = runtime.ofType('saveRun').filter((m) => m.cleared).length;
  runtime.window.MathTower.configure({
    name: 'Chanuk',
    highContrast: true,
    savedRun: {
      mapId: 'wiese', wave: 1, hearts: 12, gold: 95, score: 40,
      towers: [{ type: 'cannon', col: 5, row: 2, level: 2 }],
      waveActive: false, bestStreak: 2, mathSolved: 3, totalPrompts: 4, towersBuilt: 1
    }
  });
  const state = t.state();
  assert.equal(state.hearts, 12);
  assert.equal(state.gold, 95);
  assert.equal(state.wave, 1);
  assert.equal(state.mapId, 'wiese');
  assert.equal(t.towers().length, 1);
  assert.equal(t.towers()[0].type, 'cannon');
  assert.equal(t.towers()[0].level, 2);
  assert.equal(runtime.body.classList.contains('hc'), true);
  assert.match(runtime.elements.get('startName').textContent, /Chanuk/);
  assert.equal(runtime.elements.get('savedLine').classList.contains('hidden'), false);
  assert.equal(runtime.ofType('saveRun').filter((m) => m.cleared).length, clearedBefore,
    'loading a save never wipes it');

  // Playing on and resetting records the session and clears the save.
  t.startGame();
  runtime.window.MathTower.flushSave();
  assert.ok(runtime.ofType('saveRun').pop());
  runtime.window.MathTower.resetGame();
  assert.equal(t.state().running, false);
  assert.equal(t.state().gold, 130);
  assert.equal(t.state().hearts, 15);
  assert.equal(t.towers().length, 0);
  assert.equal(runtime.elements.get('startOverlay').classList.contains('hidden'), false,
    'start overlay visible again');
  assert.ok(runtime.ofType('saveRun').pop().cleared, 'reset clears the save');
  assert.equal(runtime.ofType('sessionSummary').length >= 2, true, 'both sessions summarized');
});

test('setTopicReset refreshes the question pool without touching the battlefield', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.selectBuild('arrow');
  t.tapTile(1, 2);
  assert.equal(t.payBuild(), true);

  runtime.window.MathTower.enqueueQuestions([makeQuestion()]);
  runtime.window.MathTower.setTopicReset({
    questions: [makeQuestion({
      id: 'q9', topicId: 'rechenstrich', topicTitle: 'Rechenstrich', topicEmoji: '✏️',
      prompt: '250 + 175 = ?', options: ['425', '325', '435'], correctLane: 0
    })]
  });
  assert.equal(t.state().queueLength, 1, 'pool replaced');
  assert.equal(t.towers().length, 1, 'battlefield untouched');

  t.openGold();
  assert.match(runtime.elements.get('qPrompt').textContent, /250 \+ 175/);
  runtime.elements.get('ans0').click();
  const result = runtime.messages.filter((message) => message.type === 'mathResult').pop();
  assert.equal(result.topicId, 'rechenstrich');
});

test('configure without a save resets a started run and summarizes it', () => {
  const runtime = createRuntime();
  const t = runtime.window.MathTower._test;
  t.startGame();
  t.startWave();
  runtime.advanceFrames(60);

  runtime.window.MathTower.configure({ name: 'Neu', savedRun: null });
  const state = t.state();
  assert.equal(state.running, false);
  assert.equal(state.waveActive, false);
  assert.equal(runtime.elements.get('startOverlay').classList.contains('hidden'), false,
    'start overlay visible after profile switch');
  assert.equal(runtime.ofType('sessionSummary').length, 1, 'half-played session recorded');
  assert.ok(runtime.ofType('saveRun').pop().cleared, 'stale save cleared for the new child');
});

test('baked sprites replace procedural drawing when Image is available', () => {
  const runtime = createRuntime({ withSprites: true });
  const t = runtime.window.MathTower._test;
  t.startGame();
  runtime.advanceFrames(3);
  assert.ok(runtime.drawCalls.some((c) => c.name === 'assets/sprites/castle.png'), 'castle sprite drawn');
  t.selectBuild('arrow');
  t.tapTile(1, 2);
  assert.equal(t.payBuild(), true);
  runtime.advanceFrames(3);
  assert.ok(runtime.drawCalls.some((c) => c.name === 'assets/sprites/tower_arrow_1.png'),
            'arrow tower level-1 sprite drawn');
  t.upgradePaid(1, 2);
  runtime.advanceFrames(3);
  assert.ok(runtime.drawCalls.some((c) => c.name === 'assets/sprites/tower_arrow_2.png'),
            'arrow tower level-2 sprite drawn after upgrade');
});