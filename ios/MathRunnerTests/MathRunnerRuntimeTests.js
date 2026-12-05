const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');

const gameScript = fs.readFileSync(
  path.join(__dirname, '..', 'MathRunner', 'game.js'),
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

function createElement(id) {
  const handlers = new Map();
  return {
    id,
    textContent: '',
    innerHTML: '',
    style: {},
    className: '',
    classList: createClassList(id.endsWith('Overlay') ? ['hidden'] : []),
    appendChild() {},
    addEventListener(name, handler) {
      handlers.set(name, handler);
    },
    click() {
      const handler = handlers.get('click');
      if (handler) {
        handler({});
      }
    },
    getAttribute() {
      return null;
    }
  };
}

function createCanvasContext() {
  return {
    beginPath() {},
    moveTo() {},
    lineTo() {},
    quadraticCurveTo() {},
    closePath() {},
    fill() {},
    stroke() {},
    clearRect() {},
    fillText() {},
    measureText(text) {
      return { width: String(text).length * 10 };
    },
    createLinearGradient() {
      return { addColorStop() {} };
    }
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
  }

  class Color {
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
    }
  }

  class Mesh extends Node {
    constructor(geometry, material) {
      super();
      this.geometry = geometry;
      this.material = material;
    }
  }

  class Geometry {
    rotateX() {}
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
    lookAt() {}
    updateProjectionMatrix() {}
  }

  class InstancedMesh extends Mesh {
    constructor(geometry, material) {
      super(geometry, material);
      this.instanceMatrix = { needsUpdate: false };
    }
    setMatrixAt() {}
  }

  class Object3D extends Node {
    constructor() {
      super();
      this.matrix = {};
    }
    updateMatrix() {}
  }

  return {
    Scene: Node,
    Color,
    Fog: class {},
    PerspectiveCamera: Camera,
    WebGLRenderer: Renderer,
    HemisphereLight: Node,
    DirectionalLight: Node,
    Mesh,
    Group: Node,
    InstancedMesh,
    Object3D,
    Vector3: Vector,
    CanvasTexture: class {
      constructor() {
        this.needsUpdate = false;
      }
    },
    BoxGeometry: Geometry,
    PlaneGeometry: Geometry,
    SphereGeometry: Geometry,
    CircleGeometry: Geometry,
    CylinderGeometry: Geometry,
    ConeGeometry: Geometry,
    MeshLambertMaterial: Material,
    MeshBasicMaterial: Material
  };
}

function createRuntime() {
  let now = 0;
  let nextFrame = null;
  let timeoutID = 0;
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
      const element = createElement(tag);
      if (tag === 'canvas') {
        element.getContext = () => createCanvasContext();
      }
      return element;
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
        mathRunner: {
          postMessage(message) {
            messages.push({
              ...message,
              mathRunnerExposed: typeof window.MathRunner === 'object'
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
    setTimeout() {
      timeoutID += 1;
      return timeoutID;
    },
    clearTimeout() {},
    console: { log() {} }
  });
  vm.runInContext('Math.random = function () { return 0.5; };', context);
  vm.runInContext(gameScript, context, { filename: 'game.js' });

  return {
    messages,
    elements,
    window,
    advanceFrames(count) {
      for (let i = 0; i < count; i += 1) {
        assert.equal(typeof nextFrame, 'function', 'animation frame should be scheduled');
        const frame = nextFrame;
        nextFrame = null;
        now += 1000 / 60;
        frame(now);
      }
    }
  };
}

test('boots, exposes bridge API, and sends ready', () => {
  const runtime = createRuntime();

  assert.equal(typeof runtime.window.MathRunner.configure, 'function');
  assert.equal(typeof runtime.window.MathRunner.enqueueQuestions, 'function');
  assert.ok(runtime.messages.some((message) =>
    message.type === 'ready' && message.mathRunnerExposed
  ));
});

test('starts after early pause request and survives first gate gameplay', () => {
  const runtime = createRuntime();
  const pauseOverlay = runtime.elements.get('pauseOverlay');
  runtime.window.MathRunner.setPaused(true);
  assert.equal(pauseOverlay.classList.contains('hidden'), true);
  runtime.elements.get('startBtn').click();
  runtime.window.MathRunner.enqueueQuestions([{
    id: 1,
    topicId: 'zahlendiktat',
    prompt: '1 + 1 = ?',
    options: ['2', '3', '4'],
    correctLane: 1
  }]);

  runtime.advanceFrames(480);

  assert.equal(pauseOverlay.classList.contains('hidden'), true);
  assert.ok(runtime.messages.some((message) =>
    message.type === 'gateResult' && message.correct
  ));
  assert.equal(runtime.messages.some((message) => message.type === 'error'), false);
});
