const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');

const gameScript = fs.readFileSync(
  path.join(__dirname, '..', 'MathCraft', 'game.js'),
  'utf8'
);

// Block ids used across the tests (mirror of B in game.js)
const B = {
  AIR: 0, GRASS: 1, DIRT: 2, STONE: 3, WOOD: 4, LEAVES: 5, SAND: 6,
  WATER: 7, PLANK: 8, BRICK: 9, GLASS: 10, GLOWSTONE: 11,
  COAL: 12, IRON: 13, GOLD: 14, DIAMOND: 15, PEDESTAL: 16
};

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
  'pauseOverlay', 'overOverlay', 'questionOverlay', 'feedbackCard',
  'craftPicker', 'refillPill', 'cancelBtn', 'goldRauschLine'
]);

function createElement(id) {
  const handlers = new Map();
  const queryCache = new Map();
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
    querySelector(selector) {
      if (!queryCache.has(selector)) {
        queryCache.set(selector, { textContent: '' });
      }
      return queryCache.get(selector);
    },
    getContext() {
      return createCanvasContext();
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

function createCanvasContext() {
  return {
    fillStyle: '',
    strokeStyle: '',
    lineWidth: 1,
    font: '',
    textAlign: '',
    textBaseline: '',
    imageSmoothingEnabled: true,
    fillRect() {},
    strokeRect() {},
    clearRect() {},
    drawImage() {},
    fillText() {},
    beginPath() {},
    moveTo() {},
    lineTo() {},
    closePath() {},
    fill() {},
    stroke() {}
  };
}

function createThreeStub() {
  class Vector {
    constructor(x = 0, y = 0, z = 0) {
      this.set(x, y, z);
    }
    set(x, y, z) {
      this.x = x;
      this.y = y;
      this.z = z;
      return this;
    }
  }

  class Node {
    constructor() {
      this.position = new Vector();
      this.rotation = new Vector();
      this.scale = new Vector(1, 1, 1);
      this.visible = true;
      this.children = [];
    }
    add(...children) {
      this.children.push(...children);
    }
    remove(child) {
      const index = this.children.indexOf(child);
      if (index >= 0) this.children.splice(index, 1);
    }
    lookAt() {}
  }

  class Color {
    constructor(value) {
      this.value = value;
    }
    set(value) {
      this.value = value;
      return this;
    }
    setHex(value) {
      this.value = value;
      return this;
    }
  }

  class Material {
    constructor(options = {}) {
      this.color = new Color().set(options.color);
      this.map = options.map || null;
    }
    dispose() {}
  }

  class Geometry {
    setAttribute() {}
    setIndex() {}
    computeBoundingSphere() {}
    dispose() {}
  }

  class Mesh extends Node {
    constructor(geometry, material) {
      super();
      this.geometry = geometry;
      this.material = material;
    }
  }

  class Sprite extends Node {
    constructor(material) {
      super();
      this.material = material;
    }
  }

  class Renderer {
    constructor() {
      this.domElement = {};
    }
    setPixelRatio() {}
    setSize() {}
    render() {}
  }

  class Camera extends Node {
    updateProjectionMatrix() {}
  }

  class Scene extends Node {
    constructor() {
      super();
      this.background = null;
      this.fog = null;
    }
  }

  return {
    REVISION: '149',
    NearestFilter: 1003,
    Scene,
    Color,
    Fog: class {
      constructor(color, near, far) {
        this.color = color;
        this.near = near;
        this.far = far;
      }
    },
    PerspectiveCamera: Camera,
    WebGLRenderer: Renderer,
    HemisphereLight: Node,
    DirectionalLight: Node,
    Mesh,
    Group: Node,
    Sprite,
    LineSegments: Mesh,
    Vector3: Vector,
    CanvasTexture: class {
      constructor(image) {
        this.image = image;
        this.needsUpdate = false;
      }
      dispose() {}
    },
    BufferAttribute: class {
      constructor(array, itemSize) {
        this.array = array;
        this.itemSize = itemSize;
      }
    },
    BoxGeometry: Geometry,
    EdgesGeometry: Geometry,
    BufferGeometry: Geometry,
    MeshLambertMaterial: Material,
    MeshBasicMaterial: Material,
    LineBasicMaterial: Material,
    SpriteMaterial: Material
  };
}

function createRuntime() {
  let now = 0;
  let nextFrame = null;
  let timeoutID = 0;
  const timeouts = new Map();
  const messages = [];
  const elements = new Map();
  const windowListeners = new Map();
  const body = createElement('body');
  const document = {
    body,
    hidden: false,
    getElementById(id) {
      if (!elements.has(id)) {
        elements.set(id, createElement(id));
      }
      return elements.get(id);
    },
    createElement(tag) {
      return createElement(tag);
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
    },
    webkit: {
      messageHandlers: {
        mathCraft: {
          postMessage(message) {
            messages.push({
              ...message,
              mathCraftExposed: typeof window.MathCraft === 'object'
            });
          }
        }
      }
    }
  };

  const context = vm.createContext({
    THREE: createThreeStub(),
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
  // Deterministic gameplay: reward pool picks GLOWSTONE (+6), etc.
  vm.runInContext('Math.random = function () { return 0.5; };', context);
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
    advanceFrames(count) {
      for (let i = 0; i < count; i += 1) {
        assert.equal(typeof nextFrame, 'function', 'animation frame should be scheduled');
        const frame = nextFrame;
        nextFrame = null;
        now += 1000 / 60;
        frame(now);
        runDueTimeouts();
      }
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

const ORE_HIT = { x: 5, y: 2, z: 5, id: B.COAL, px: 5, py: 3, pz: 5 };

test('boots, exposes bridge API and test hook, and sends ready', () => {
  const runtime = createRuntime();

  for (const name of ['configure', 'enqueueQuestions', 'setTopicReset', 'setPaused', 'flushSave', 'resetWorld']) {
    assert.equal(typeof runtime.window.MathCraft[name], 'function', `MathCraft.${name} should be a function`);
  }
  assert.equal(typeof runtime.window.MathCraft._test, 'object', 'MathCraft._test hook present');
  assert.ok(runtime.messages.some((message) =>
    message.type === 'ready' && message.mathCraftExposed
  ));
  // Hotbar built with 8 slots
  assert.equal(runtime.elements.get('hotbar').children.length, 8);
});

test('pause lifecycle shows overlay, flushes the world save, and resumes', () => {
  const runtime = createRuntime();
  const pauseOverlay = runtime.elements.get('pauseOverlay');

  runtime.window.MathCraft.setPaused(true);
  assert.equal(pauseOverlay.classList.contains('hidden'), false, 'pause overlay visible');
  assert.equal(runtime.body.classList.contains('paused'), true);
  assert.ok(runtime.messages.some((message) => message.type === 'saveWorld'), 'pause flushes save');

  runtime.window.MathCraft.setPaused(false);
  assert.equal(pauseOverlay.classList.contains('hidden'), true);
  assert.equal(runtime.body.classList.contains('paused'), false);
});

test('saved world round-trips through configure and flushSave', () => {
  const runtime = createRuntime();
  const savedInventory = [];
  for (let i = 0; i < 8; i += 1) savedInventory.push({ id: B.AIR, count: 0 });
  savedInventory[0] = { id: B.PLANK, count: 5 };
  savedInventory[1] = { id: B.BRICK, count: 3 };

  runtime.window.MathCraft.configure({
    name: 'Chanuk',
    accentHex: '#2b6fd4',
    highContrast: false,
    highScore: 250,
    savedWorld: {
      seed: 777,
      edits: { '5,2,5': B.PLANK, '6,3,6': B.BRICK },
      inventory: savedInventory,
      playerPos: { x: 10, y: 5, z: 10 }
    }
  });

  runtime.window.MathCraft.flushSave();
  const save = runtime.messages.filter((message) => message.type === 'saveWorld').pop();
  assert.ok(save, 'flushSave emits saveWorld');
  assert.equal(save.seed, 777);
  assert.equal(save.edits['5,2,5'], B.PLANK);
  assert.equal(save.edits['6,3,6'], B.BRICK);
  assert.equal(save.inventory[0].count, 5);
  assert.equal(save.inventory[1].count, 3);
  assert.equal(save.playerPos.x, 10);
  assert.equal(runtime.elements.get('startName').textContent, 'Hallo Chanuk!');
});

test('correct math ore answer: HUD card, mathResult, ore shattered, reward blocks', () => {
  const runtime = createRuntime();
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('startBtn').click();
  runtime.advanceFrames(10);

  const state0 = runtime.window.MathCraft._test.state();
  assert.equal(state0.running, true);
  assert.equal(state0.mode, 'kreativ');
  assert.equal(state0.queueLength, 1, 'question queued, waiting for ore mining');

  runtime.window.MathCraft._test.startOreQuestion(ORE_HIT, B.COAL);
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 0, 'question pulled from queue');
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false);
  assert.match(runtime.elements.get('qPrompt').textContent, /458 000/);
  // HUD answer card shows the option text
  assert.equal(runtime.elements.get('ans1').querySelector('.val').textContent, '400 000 + 50 000 + 8 000');

  // answer via the middle HUD card (correctLane = 1)
  runtime.elements.get('ans1').click();

  const result = runtime.messages.find((message) => message.type === 'mathResult');
  assert.ok(result, 'mathResult sent');
  assert.equal(result.correct, true);
  assert.equal(result.topicId, 'zerlegen');
  assert.equal(result.oreTier, B.COAL);
  assert.equal(result.source, 'ore', 'additive source field for stats');
  assert.ok(result.seconds >= 0);
  assert.ok(runtime.messages.some((message) =>
    message.type === 'blockEvent' && message.action === 'mine'
  ));

  const state = runtime.window.MathCraft._test.state();
  assert.equal(state.oreCorrect, 1);
  assert.equal(state.score, 100);
  assert.equal(state.streak, 1);
  assert.equal(state.blocksMined, 1);
  assert.equal(runtime.elements.get('feedbackCard').classList.contains('hidden'), false, 'feedback shown');
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true, 'question closed');

  // ore removed → delta edit; reward: deterministic GLOWSTONE +6 onto slot 3 (lean starter 2 + 6)
  runtime.window.MathCraft.flushSave();
  const save = runtime.messages.filter((message) => message.type === 'saveWorld').pop();
  assert.equal(save.edits['5,2,5'], B.AIR);
  assert.equal(save.inventory[3].id, B.GLOWSTONE);
  assert.equal(save.inventory[3].count, 8);
});

test('wrong answer keeps the ore, and three wrong answers end the Abenteuer run', () => {
  const runtime = createRuntime();
  runtime.window.MathCraft._test.setMode('abenteuer');
  runtime.elements.get('startBtn').click();
  runtime.advanceFrames(10);

  const heartsLine = runtime.elements.get('heartsLine');
  assert.equal(heartsLine.textContent, '❤️❤️❤️');

  for (let attempt = 0; attempt < 3; attempt += 1) {
    runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
    runtime.window.MathCraft._test.startOreQuestion(ORE_HIT, B.COAL);
    // answer lane 0 while correctLane is 1 → wrong
    runtime.elements.get('ans0').click();
    runtime.advanceFrames(130); // let the 1.8 s feedback timer expire
    const state = runtime.window.MathCraft._test.state();
    if (attempt < 2) {
      assert.equal(state.hearts, 2 - attempt);
      assert.equal(state.over, false);
    } else {
      assert.equal(state.hearts, 0);
      assert.equal(state.over, true);
      assert.equal(state.running, false);
    }
  }

  assert.equal(heartsLine.textContent, '🖤🖤🖤');
  assert.equal(runtime.elements.get('overOverlay').classList.contains('hidden'), false);
  const summary = runtime.messages.find((message) => message.type === 'sessionSummary');
  assert.ok(summary, 'sessionSummary on game over');
  assert.equal(summary.oresSolved, 0);
  assert.equal(summary.totalPrompts, 3);
  assert.equal(runtime.messages.some((message) => message.type === 'error'), false);
});

test('resetWorld generates a fresh island and closes out the old run', () => {
  const runtime = createRuntime();
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('startBtn').click();
  runtime.window.MathCraft._test.startOreQuestion(ORE_HIT, B.COAL);
  runtime.elements.get('ans1').click();
  runtime.advanceFrames(130);

  runtime.window.MathCraft.resetWorld(4242);
  const save = runtime.messages.filter((message) => message.type === 'saveWorld').pop();
  assert.equal(save.seed, 4242);
  assert.equal(Object.keys(save.edits).length, 0, 'delta map cleared on a new world');

  const state = runtime.window.MathCraft._test.state();
  assert.equal(state.over, false);
  assert.equal(state.running, true);
  assert.equal(state.oreCorrect, 0);
  assert.equal(state.score, 0);
  assert.equal(runtime.elements.get('overOverlay').classList.contains('hidden'), true);
  assert.ok(runtime.messages.some((message) => message.type === 'sessionSummary'), 'old run summarized');
});

test('480 frames of play stay stable without errors', () => {
  const runtime = createRuntime();
  runtime.elements.get('startBtn').click();
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.advanceFrames(480);

  assert.equal(runtime.messages.some((message) => message.type === 'error'), false);
  const player = runtime.window.MathCraft._test.player();
  assert.ok(Number.isFinite(player.x) && Number.isFinite(player.y) && Number.isFinite(player.z));
  assert.ok(player.x >= 0 && player.x <= 32);
  assert.ok(player.z >= 0 && player.z <= 32);
  assert.ok(player.y >= -6, 'player never falls out of the world');
});

test('exposed surface math ores are visible, with a guarantee near spawn', () => {
  const runtime = createRuntime();
  const targets = runtime.window.MathCraft._test.surfaceTargets();
  const ores = targets.filter((t) => t.kind === 'ore');
  assert.ok(ores.length >= 4, 'at least 4 exposed ores');
  for (const t of ores) {
    assert.equal(runtime.window.MathCraft._test.getBlock(t.x, t.y + 1, t.z), B.AIR, 'air above exposed ore');
    const id = runtime.window.MathCraft._test.getBlock(t.x, t.y, t.z);
    assert.ok(id >= B.COAL && id <= B.DIAMOND, 'target column holds an ore');
  }
  const player = runtime.window.MathCraft._test.player();
  const near = ores.some((t) => {
    const dx = t.x + 0.5 - player.x;
    const dz = t.z + 0.5 - player.z;
    return Math.sqrt(dx * dx + dz * dz) <= 8;
  });
  assert.ok(near, 'at least one exposed ore within 8 blocks of spawn');
  // HUD compass shows the nearest target
  assert.match(runtime.elements.get('compassLine').textContent, /🧭/);
});

test('Werkbank bundle craft refills the hotbar after one correct answer', () => {
  const runtime = createRuntime();
  runtime.elements.get('startBtn').click();
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.window.MathCraft._test.chooseBundle(0); // Bretter-Paket
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 0, 'question pulled from queue');
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false, 'question card visible');
  runtime.elements.get('ans1').click(); // correctLane = 1

  const result = runtime.messages.find((message) => message.type === 'mathResult');
  assert.ok(result, 'mathResult sent');
  assert.equal(result.correct, true);
  assert.equal(result.source, 'craft');
  assert.equal(result.oreTier, null, 'no ore tier for craft questions');

  const slot = runtime.window.MathCraft._test.inventorySlot(0);
  assert.equal(slot.id, B.PLANK);
  assert.equal(slot.count, 8 + 12, 'lean starter 8 + bundle 12');
  assert.equal(runtime.window.MathCraft._test.state().blocksMined, 0, 'no ore was touched');
});

test('empty hotbar slot shows the refill pill; one tap answers +10 blocks', () => {
  const runtime = createRuntime();
  runtime.elements.get('startBtn').click();
  // slots 4..7 start empty with the lean starter bag
  assert.equal(runtime.window.MathCraft._test.inventorySlot(4).count, 0);
  runtime.window.MathCraft._test.selectSlot(4); // kid taps the empty slot
  assert.equal(runtime.window.MathCraft._test.placeEmptyRefill(), true, 'refill pill shown');
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 0, 'no question yet');

  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.window.MathCraft._test.tapRefill();
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 0, 'question pulled from queue');
  runtime.elements.get('ans1').click();

  const slot = runtime.window.MathCraft._test.inventorySlot(4);
  assert.equal(slot.id, B.PLANK, 'empty slot defaults to planks');
  assert.equal(slot.count, 10, '+10 blocks for one correct answer');
  assert.equal(runtime.elements.get('refillPill').classList.contains('hidden'), true, 'pill hidden after tap');
});

test('early prefetch fires when the queue drops to 4 or fewer', () => {
  const runtime = createRuntime();
  const five = [makeQuestion(), makeQuestion(), makeQuestion(), makeQuestion(), makeQuestion()];
  runtime.window.MathCraft.enqueueQuestions(five);
  runtime.window.MathCraft._test.startOreQuestion(ORE_HIT, B.COAL);
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 4);
  const requests = runtime.messages.filter((message) => message.type === 'requestQuestions');
  assert.ok(requests.length >= 1, 'prefetch fired when queue hit 4');
});

test('a trigger with an empty queue waits for questions and auto-opens — never drops a tap', () => {
  const runtime = createRuntime();
  runtime.elements.get('startBtn').click();
  // no questions queued yet
  runtime.window.MathCraft._test.chooseBundle(1); // Ziegel-Paket
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 0);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true, 'no question yet');
  assert.ok(runtime.messages.some((message) => message.type === 'requestQuestions'), 'requested a batch');

  // Swift answers with a batch → the waiting trigger opens automatically
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false, 'auto-opened');
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 0);
});

test('a second trigger cannot replace a pending craft reward while questions load', () => {
  const runtime = createRuntime();
  runtime.elements.get('startBtn').click();

  runtime.window.MathCraft._test.chooseBundle(0); // first request: planks
  runtime.window.MathCraft._test.chooseBundle(1); // queued request must not replace it
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.elements.get('ans1').click();

  assert.equal(runtime.window.MathCraft._test.inventorySlot(0).count, 8 + 12);
  assert.equal(runtime.window.MathCraft._test.inventorySlot(1).count, 4);
});

test('correct craft reward autosaves updated inventory', () => {
  const runtime = createRuntime();
  runtime.elements.get('startBtn').click();
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.window.MathCraft._test.chooseBundle(0);
  runtime.elements.get('ans1').click();
  runtime.advanceFrames(310);

  const save = runtime.messages.find((message) => message.type === 'saveWorld');
  assert.ok(save, 'craft reward schedules a world save');
  assert.equal(save.inventory[0].count, 8 + 12);
});

test('blueprint pedestals: plans exist, one question stamps one layer', () => {
  const runtime = createRuntime();
  const plans = runtime.window.MathCraft._test.blueprintInfo();
  assert.ok(plans.length >= 2, 'at least 2 blueprints');
  assert.ok(plans.length <= 3, 'at most 3 blueprints');
  for (const p of plans) {
    assert.equal(p.built, 0, 'nothing built yet — ' + JSON.stringify(p));
    assert.ok(p.layerCount >= 3 && p.layerCount <= 5, 'layer count in range');
    assert.equal(
      runtime.window.MathCraft._test.getBlock(p.pos.x, p.pos.y, p.pos.z),
      B.PEDESTAL,
      'pedestal block at plan pos'
    );
  }
  // pedestals are visible surface targets (compass/beacon)
  const targets = runtime.window.MathCraft._test.surfaceTargets();
  assert.ok(targets.some((t) => t.kind === 'plan'), 'pedestals are surface targets');

  // tap the first pedestal → 1 question → correct → layer 0 stamped
  const first = plans[0];
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.window.MathCraft._test.startBlueprintQuestion(first.key);
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 0, 'question pulled');
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false);
  runtime.elements.get('ans1').click();
  runtime.advanceFrames(130); // let the feedback timer close the question

  const result = runtime.messages.find((m) => m.type === 'mathResult');
  assert.ok(result, 'mathResult sent');
  assert.equal(result.correct, true);
  assert.equal(result.source, 'blueprint');

  const after = runtime.window.MathCraft._test.blueprintInfo();
  const fp = after.find((p) => p.key === first.key);
  assert.equal(fp.built, 1, 'layer 0 stamped');
  const marker = fp.layerMarkers[0];
  assert.notEqual(
    runtime.window.MathCraft._test.getBlock(marker[0], marker[1], marker[2]),
    B.AIR,
    'marker block placed'
  );

  // second tap stamps the next layer
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.window.MathCraft._test.startBlueprintQuestion(first.key);
  runtime.elements.get('ans1').click();
  runtime.advanceFrames(130);
  assert.equal(
    runtime.window.MathCraft._test.blueprintInfo().find((p) => p.key === first.key).built,
    2,
    'layer 1 stamped'
  );
});

test('a completed blueprint offers no further question', () => {
  const runtime = createRuntime();
  const plans = runtime.window.MathCraft._test.blueprintInfo();
  const first = plans[0];
  // stamp every layer of the first plan
  for (let i = 0; i < first.layerCount; i += 1) {
    runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
    runtime.window.MathCraft._test.startBlueprintQuestion(first.key);
    runtime.elements.get('ans1').click();
    runtime.advanceFrames(130); // feedback timer closes the question
  }
  assert.equal(
    runtime.window.MathCraft._test.blueprintInfo().find((p) => p.key === first.key).built,
    first.layerCount,
    'all layers stamped'
  );
  // tapping the finished pedestal again → friendly toast, no question, queue untouched
  runtime.window.MathCraft._test.startBlueprintQuestion(first.key);
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 0, 'no question consumed');
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true, 'no prompt opened');
  assert.equal(runtime.elements.get('feedbackCard').classList.contains('hidden'), false, 'toast shown');
});
test('Abenteuer: tapping a slime starts a duel; a correct answer zaps it', () => {
  const runtime = createRuntime();
  runtime.window.MathCraft._test.setMode('abenteuer');
  runtime.elements.get('startBtn').click();
  runtime.advanceFrames(10);
  assert.equal(runtime.window.MathCraft._test.state().slimes, 3, 'three slimes spawned');

  // duel the first slime
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  assert.equal(runtime.window.MathCraft._test.duelSlimeAt(0), true);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false);
  runtime.elements.get('ans1').click();
  runtime.advanceFrames(130);

  const result = runtime.messages.find((m) => m.type === 'mathResult');
  assert.ok(result, 'mathResult sent');
  assert.equal(result.correct, true);
  assert.equal(result.source, 'slime');
  assert.equal(runtime.window.MathCraft._test.state().slimes, 2, 'slime zapped');

  // reward: +4 glowstone in the hotbar
  let glow = 0;
  for (let i = 0; i < 8; i += 1) {
    const slot = runtime.window.MathCraft._test.inventorySlot(i);
    if (slot.id === B.GLOWSTONE) glow += slot.count;
  }
  assert.ok(glow >= 4, 'glowstone reward granted');
  // duel score bonus on top of the answer score
  assert.ok(runtime.window.MathCraft._test.state().score >= 250, 'duel score added');
});

test('3-streak Gold-Rausch doubles craft bundles and mined drops for 30 s', () => {
  const runtime = createRuntime();
  runtime.elements.get('startBtn').click();
  runtime.advanceFrames(10);

  // three correct answers in a row (craft bundles) → streak 3 → Gold-Rausch
  for (let i = 0; i < 3; i += 1) {
    runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
    runtime.window.MathCraft._test.chooseBundle(0);
    runtime.elements.get('ans1').click();
    runtime.advanceFrames(130);
  }
  const state = runtime.window.MathCraft._test.state();
  assert.equal(state.streak, 3);
  assert.ok(state.goldRausch > 25 && state.goldRausch <= 30, 'Gold-Rausch active: ' + state.goldRausch);
  assert.equal(runtime.elements.get('goldRauschLine').classList.contains('hidden'), false, 'pill visible');

  // 4th bundle during Gold-Rausch → +24 instead of +12
  const countPlanks = () => {
    let total = 0;
    for (let i = 0; i < 8; i += 1) {
      const slot = runtime.window.MathCraft._test.inventorySlot(i);
      if (slot.id === B.PLANK) total += slot.count;
    }
    return total;
  };
  const plankBefore = countPlanks();
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.window.MathCraft._test.chooseBundle(0);
  runtime.elements.get('ans1').click();
  runtime.advanceFrames(130);
  assert.equal(countPlanks() - plankBefore, 24, 'bundle doubled during Gold-Rausch');

  // mined blocks drop ×2 during Gold-Rausch (find stone at y=1)
  let stonePos = null;
  for (let z = 2; z < 30 && !stonePos; z += 1) {
    for (let x = 2; x < 30; x += 1) {
      if (runtime.window.MathCraft._test.getBlock(x, 1, z) === B.STONE) { stonePos = [x, z]; break; }
    }
  }
  assert.ok(stonePos, 'a stone block exists at y=1');
  const countStone = () => {
    let total = 0;
    for (let i = 0; i < 8; i += 1) {
      const slot = runtime.window.MathCraft._test.inventorySlot(i);
      if (slot.id === B.STONE) total += slot.count;
    }
    return total;
  };
  const stoneBefore = countStone();
  assert.equal(runtime.window.MathCraft._test.mineAt(stonePos[0], 1, stonePos[1]), true);
  assert.equal(countStone() - stoneBefore, 2, 'mined drop doubled');
});

test('Kreativ cancel button dismisses the question; Abenteuer hides it', () => {
  const runtime = createRuntime();

  // Kreativ: cancel is offered, question returns to the queue, no score change
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.window.MathCraft._test.chooseBundle(0);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false);
  assert.equal(runtime.elements.get('cancelBtn').classList.contains('hidden'), false, 'cancel visible in Kreativ');

  const scoreBefore = runtime.window.MathCraft._test.state().score;
  runtime.elements.get('cancelBtn').click();
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), true, 'overlay closed');
  assert.equal(runtime.window.MathCraft._test.state().queueLength, 1, 'question returned to queue');
  assert.equal(runtime.window.MathCraft._test.state().score, scoreBefore, 'no score change');

  // tapping again re-opens the same question
  runtime.window.MathCraft._test.chooseBundle(0);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false, 're-opened');
  runtime.elements.get('ans1').click();
  runtime.advanceFrames(130);

  // Abenteuer: no cancel button — hearts cannot be dodged
  runtime.window.MathCraft._test.setMode('abenteuer');
  runtime.window.MathCraft.enqueueQuestions([makeQuestion()]);
  runtime.window.MathCraft._test.chooseBundle(0);
  assert.equal(runtime.elements.get('questionOverlay').classList.contains('hidden'), false);
  assert.equal(runtime.elements.get('cancelBtn').classList.contains('hidden'), true, 'cancel hidden in Abenteuer');
});

test('chunk face winding: every face triangle faces outward (no invisible/transparent faces)', () => {
  const runtime = createRuntime();
  const faces = runtime.window.MathCraft._test.faces;
  assert.equal(faces.length, 6);
  const cross = (a, b) => [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0]
  ];
  const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
  const same = (a, b) => a[0] === b[0] && a[1] === b[1] && a[2] === b[2];
  faces.forEach((f, i) => {
    const [c0, c1, c2, c3] = f.corners;
    // mesher emits triangles (c0,c1,c2) and (c2,c1,c3) — both must be CCW
    // around the outward normal, otherwise Three.js back-face-culls them.
    assert.ok(same(cross(sub(c1, c0), sub(c2, c0)), f.dir), 'face ' + i + ' triangle 1 winding');
    assert.ok(same(cross(sub(c1, c2), sub(c3, c2)), f.dir), 'face ' + i + ' triangle 2 winding');
  });
});
