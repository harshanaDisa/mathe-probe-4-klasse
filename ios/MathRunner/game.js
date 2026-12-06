/*
 * Mathe-Runner — Three.js endless runner for the Matheprobe Trainer iOS app.
 *
 * The child runs along a 3-lane track. Math question gates approach with one
 * answer panel per lane; swiping into the correct lane scores points, coins,
 * hearts, combos and stars. All progress messaging goes through the
 * `mathRunner` WKScriptMessageHandler (Swift side) — this file never touches
 * storage itself.
 *
 * Loaded offline inside a WKWebView together with three.min.js (r149 UMD).
 */
(function () {
  'use strict';

  // ============================================================
  // Bridge to Swift
  // ============================================================
  var bridge = (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.mathRunner) || null;

  function send(type, extra) {
    var msg = { type: type };
    if (extra) { for (var k in extra) { msg[k] = extra[k]; } }
    if (bridge) {
      bridge.postMessage(msg);
    } else {
      console.log('[MathRunner offline]', msg);
    }
  }

  window.addEventListener('error', function (e) {
    send('error', { message: String(e.message || 'unbekannter Fehler') });
  });

  function nowSec() { return performance.now() / 1000; }

  // ============================================================
  // DOM references
  // ============================================================
  function $(id) { return document.getElementById(id); }
  var topicLineEl = $('topicLine');
  var promptTextEl = $('promptText');
  var optionsLineEl = $('optionsLine');
  var heartsEl = $('hearts');
  var scoreValEl = $('scoreVal');
  var comboBoxEl = $('comboBox');
  var comboValEl = $('comboVal');
  var starValEl = $('starVal');
  var feedbackEl = $('feedbackCard');
  var startOverlay = $('startOverlay');
  var pauseOverlay = $('pauseOverlay');
  var overOverlay = $('overOverlay');
  var runnerLineEl = $('runnerLine');

  // ============================================================
  // Config + question queue (fed by Swift)
  // ============================================================
  var config = {
    name: 'Chanuk',
    avatar: '🦊',
    accentHex: '#2563eb',
    highContrast: false,
    highScore: 0
  };
  var questionQueue = [];
  var currentQuestion = null;
  var topicLabel = 'Alle Themen (Mix)';

  function normalizeQ(q) {
    return {
      id: q.id || 0,
      topicId: q.topicId || 'zahlendiktat',
      topicTitle: q.topicTitle || '',
      topicEmoji: q.topicEmoji || '🔢',
      prompt: q.prompt || '',
      options: (q.options || ['0', '1', '2']).map(String),
      correctLane: Math.max(0, Math.min(2, q.correctLane | 0)),
      hint: q.hint || ''
    };
  }

  // ============================================================
  // Constants + run state
  // ============================================================
  var LANES = [-3.2, 0, 3.2];
  var GATE_SPAWN_Z = -150;
  var RECYCLE_Z = 10;
  var SPEEDS = { slow: 7.5, normal: 5.5, fast: 4.0 }; // seconds per gate
  var speedKey = 'normal';
  var gateSeconds = SPEEDS[speedKey];
  var worldSpeed = 150 / gateSeconds; // track units per second

  var running = false;
  var paused = false;
  var over = false;
  var hearts = 3;
  var score = 0;
  var combo = 0;
  var bestCombo = 0;
  var starsEarned = 0;
  var correctCount = 0;
  var totalGates = 0;
  var coinsThisRun = 0;
  var gateShownAt = 0;
  var slowmoUntil = 0;
  var gameOverPending = 0;
  var feedbackTimer = null;

  // ============================================================
  // Three.js scene
  // ============================================================
  var scene = new THREE.Scene();
  scene.background = new THREE.Color(0x5cc8ff);
  scene.fog = new THREE.Fog(0x5cc8ff, 60, 200);

  var camera = new THREE.PerspectiveCamera(62, window.innerWidth / window.innerHeight, 0.1, 240);
  camera.position.set(0, 5.4, 7.8);

  var renderer = new THREE.WebGLRenderer({ antialias: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.setSize(window.innerWidth, window.innerHeight);
  document.body.appendChild(renderer.domElement);

  scene.add(new THREE.HemisphereLight(0xffffff, 0x8899aa, 1.0));
  var dirLight = new THREE.DirectionalLight(0xffffff, 0.9);
  dirLight.position.set(-6, 12, 6);
  scene.add(dirLight);

  // ---------- static world (no scroll needed: uniform geometry) ----------
  var ground = new THREE.Mesh(
    new THREE.PlaneGeometry(500, 500),
    new THREE.MeshLambertMaterial({ color: 0x7ec850 })
  );
  ground.rotation.x = -Math.PI / 2;
  ground.position.y = -0.32;
  ground.position.z = -140;
  scene.add(ground);

  var ballast = new THREE.Mesh(
    new THREE.BoxGeometry(11.5, 0.3, 400),
    new THREE.MeshLambertMaterial({ color: 0x5b6472 })
  );
  ballast.position.set(0, -0.15, -140);
  scene.add(ballast);

  var railMat = new THREE.MeshLambertMaterial({ color: 0xb9c0cc });
  var railGeo = new THREE.BoxGeometry(0.1, 0.1, 400);
  for (var li = 0; li < 3; li++) {
    for (var s = -1; s <= 1; s += 2) {
      var rail = new THREE.Mesh(railGeo, railMat);
      rail.position.set(LANES[li] + s * 0.6, 0.02, -140);
      scene.add(rail);
    }
  }

  // ---------- scrolling sleepers (one InstancedMesh = 1 draw call) ----------
  var TIE_SPACING = 4.5;
  var TIE_PER_LANE = 44;
  var tieGeo = new THREE.BoxGeometry(1.7, 0.12, 0.6);
  var tieMat = new THREE.MeshLambertMaterial({ color: 0x8b5e34 });
  var ties = new THREE.InstancedMesh(tieGeo, tieMat, 3 * TIE_PER_LANE);
  ties.frustumCulled = false;
  scene.add(ties);
  var tieBaseZ = [];
  var tieOffset = 0;
  var tieDummy = new THREE.Object3D();
  for (var tl = 0; tl < 3; tl++) {
    for (var tk = 0; tk < TIE_PER_LANE; tk++) {
      tieBaseZ.push({ lane: tl, z: -190 + tk * TIE_SPACING });
    }
  }
  function updateTies(dt) {
    tieOffset += worldSpeed * dt;
    if (tieOffset >= TIE_SPACING) { tieOffset -= TIE_SPACING; }
    for (var i = 0; i < tieBaseZ.length; i++) {
      var t = tieBaseZ[i];
      tieDummy.position.set(LANES[t.lane], 0.06, t.z + tieOffset);
      tieDummy.updateMatrix();
      ties.setMatrixAt(i, tieDummy.matrix);
    }
    ties.instanceMatrix.needsUpdate = true;
  }

  // ---------- side scenery pools ----------
  var BUILDING_COLORS = [0xffd6a5, 0xcaffbf, 0xffadad, 0xa0c4ff, 0xd7c4ff, 0xfdffb6];
  var buildings = [];
  var buildingGeo = new THREE.BoxGeometry(1, 1, 1);
  for (var bi = 0; bi < 18; bi++) {
    var bMat = new THREE.MeshLambertMaterial({ color: BUILDING_COLORS[bi % BUILDING_COLORS.length] });
    var b = new THREE.Mesh(buildingGeo, bMat);
    var side = bi % 2 === 0 ? -1 : 1;
    b.position.x = side * (9 + Math.random() * 7);
    b.scale.set(3 + Math.random() * 3, 4 + Math.random() * 10, 3 + Math.random() * 3);
    b.position.y = b.scale.y / 2;
    b.position.z = -180 + bi * 11;
    scene.add(b);
    buildings.push(b);
  }

  var trees = [];
  var trunkGeo = new THREE.CylinderGeometry(0.18, 0.24, 1.2, 8);
  var trunkMat = new THREE.MeshLambertMaterial({ color: 0x8b5e34 });
  var leafGeo = new THREE.ConeGeometry(1.1, 2.2, 8);
  var leafMat = new THREE.MeshLambertMaterial({ color: 0x3fa34d });
  for (var ti = 0; ti < 10; ti++) {
    var tree = new THREE.Group();
    var trunk = new THREE.Mesh(trunkGeo, trunkMat);
    trunk.position.y = 0.6;
    var leaf = new THREE.Mesh(leafGeo, leafMat);
    leaf.position.y = 2.2;
    tree.add(trunk);
    tree.add(leaf);
    tree.position.x = (ti % 2 === 0 ? -1 : 1) * (7.5 + Math.random() * 3);
    tree.position.z = -170 + ti * 19;
    scene.add(tree);
    trees.push(tree);
  }

  var arches = [];
  var archPillarGeo = new THREE.BoxGeometry(0.5, 7, 0.5);
  var archPillarMat = new THREE.MeshLambertMaterial({ color: 0x2b3a7a });
  var archBeamGeo = new THREE.BoxGeometry(15, 0.6, 0.7);
  for (var ai = 0; ai < 3; ai++) {
    var arch = new THREE.Group();
    var p1 = new THREE.Mesh(archPillarGeo, archPillarMat);
    p1.position.set(-7.2, 3.5, 0);
    var p2 = new THREE.Mesh(archPillarGeo, archPillarMat);
    p2.position.set(7.2, 3.5, 0);
    var beam = new THREE.Mesh(archBeamGeo, new THREE.MeshLambertMaterial({ color: ai % 2 === 0 ? 0xffcf33 : 0x35e0ff }));
    beam.position.y = 7;
    arch.add(p1); arch.add(p2); arch.add(beam);
    arch.position.z = -40 - ai * 66;
    scene.add(arch);
    arches.push(arch);
  }

  // ============================================================
  // Runner character
  // ============================================================
  var runner = new THREE.Group();
  var hoodieMat = new THREE.MeshLambertMaterial({ color: 0x2563eb });
  var skinMat = new THREE.MeshLambertMaterial({ color: 0xf2c49b });
  var shortsMat = new THREE.MeshLambertMaterial({ color: 0x243b6b });
  var shoeMat = new THREE.MeshLambertMaterial({ color: 0xffffff });

  var bodyMesh = new THREE.Mesh(new THREE.BoxGeometry(0.7, 0.8, 0.4), hoodieMat);
  bodyMesh.position.y = 1.2;
  runner.add(bodyMesh);

  var headMesh = new THREE.Mesh(new THREE.SphereGeometry(0.28, 16, 12), skinMat);
  headMesh.position.y = 1.85;
  runner.add(headMesh);

  var capMesh = new THREE.Mesh(new THREE.SphereGeometry(0.3, 16, 8, 0, Math.PI * 2, 0, Math.PI / 2), hoodieMat);
  capMesh.position.y = 1.95;
  runner.add(capMesh);

  var backpackMesh = new THREE.Mesh(new THREE.BoxGeometry(0.5, 0.5, 0.25), new THREE.MeshLambertMaterial({ color: 0x9b5de5 }));
  backpackMesh.position.set(0, 1.25, 0.32);
  runner.add(backpackMesh);

  var legGeo = new THREE.BoxGeometry(0.22, 0.7, 0.22);
  var legL = new THREE.Mesh(legGeo, shortsMat);
  legL.position.set(-0.18, 0.55, 0);
  var legR = new THREE.Mesh(legGeo, shortsMat);
  legR.position.set(0.18, 0.55, 0);
  runner.add(legL); runner.add(legR);

  var shoeGeo = new THREE.BoxGeometry(0.26, 0.14, 0.36);
  var shoeL = new THREE.Mesh(shoeGeo, shoeMat);
  shoeL.position.set(-0.18, 0.2, 0.05);
  var shoeR = new THREE.Mesh(shoeGeo, shoeMat);
  shoeR.position.set(0.18, 0.2, 0.05);
  runner.add(shoeL); runner.add(shoeR);

  var armGeo = new THREE.BoxGeometry(0.18, 0.6, 0.18);
  var armL = new THREE.Mesh(armGeo, hoodieMat);
  armL.position.set(-0.46, 1.25, 0);
  var armR = new THREE.Mesh(armGeo, hoodieMat);
  armR.position.set(0.46, 1.25, 0);
  runner.add(armL); runner.add(armR);

  runner.position.set(0, 0, 0);
  scene.add(runner);

  var blobShadow = new THREE.Mesh(
    new THREE.CircleGeometry(0.55, 20),
    new THREE.MeshBasicMaterial({ color: 0x000000, transparent: true, opacity: 0.28 })
  );
  blobShadow.rotation.x = -Math.PI / 2;
  blobShadow.position.y = 0.03;
  scene.add(blobShadow);

  // runner animation state
  var runnerLane = 1;
  var runnerX = 0;
  var runPhase = 0;
  var jump = { active: false, t: 0, dur: 0.55, h: 2.3 };
  var roll = { active: false, t: 0, dur: 0.5 };
  var stumble = { t: 0 };
  var celebration = { t: 0 };
  var runnerY = 0;

  function laneIndexOf(x) {
    return Math.max(0, Math.min(2, Math.round((x + 3.2) / 3.2)));
  }

  function moveLane(d) {
    if (!running || paused || over) { return; }
    runnerLane = Math.max(0, Math.min(2, runnerLane + d));
  }

  function startJump(h, dur) {
    if (jump.active) { return; }
    jump.active = true;
    jump.t = 0;
    jump.h = h || 2.3;
    jump.dur = dur || 0.55;
  }

  function startRoll() {
    if (roll.active) { return; }
    roll.active = true;
    roll.t = 0;
    if (jump.active) { jump.t = Math.max(jump.t, jump.dur - 0.12); } // fast-fall
  }

  function doStumble() {
    stumble.t = 0.6;
    combo = 0;
    updateHud();
  }

  function updateRunner(dt) {
    var targetX = LANES[runnerLane];
    runnerX += (targetX - runnerX) * Math.min(1, dt * 11);

    runPhase += dt * (5.5 + worldSpeed * 0.3);
    var swing = Math.sin(runPhase);

    // jump arc
    if (jump.active) {
      jump.t += dt;
      var p = Math.min(1, jump.t / jump.dur);
      runnerY = 4 * jump.h * p * (1 - p);
      if (p >= 1) { jump.active = false; runnerY = 0; }
    }

    // roll crouch
    var rollScale = 1;
    if (roll.active) {
      roll.t += dt;
      var rp = Math.min(1, roll.t / roll.dur);
      rollScale = 1 - 0.45 * Math.sin(Math.PI * rp);
      if (rp >= 1) { roll.active = false; }
    }

    // stumble wobble
    var wobble = 0;
    if (stumble.t > 0) {
      stumble.t -= dt;
      wobble = Math.sin(stumble.t * 25) * 0.3 * (stumble.t / 0.6);
    }

    // celebration: arms up briefly
    var armsUp = 0;
    if (celebration.t > 0) {
      celebration.t -= dt;
      armsUp = Math.min(1, celebration.t / 0.2);
    }

    runner.position.set(runnerX, runnerY + Math.abs(Math.sin(runPhase * 2)) * 0.06, 0);
    runner.scale.set(1, rollScale, 1);
    runner.rotation.z = wobble + (targetX - runnerX) * 0.08;
    runner.rotation.y = (targetX - runnerX) * 0.06;

    legL.rotation.x = swing * 0.85;
    legR.rotation.x = -swing * 0.85;
    shoeL.position.y = 0.2 + Math.max(0, swing) * 0.25;
    shoeR.position.y = 0.2 + Math.max(0, -swing) * 0.25;
    if (jump.active) {
      legL.rotation.x = 0.5;
      legR.rotation.x = -0.3;
    }
    armL.rotation.x = -swing * 0.6 - armsUp * 2.2;
    armR.rotation.x = swing * 0.6 - armsUp * 2.2;

    blobShadow.position.x = runnerX;
    var shScale = Math.max(0.5, 1 - runnerY / 3);
    blobShadow.scale.set(shScale, shScale, 1);
  }

  // ============================================================
  // Hazards: trains, barriers, coins
  // ============================================================
  var TRAIN_COLORS = [0xff5a5f, 0x2ec4b6, 0x9b5de5, 0xff9f1c, 0x3a86ff];
  var trains = [];
  var trainBodyGeo = new THREE.BoxGeometry(2.6, 2.6, 7);
  var trainRoofGeo = new THREE.BoxGeometry(2.4, 0.3, 6.8);
  var trainRoofMat = new THREE.MeshLambertMaterial({ color: 0x33333d });
  var windshieldGeo = new THREE.BoxGeometry(2.2, 1.0, 0.1);
  var windshieldMat = new THREE.MeshLambertMaterial({ color: 0x9adef5 });
  var headlightGeo = new THREE.BoxGeometry(0.3, 0.3, 0.1);
  var headlightMat = new THREE.MeshLambertMaterial({ color: 0xfff3b0, emissive: 0x665500 });

  for (var tri = 0; tri < 6; tri++) {
    var tMat = new THREE.MeshLambertMaterial({ color: TRAIN_COLORS[tri % TRAIN_COLORS.length] });
    var train = new THREE.Group();
    var tBody = new THREE.Mesh(trainBodyGeo, tMat);
    tBody.position.y = 1.3;
    var tRoof = new THREE.Mesh(trainRoofGeo, trainRoofMat);
    tRoof.position.y = 2.75;
    var tWind = new THREE.Mesh(windshieldGeo, windshieldMat);
    tWind.position.set(0, 1.9, 3.51);
    var tHl1 = new THREE.Mesh(headlightGeo, headlightMat);
    tHl1.position.set(-0.8, 0.5, 3.51);
    var tHl2 = new THREE.Mesh(headlightGeo, headlightMat);
    tHl2.position.set(0.8, 0.5, 3.51);
    train.add(tBody); train.add(tRoof); train.add(tWind); train.add(tHl1); train.add(tHl2);
    train.visible = false;
    scene.add(train);
    trains.push({ group: train, mat: tMat, baseColor: TRAIN_COLORS[tri % TRAIN_COLORS.length], active: false, lane: 0, hitCooldown: 0 });
  }

  var barriers = [];
  var boardGeo = new THREE.BoxGeometry(2.4, 0.5, 0.2);
  var boardMat = new THREE.MeshLambertMaterial({ color: 0xff5a5f });
  var stripeMat = new THREE.MeshLambertMaterial({ color: 0xffffff });
  var postGeo = new THREE.BoxGeometry(0.16, 0.75, 0.16);
  for (var bari = 0; bari < 8; bari++) {
    var bar = new THREE.Group();
    var board = new THREE.Mesh(boardGeo, boardMat);
    board.position.y = 0.75;
    var stripe = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.5, 0.22), stripeMat);
    stripe.position.y = 0.75;
    var post1 = new THREE.Mesh(postGeo, stripeMat);
    post1.position.set(-1.0, 0.375, 0);
    var post2 = new THREE.Mesh(postGeo, stripeMat);
    post2.position.set(1.0, 0.375, 0);
    bar.add(board); bar.add(stripe); bar.add(post1); bar.add(post2);
    bar.visible = false;
    scene.add(bar);
    barriers.push({ group: bar, active: false, lane: 0, hitCooldown: 0 });
  }

  var coins = [];
  var coinGeo = new THREE.CylinderGeometry(0.45, 0.45, 0.1, 16);
  coinGeo.rotateX(Math.PI / 2); // disc faces the runner
  var coinMat = new THREE.MeshLambertMaterial({ color: 0xffc933, emissive: 0x553f00 });
  for (var ci = 0; ci < 24; ci++) {
    var coin = new THREE.Mesh(coinGeo, coinMat);
    coin.visible = false;
    coin.position.y = 1.0;
    scene.add(coin);
    coins.push({ mesh: coin, active: false, lane: 0, phase: Math.random() * 6 });
  }

  function corridorBlocked() {
    return activeGate && !activeGate.resolved && activeGate.group.position.z < -8 && activeGate.group.position.z > -135;
  }

  function spawnObstacleCluster() {
    var r = Math.random();
    if (r < 0.55) {
      spawnTrain(Math.floor(Math.random() * 3));
    } else if (r < 0.85) {
      var l1 = Math.floor(Math.random() * 3);
      var l2 = (l1 + 1 + Math.floor(Math.random() * 2)) % 3;
      spawnTrain(l1);
      spawnTrain(l2);
    } else {
      var count = 1 + Math.floor(Math.random() * 3); // 1–3 jumpable barriers
      for (var i = 0; i < count; i++) {
        spawnBarrier(Math.floor(Math.random() * 3));
      }
    }
  }

  function spawnTrain(lane) {
    for (var i = 0; i < trains.length; i++) {
      var t = trains[i];
      if (!t.active) {
        t.active = true;
        t.lane = lane;
        t.hitCooldown = 0;
        t.group.position.set(LANES[lane], 0, -150 - Math.random() * 15);
        t.group.visible = true;
        return;
      }
    }
  }

  function spawnBarrier(lane) {
    for (var i = 0; i < barriers.length; i++) {
      var b = barriers[i];
      if (!b.active) {
        b.active = true;
        b.lane = lane;
        b.hitCooldown = 0;
        b.group.position.set(LANES[lane], 0, -150 - Math.random() * 15);
        b.group.visible = true;
        return;
      }
    }
  }

  function spawnCoins() {
    var lane = Math.floor(Math.random() * 3);
    var n = 3 + Math.floor(Math.random() * 3);
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < coins.length; j++) {
        var c = coins[j];
        if (!c.active) {
          c.active = true;
          c.lane = lane;
          c.mesh.position.set(LANES[lane], 1.0, -150 - i * 3);
          c.mesh.visible = true;
          break;
        }
      }
    }
  }

  var obstacleTimer = 1.6;
  var coinTimer = 1.0;

  function updateHazards(dt) {
    var myLane = laneIndexOf(runnerX);

    obstacleTimer -= dt;
    if (obstacleTimer <= 0) {
      if (corridorBlocked()) {
        obstacleTimer = 0.4; // wait until the gate is resolved / out of the corridor
      } else {
        spawnObstacleCluster();
        obstacleTimer = 1.2 + Math.random() * 1.0;
      }
    }
    coinTimer -= dt;
    if (coinTimer <= 0) {
      spawnCoins();
      coinTimer = 0.9 + Math.random() * 0.8;
    }

    var i, o;
    for (i = 0; i < trains.length; i++) {
      o = trains[i];
      if (!o.active) { continue; }
      o.group.position.z += worldSpeed * dt;
      if (o.hitCooldown > 0) { o.hitCooldown -= dt; }
      var z = o.group.position.z;
      if (o.lane === myLane && Math.abs(z) < 2.6 && o.hitCooldown <= 0) {
        o.hitCooldown = 1.2;
        doStumble();
      }
      if (z > RECYCLE_Z) {
        o.active = false;
        o.group.visible = false;
      }
    }
    for (i = 0; i < barriers.length; i++) {
      o = barriers[i];
      if (!o.active) { continue; }
      o.group.position.z += worldSpeed * dt;
      if (o.hitCooldown > 0) { o.hitCooldown -= dt; }
      z = o.group.position.z;
      if (o.lane === myLane && Math.abs(z) < 0.9 && o.hitCooldown <= 0 && runnerY < 0.9) {
        o.hitCooldown = 1.2;
        doStumble();
      }
      if (z > RECYCLE_Z) {
        o.active = false;
        o.group.visible = false;
      }
    }
    for (i = 0; i < coins.length; i++) {
      o = coins[i];
      if (!o.active) { continue; }
      o.mesh.position.z += worldSpeed * dt;
      o.mesh.rotation.y += dt * 3.5;
      o.mesh.position.y = 1.0 + Math.sin(nowSec() * 4 + o.phase) * 0.12;
      z = o.mesh.position.z;
      if (o.lane === myLane && Math.abs(z) < 1.1) {
        o.active = false;
        o.mesh.visible = false;
        score += 10;
        coinsThisRun++;
        send('coinCollected');
        updateHud();
      } else if (z > RECYCLE_Z) {
        o.active = false;
        o.mesh.visible = false;
      }
    }
  }

  // ============================================================
  // Math gates
  // ============================================================
  var gates = [];
  var activeGate = null;
  var gateTimer = 2.0;
  var panelW = 512, panelH = 256;

  function makeGate() {
    var group = new THREE.Group();
    var pillarGeo = new THREE.BoxGeometry(0.35, 5.6, 0.35);
    var pillarMat = new THREE.MeshLambertMaterial({ color: 0x2b3a7a });
    var p1 = new THREE.Mesh(pillarGeo, pillarMat);
    p1.position.set(-6.4, 2.8, 0);
    var p2 = new THREE.Mesh(pillarGeo, pillarMat);
    p2.position.set(6.4, 2.8, 0);
    var beam = new THREE.Mesh(new THREE.BoxGeometry(13.2, 0.55, 0.5), pillarMat);
    beam.position.y = 5.5;
    group.add(p1); group.add(p2); group.add(beam);

    var panels = [];
    for (var i = 0; i < 3; i++) {
      var canvas = document.createElement('canvas');
      canvas.width = panelW;
      canvas.height = panelH;
      var ctx = canvas.getContext('2d');
      var texture = new THREE.CanvasTexture(canvas);
      var mesh = new THREE.Mesh(
        new THREE.PlaneGeometry(2.9, 1.45),
        new THREE.MeshBasicMaterial({ map: texture })
      );
      mesh.position.set(LANES[i], 3.7, 0.01);
      group.add(mesh);
      panels.push({ canvas: canvas, ctx: ctx, texture: texture, mesh: mesh });
    }
    group.visible = false;
    scene.add(group);
    return { group: group, panels: panels, question: null, resolved: false, active: false };
  }

  for (var gi = 0; gi < 2; gi++) { gates.push(makeGate()); }

  function roundRectPath(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + w - r, y);
    ctx.quadraticCurveTo(x + w, y, x + w, y + r);
    ctx.lineTo(x + w, y + h - r);
    ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
    ctx.lineTo(x + r, y + h);
    ctx.quadraticCurveTo(x, y + h, x, y + h - r);
    ctx.lineTo(x, y + r);
    ctx.quadraticCurveTo(x, y, x + r, y);
    ctx.closePath();
  }

  function drawPanel(p, text, laneIdx) {
    var ctx = p.ctx;
    ctx.clearRect(0, 0, panelW, panelH);
    var g = ctx.createLinearGradient(0, 0, 0, panelH);
    g.addColorStop(0, '#1b2a6b');
    g.addColorStop(1, '#0b1238');
    ctx.fillStyle = g;
    roundRectPath(ctx, 8, 8, panelW - 16, panelH - 16, 26);
    ctx.fill();
    ctx.lineWidth = config.highContrast ? 14 : 10;
    ctx.strokeStyle = config.highContrast ? '#ffea00' : '#35e0ff';
    roundRectPath(ctx, 8, 8, panelW - 16, panelH - 16, 26);
    ctx.stroke();

    ctx.fillStyle = '#ffcf33';
    ctx.font = 'bold 34px system-ui, sans-serif';
    ctx.textAlign = 'left';
    ctx.textBaseline = 'middle';
    ctx.fillText(String(laneIdx + 1), 32, 52);

    // auto-fit the answer text
    var size = 96;
    ctx.font = 'bold ' + size + 'px "Arial Rounded MT Bold", system-ui, sans-serif';
    while (ctx.measureText(text).width > 440 && size > 36) {
      size -= 6;
      ctx.font = 'bold ' + size + 'px "Arial Rounded MT Bold", system-ui, sans-serif';
    }
    ctx.fillStyle = '#ffffff';
    ctx.textAlign = 'center';
    ctx.fillText(text, panelW / 2, panelH / 2 + 14);
    ctx.textAlign = 'left';
    p.texture.needsUpdate = true;
  }

  function renderGatePanels(gate) {
    var q = gate.question;
    for (var i = 0; i < 3; i++) {
      drawPanel(gate.panels[i], q.options[i], i);
    }
  }

  function acquireGate() {
    for (var i = 0; i < gates.length; i++) {
      if (!gates[i].active) { return gates[i]; }
    }
    return null;
  }

  function spawnGate() {
    if (questionQueue.length === 0) {
      send('requestQuestions');
      gateTimer = 0.6;
      return;
    }
    var gate = acquireGate();
    if (!gate) {
      gateTimer = 0.5;
      return;
    }
    gate.active = true;
    gate.resolved = false;
    gate.question = questionQueue.shift();
    gate.group.position.z = GATE_SPAWN_Z;
    gate.group.visible = true;
    renderGatePanels(gate);
    activeGate = gate;
    gateShownAt = nowSec();
    currentQuestion = gate.question;
    gateTimer = gateSeconds;
    updateHud();
  }

  function resolveGate(gate) {
    gate.resolved = true;
    totalGates++;
    var q = gate.question;
    var lane = laneIndexOf(runnerX);
    var correct = lane === q.correctLane;
    var seconds = Math.max(0, Math.round(nowSec() - gateShownAt));
    var streak = correct ? combo + 1 : 0;
    // Additive: questionId + chosen lane feed the Swift adaptive classifier.
    send('gateResult', { topicId: q.topicId, correct: correct, seconds: seconds, streak: streak,
                         questionId: q.id, chosen: q.options[lane] });

    if (correct) {
      combo++;
      if (combo > bestCombo) { bestCombo = combo; }
      score += 100 * combo;
      starsEarned++;
      correctCount++;
      burstParticles(gate, q.correctLane);
      celebration.t = 0.5;
      startJump(1.0, 0.45);
      showFeedback('good', 'Richtig! 🎉 +' + (100 * combo), 0.9);
    } else {
      hearts--;
      combo = 0;
      slowmoUntil = nowSec() + 1.8;
      showFeedback('bad', 'Richtig war: ' + q.options[q.correctLane] + ' — ' + q.hint, 1.8);
      if (hearts <= 0) { gameOverPending = 0.9; }
    }
    updateHud();
  }

  function updateGate(dt) {
    gateTimer -= dt;
    if (gateTimer <= 0) { spawnGate(); }

    for (var i = 0; i < gates.length; i++) {
      var gate = gates[i];
      if (!gate.active) { continue; }
      gate.group.position.z += worldSpeed * dt;
      if (!gate.resolved && gate.group.position.z >= -0.2) {
        resolveGate(gate);
      }
      if (gate.group.position.z > RECYCLE_Z - 1) {
        gate.active = false;
        gate.group.visible = false;
        if (activeGate === gate) { activeGate = null; }
      }
    }
  }

  // ============================================================
  // Particle bursts on correct answers
  // ============================================================
  var PARTICLE_COLORS = [0xffcf33, 0x35e0ff, 0xff5a8a, 0x7ce45a];
  var particleMats = PARTICLE_COLORS.map(function (c) { return new THREE.MeshBasicMaterial({ color: c }); });
  var particles = [];
  var particleGeo = new THREE.BoxGeometry(0.14, 0.14, 0.14);
  for (var pi = 0; pi < 60; pi++) {
    var pm = new THREE.Mesh(particleGeo, particleMats[0]);
    pm.visible = false;
    scene.add(pm);
    particles.push({ mesh: pm, active: false, vel: new THREE.Vector3(), life: 0, maxLife: 1 });
  }

  function burstParticles(gate, lane) {
    var spawned = 0;
    for (var i = 0; i < particles.length && spawned < 30; i++) {
      var p = particles[i];
      if (p.active) { continue; }
      p.active = true;
      spawned++;
      p.mesh.visible = true;
      p.mesh.material = particleMats[Math.floor(Math.random() * particleMats.length)];
      p.mesh.position.set(LANES[lane] + (Math.random() - 0.5) * 0.8, 3.7 + (Math.random() - 0.5) * 0.5, gate.group.position.z + 0.2);
      p.mesh.scale.set(1, 1, 1);
      p.vel.set((Math.random() - 0.5) * 8, 2 + Math.random() * 5, (Math.random() - 0.5) * 5);
      p.maxLife = 1.1;
      p.life = p.maxLife;
    }
  }

  function updateParticles(dt) {
    for (var i = 0; i < particles.length; i++) {
      var p = particles[i];
      if (!p.active) { continue; }
      p.life -= dt;
      if (p.life <= 0) {
        p.active = false;
        p.mesh.visible = false;
        continue;
      }
      p.vel.y -= 14 * dt;
      p.mesh.position.x += p.vel.x * dt;
      p.mesh.position.y += p.vel.y * dt;
      p.mesh.position.z += p.vel.z * dt;
      var s = p.life / p.maxLife;
      p.mesh.scale.set(s, s, s);
    }
  }

  // ============================================================
  // Scenery scroll
  // ============================================================
  function updateScenery(dt) {
    var i, o;
    for (i = 0; i < buildings.length; i++) {
      o = buildings[i];
      o.position.z += worldSpeed * dt;
      if (o.position.z > 10) {
        o.position.z -= 195;
        o.scale.y = 4 + Math.random() * 10;
        o.position.y = o.scale.y / 2;
        o.material.color.setHex(BUILDING_COLORS[Math.floor(Math.random() * BUILDING_COLORS.length)]);
      }
    }
    for (i = 0; i < trees.length; i++) {
      o = trees[i];
      o.position.z += worldSpeed * dt;
      if (o.position.z > 10) { o.position.z -= 195; }
    }
    for (i = 0; i < arches.length; i++) {
      o = arches[i];
      o.position.z += worldSpeed * dt;
      if (o.position.z > 10) { o.position.z -= 198; }
    }
  }

  // ============================================================
  // HUD + feedback
  // ============================================================
  function updateHud() {
    var hStr = '';
    for (var i = 0; i < 3; i++) { hStr += i < hearts ? '❤️' : '🖤'; }
    heartsEl.textContent = hStr;
    scoreValEl.textContent = String(score);
    starValEl.textContent = String(starsEarned);
    if (combo >= 2) {
      comboBoxEl.style.display = 'block';
      comboValEl.textContent = String(combo);
    } else {
      comboBoxEl.style.display = 'none';
    }
    if (currentQuestion) {
      topicLineEl.textContent = currentQuestion.topicEmoji + ' ' + currentQuestion.topicTitle;
      promptTextEl.textContent = currentQuestion.prompt;
      optionsLineEl.textContent = currentQuestion.options
        .map(function (o, i) { return (i + 1) + ': ' + o; })
        .join('  ·  ');
    } else {
      topicLineEl.textContent = topicLabel;
      promptTextEl.textContent = 'Fahr durch das richtige Panel!';
      optionsLineEl.textContent = '';
    }
  }

  function showFeedback(kind, html, durSec) {
    if (feedbackTimer) { clearTimeout(feedbackTimer); }
    feedbackEl.className = 'show ' + kind;
    feedbackEl.innerHTML = html;
    feedbackTimer = setTimeout(function () {
      feedbackEl.className = '';
      feedbackTimer = null;
    }, durSec * 1000);
  }

  // ============================================================
  // Run lifecycle
  // ============================================================
  function resetRun() {
    hearts = 3;
    score = 0;
    combo = 0;
    bestCombo = 0;
    starsEarned = 0;
    correctCount = 0;
    totalGates = 0;
    coinsThisRun = 0;
    gameOverPending = 0;
    slowmoUntil = 0;
    runnerLane = 1;
    runnerX = 0;
    runnerY = 0;
    jump.active = false;
    roll.active = false;
    stumble.t = 0;
    celebration.t = 0;
    currentQuestion = null;
    activeGate = null;
    gateTimer = 2.0;
    obstacleTimer = 1.6;
    coinTimer = 1.0;
    for (var i = 0; i < trains.length; i++) { trains[i].active = false; trains[i].group.visible = false; }
    for (i = 0; i < barriers.length; i++) { barriers[i].active = false; barriers[i].group.visible = false; }
    for (i = 0; i < coins.length; i++) { coins[i].active = false; coins[i].mesh.visible = false; }
    for (i = 0; i < gates.length; i++) { gates[i].active = false; gates[i].group.visible = false; }
    for (i = 0; i < particles.length; i++) { particles[i].active = false; particles[i].mesh.visible = false; }
    updateHud();
  }

  function doGameOver() {
    over = true;
    $('finalScore').textContent = String(score);
    $('finalBest').textContent = String(Math.max(score, config.highScore));
    $('finalGates').textContent = correctCount + '/' + totalGates;
    $('finalStars').textContent = '⭐ ' + starsEarned;
    $('overTitle').textContent = score >= config.highScore && config.highScore > 0 ? '🏆 Neuer Rekord!' : '🏁 Ende!';
    overOverlay.classList.remove('hidden');
    send('gameOver', { score: score, correctCount: correctCount, totalGates: totalGates, bestStreak: bestCombo, coins: coinsThisRun });
  }

  function applyPaused(p) {
    if (p && (!running || over)) { return; }
    paused = p;
    pauseOverlay.classList.toggle('hidden', !p);
    // Raise the HUD above the pause overlay so the question stays readable.
    document.body.classList.toggle('paused', p);
  }

  // ============================================================
  // Input: swipe, buttons, keyboard
  // ============================================================
  var pointerStart = null;

  function onPointerDown(x, y) {
    pointerStart = { x: x, y: y, t: nowSec() };
  }

  function onPointerUp(x, y) {
    if (!pointerStart) { return; }
    var dx = x - pointerStart.x;
    var dy = y - pointerStart.y;
    var dtMs = (nowSec() - pointerStart.t) * 1000;
    pointerStart = null;
    if (dtMs > 800) { return; }
    if (!running || paused || over) { return; }
    var THRESH = 28;
    if (Math.abs(dx) > Math.abs(dy)) {
      if (Math.abs(dx) > THRESH) { moveLane(dx > 0 ? 1 : -1); }
    } else {
      if (Math.abs(dy) > THRESH) {
        if (dy < 0) { startJump(); } else { startRoll(); }
      }
    }
  }

  window.addEventListener('touchstart', function (e) {
    if (e.touches.length === 1) { onPointerDown(e.touches[0].clientX, e.touches[0].clientY); }
  }, { passive: true });
  window.addEventListener('touchend', function (e) {
    if (e.changedTouches.length === 1) { onPointerUp(e.changedTouches[0].clientX, e.changedTouches[0].clientY); }
  }, { passive: true });
  window.addEventListener('mousedown', function (e) { onPointerDown(e.clientX, e.clientY); });
  window.addEventListener('mouseup', function (e) { onPointerUp(e.clientX, e.clientY); });

  function bindBtn(id, fn) {
    var el = $(id);
    el.addEventListener('pointerdown', function (e) {
      e.preventDefault();
      e.stopPropagation();
      fn();
    });
    // Keep swipes from also firing when a button is tapped.
    el.addEventListener('touchstart', function (e) {
      e.preventDefault();
      e.stopPropagation();
    }, { passive: false });
  }
  bindBtn('btnLeft', function () { moveLane(-1); });
  bindBtn('btnRight', function () { moveLane(1); });
  bindBtn('btnUp', function () { startJump(); });
  bindBtn('btnPause', function () {
    if (running && !over) { applyPaused(!paused); }
  });

  window.addEventListener('keydown', function (e) {
    switch (e.key) {
      case 'ArrowLeft': moveLane(-1); break;
      case 'ArrowRight': moveLane(1); break;
      case 'ArrowUp': startJump(); break;
      case 'ArrowDown': startRoll(); break;
      case ' ':
        e.preventDefault();
        if (running && !over) { applyPaused(!paused); }
        break;
    }
  });

  document.addEventListener('visibilitychange', function () {
    if (document.hidden && running && !over && !paused) { applyPaused(true); }
  });

  // ---------- overlay buttons ----------
  var speedBtns = document.querySelectorAll('.speedBtn');
  speedBtns.forEach(function (btn) {
    btn.addEventListener('click', function () {
      speedBtns.forEach(function (b) { b.classList.remove('selected'); });
      btn.classList.add('selected');
      speedKey = btn.getAttribute('data-speed');
      gateSeconds = SPEEDS[speedKey];
      worldSpeed = 150 / gateSeconds;
    });
  });

  $('startBtn').addEventListener('click', function () {
    startOverlay.classList.add('hidden');
    pauseOverlay.classList.add('hidden');
    running = true;
    paused = false;
    over = false;
    resetRun();
    if (questionQueue.length === 0) { send('requestQuestions'); }
  });

  $('resumeBtn').addEventListener('click', function () { applyPaused(false); });

  $('againBtn').addEventListener('click', function () {
    overOverlay.classList.add('hidden');
    pauseOverlay.classList.add('hidden');
    running = true;
    paused = false;
    over = false;
    resetRun();
    if (questionQueue.length === 0) { send('requestQuestions'); }
  });

  $('doneBtn').addEventListener('click', function () {
    overOverlay.classList.add('hidden');
    running = false;
    over = false;
    startOverlay.classList.remove('hidden');
  });

  // ============================================================
  // Config from Swift
  // ============================================================
  function applyConfig() {
    hoodieMat.color.set(config.accentHex);
    capMesh.material = hoodieMat;
    runnerLineEl.textContent = config.avatar + ' ' + config.name + ' · Rekord: ' + config.highScore;
    document.body.classList.toggle('hc', !!config.highContrast);
    if (activeGate) { renderGatePanels(activeGate); }
  }

  // ============================================================
  // Main loop
  // ============================================================
  var last = performance.now();
  function frame(now) {
    requestAnimationFrame(frame);
    var rawDt = Math.min(0.05, (now - last) / 1000);
    last = now;

    var timeScale = nowSec() < slowmoUntil ? 0.35 : 1;
    var dt = rawDt * timeScale;

    if (gameOverPending > 0) {
      gameOverPending -= rawDt;
      if (gameOverPending <= 0) { doGameOver(); }
    }

    if (running && !paused && !over) {
      updateTies(dt);
      updateScenery(dt);
      updateHazards(dt);
      updateGate(dt);
      updateParticles(dt);
      updateRunner(dt);
      camera.position.x = runnerX * 0.32;
      camera.lookAt(runnerX * 0.55, 1.7, -10);
    }

    renderer.render(scene, camera);
  }

  window.addEventListener('resize', function () {
    camera.aspect = window.innerWidth / window.innerHeight;
    camera.updateProjectionMatrix();
    renderer.setSize(window.innerWidth, window.innerHeight);
  });

  // ============================================================
  // Public API (called from Swift via evaluateJavaScript)
  // ============================================================
  window.MathRunner = {
    configure: function (cfg) {
      for (var k in cfg) { config[k] = cfg[k]; }
      applyConfig();
    },
    enqueueQuestions: function (list) {
      for (var i = 0; i < list.length; i++) { questionQueue.push(normalizeQ(list[i])); }
      updateHud();
    },
    setTopicReset: function (obj) {
      topicLabel = obj.topicLabel || 'Alle Themen (Mix)';
      questionQueue = [];
      var qs = obj.questions || [];
      for (var i = 0; i < qs.length; i++) { questionQueue.push(normalizeQ(qs[i])); }
      // A topic change always means a fresh run.
      over = false;
      paused = false;
      running = true;
      pauseOverlay.classList.add('hidden');
      overOverlay.classList.add('hidden');
      startOverlay.classList.add('hidden');
      resetRun();
      updateHud();
    },
    setPaused: function (p) {
      applyPaused(!!p);
    }
  };

  // ============================================================
  // Dev fallback (desktop browser smoke test without the Swift bridge)
  // ============================================================
  var DEV_QUESTIONS = [
    { id: 1, topicId: 'zahlendiktat', topicTitle: 'Zahlendiktat', topicEmoji: '👂', prompt: 'Wie heißt diese Zahl? 405 020', options: ['405 020', '40502', '450 020'], correctLane: 0, hint: 'Die Nullen sind Platzhalter.' },
    { id: 2, topicId: 'zerlegen', topicTitle: 'Zerlegen', topicEmoji: '🧩', prompt: '305 020 = 300 000 + 5 000 + ?', options: ['20', '200', '2 000'], correctLane: 1, hint: 'Bleiben die Zehner und Hunderter.' },
    { id: 3, topicId: 'zahlenstrahl', topicTitle: 'Zahlenstrahl', topicEmoji: '📏', prompt: 'Welche Zahl kommt nach 249 999?', options: ['250 000', '249 000', '259 999'], correctLane: 0, hint: 'Beim Zehntausender übertragst du.' },
    { id: 4, topicId: 'rechenstrich', topicTitle: 'Rechenstrich', topicEmoji: '➕', prompt: '345 000 + 28 400 = ?', options: ['373 400', '363 400', '345 284'], correctLane: 1, hint: 'Hunderter und Zehntausender getrennt rechnen.' },
    { id: 5, topicId: 'plaettchen', topicTitle: 'Zahlenplättchen', topicEmoji: '🔲', prompt: '6 Hunderter + 2 Zehner = ?', options: ['620', '602', '6200'], correctLane: 0, hint: '600 + 20 = 620.' },
    { id: 6, topicId: 'sachaufgaben', topicTitle: 'Sachaufgaben', topicEmoji: '🛒', prompt: 'Ein Buch kostet 125 €, du bezahlst mit 200 €. Wie viel Wechselgeld?', options: ['85 €', '75 €', '95 €'], correctLane: 1, hint: '200 − 125 = 75.' },
    { id: 7, topicId: 'stellentafel', topicTitle: 'Stellentafel', topicEmoji: '🗂', prompt: 'Auf der Tausenderstelle: 635 209 → ?', options: ['5', '3', '6'], correctLane: 2, hint: '635 209: die 6 steht auf der Tausenderstelle.' },
    { id: 8, topicId: 'zahlendiktat', topicTitle: 'Zahlendiktat', topicEmoji: '👂', prompt: 'Wie heißt diese Zahl? 80 007', options: ['80 007', '8 007', '80 070'], correctLane: 0, hint: 'Achtzigtausend und sieben.' }
  ];

  function devBatch() {
    var out = [];
    for (var i = 0; i < 12; i++) {
      out.push(DEV_QUESTIONS[i % DEV_QUESTIONS.length]);
    }
    return out;
  }

  // ============================================================
  // Boot
  // ============================================================
  applyConfig();
  updateHud();
  requestAnimationFrame(frame);
  send('ready');
  if (!bridge) {
    // Desktop-browser smoke test: feed ourselves questions.
    window.MathRunner.enqueueQuestions(devBatch());
  }
})();