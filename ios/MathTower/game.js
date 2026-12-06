/*
 * Mathe-Burg — grid tower defense × 4th-grade math.
 * Offline 2D Canvas inside WKWebView. No external assets.
 *
 * Every math challenge is player-initiated (Gold-Aufgabe, Mathe-Upgrade,
 * Direkt-Bau, Mathe-Schild duel, Spezial-Zauber) and pauses the simulation
 * cleanly, so the child has calm time for 6-digit numbers.
 *
 * Bridge (JS → Swift):  ready, requestQuestions, mathResult, soundEvent,
 *                       saveRun, sessionSummary, error
 * Bridge (Swift → JS):  window.MathTower.{configure, enqueueQuestions,
 *                       setTopicReset, resetGame, setPaused, flushSave}
 */
(function () {
  'use strict';

  // ---------------------------------------------------------------- bridge
  var hasBridge = typeof window.webkit !== 'undefined' &&
                  window.webkit.messageHandlers &&
                  window.webkit.messageHandlers.mathTower;

  function send(type, payload) {
    var msg = Object.assign({ type: type }, payload || {});
    if (hasBridge) {
      try { window.webkit.messageHandlers.mathTower.postMessage(msg); }
      catch (e) { /* dev browser */ }
    }
  }

  // ---------------------------------------------------------------- constants
  var GRID_W = 12, GRID_H = 8;
  var START_GOLD = 130, START_HEARTS = 15;
  var FINAL_WAVE = 10;
  var FEUER_DURATION = 25;   // seconds of 1.5× fire rate + 2× gold
  var DUEL_COOLDOWN = 5;     // boss duel cooldown after a wrong answer

  // Maps: waypoints are tile corners of the enemy path (axis-aligned segments).
  var MAPS = {
    wiese: {
      id: 'wiese', name: 'Wiese', emoji: '🌿', diff: 'Leicht',
      bg: '#7ec850', bgDot: '#6fb844', path: '#c89f6b', pathEdge: '#b08a56',
      waypoints: [[0, 1], [8, 1], [8, 4], [3, 4], [3, 6], [11, 6]]
    },
    wueste: {
      id: 'wueste', name: 'Wüste', emoji: '🏜️', diff: 'Mittel',
      bg: '#e8d9a0', bgDot: '#dcc98e', path: '#d4b06a', pathEdge: '#bf9a55',
      waypoints: [[0, 6], [4, 6], [4, 2], [8, 2], [8, 5], [11, 5]]
    },
    burggraben: {
      id: 'burggraben', name: 'Burggraben', emoji: '🏰', diff: 'Schwer',
      bg: '#9aa7b8', bgDot: '#8b98aa', path: '#5f7186', pathEdge: '#4d5d70',
      waypoints: [[11, 0], [11, 2], [2, 2], [2, 5], [9, 5], [9, 7], [0, 7]]
    }
  };

  // Towers: 4 roles × 3 levels. `upgrades[i]` = full gold cost to reach level i+2.
  var TOWERS = {
    arrow: {
      id: 'arrow', name: 'Pfeil-Turm', emoji: '🏹', cost: 50, upgrades: [60, 90],
      levels: [
        { dmg: 12, range: 2.6, cd: 0.55 },
        { dmg: 20, range: 3.0, cd: 0.5 },
        { dmg: 32, range: 3.4, cd: 0.45 }
      ]
    },
    ice: {
      id: 'ice', name: 'Eis-Turm', emoji: '❄️', cost: 70, upgrades: [80, 110],
      levels: [
        { dmg: 6, range: 2.4, cd: 0.9, slowMult: 0.6, slowDur: 2.5 },
        { dmg: 10, range: 2.8, cd: 0.85, slowMult: 0.52, slowDur: 2.5 },
        { dmg: 16, range: 3.2, cd: 0.8, slowMult: 0.45, slowDur: 2.5 }
      ]
    },
    cannon: {
      id: 'cannon', name: 'Kanonen-Turm', emoji: '💥', cost: 90, upgrades: [110, 150],
      levels: [
        { dmg: 25, range: 2.8, cd: 1.4, splash: 1.2 },
        { dmg: 40, range: 3.2, cd: 1.3, splash: 1.35 },
        { dmg: 60, range: 3.6, cd: 1.2, splash: 1.5 }
      ]
    },
    bolt: {
      id: 'bolt', name: 'Blitz-Turm', emoji: '⚡', cost: 120, upgrades: [140, 190],
      levels: [
        { dmg: 45, range: 3.2, cd: 1.6, chain: 2 },
        { dmg: 70, range: 3.6, cd: 1.5, chain: 3 },
        { dmg: 110, range: 4.0, cd: 1.4, chain: 4 }
      ]
    }
  };

  // Enemies. HP scales with the wave number passed to spawnEnemy.
  var ENEMIES = {
    slime:    { id: 'slime', name: 'Schleim', hp: 55, hpPerWave: 22, speed: 1.1, gold: 8, hearts: 1, color: '#7dd83e' },
    sprinter: { id: 'sprinter', name: 'Sprinter', hp: 35, hpPerWave: 16, speed: 2.1, gold: 6, hearts: 1, color: '#ffd23a' },
    golem:    { id: 'golem', name: 'Stein-Golem', hp: 130, hpPerWave: 45, speed: 0.65, gold: 15, hearts: 1, armor: 4, color: '#8b8b8b' },
    boss:     { id: 'boss', name: 'Mathe-Boss', hp: 350, hpPerWave: 160, speed: 0.5, gold: 40, hearts: 3, color: '#a55eea', boss: true }
  };

  // Waves 1..10 are hand-tuned; Endlos waves derive from the number.
  var WAVE_TABLE = {
    1:  [['slime', 6]],
    2:  [['slime', 9]],
    3:  [['sprinter', 6], ['slime', 6]],
    4:  [['slime', 10], ['golem', 2]],
    5:  [['slime', 8], ['boss', 1]],
    6:  [['sprinter', 10], ['golem', 3]],
    7:  [['slime', 14], ['golem', 4]],
    8:  [['sprinter', 12], ['golem', 5]],
    9:  [['slime', 16], ['sprinter', 6], ['golem', 6]],
    10: [['sprinter', 10], ['golem', 6], ['boss', 1]]
  };

  // ---------------------------------------------------------------- DOM
  function $(id) { return document.getElementById(id); }
  var canvas = $('board');
  var ctx = canvas.getContext('2d');
  var hudCard = $('hud');
  var mapLineEl = $('mapLine'), statLineEl = $('statLine'), heartsLineEl = $('heartsLine');
  var feuerPillEl = $('feuerPill');
  var speedBtnEl = $('speedBtn'), pauseBtnEl = $('pauseBtn');
  var waveBtnEl = $('waveBtn');
  var goldBtnEl = $('goldBtn'), spellIceBtnEl = $('spellIceBtn'), spellBlitzBtnEl = $('spellBlitzBtn');
  var buildBtnEls = { arrow: $('bt_arrow'), ice: $('bt_ice'), cannon: $('bt_cannon'), bolt: $('bt_bolt') };
  var inspectorEl = $('inspector'), insTitleEl = $('insTitle'), insStatsEl = $('insStats');
  var upgradeBtnEl = $('upgradeBtn'), matheUpBtnEl = $('matheUpBtn'), sellBtnEl = $('sellBtn'), closeInspBtnEl = $('closeInspBtn');
  var buildConfirmEl = $('buildConfirm'), bcTitleEl = $('bcTitle'), bcCostEl = $('bcCost');
  var payBtnEl = $('payBtn'), bcMathBtnEl = $('bcMathBtn'), bcCancelBtnEl = $('bcCancelBtn');
  var questionOverlay = $('questionOverlay'), qTopicEl = $('qTopic'), qPromptEl = $('qPrompt');
  var ansEls = [$('ans0'), $('ans1'), $('ans2')];
  var cancelBtnEl = $('cancelBtn');
  var feedbackCard = $('feedbackCard'), fbTitle = $('fbTitle'), fbAnswer = $('fbAnswer'), fbHint = $('fbHint');
  var startOverlay = $('startOverlay'), startNameEl = $('startName'), savedLineEl = $('savedLine');
  var startBtn = $('startBtn');
  var mapBtnEls = { wiese: $('map_wiese'), wueste: $('map_wueste'), burggraben: $('map_burggraben') };
  var pauseOverlay = $('pauseOverlay'), resumeBtn = $('resumeBtn');
  var victoryOverlay = $('victoryOverlay'), victoryStats = $('victoryStats');
  var endlessBtn = $('endlessBtn'), replayBtn = $('replayBtn'), mapsBtn = $('mapsBtn'), doneBtn = $('doneBtn');
  var overOverlay = $('overOverlay'), overTitle = $('overTitle'), overStats = $('overStats'), againBtn = $('againBtn');

  // ---------------------------------------------------------------- run state
  var running = false;      // run active (started via ▶ Start)
  var paused = false;
  var over = false;
  var started = false;      // a run began → summaries/collectibles allowed
  var summarySent = false;  // sessionSummary already emitted for this run
  var runWon = false;       // victory reached (for the summary `won` flag)
  var endlessMode = false;

  var mapId = 'wiese';
  var pathTiles = {};       // "col,row" → true for path tiles
  var pathPoints = [];      // waypoint centers in tile coords
  var pathLen = 0;          // total path length in tiles
  var segLens = [];

  var wave = 1;             // wave currently in play / next to play
  var waveActive = false;
  var wavesCleared = 0;
  var bestWaveReached = 0;
  var spawnQueue = [];       // [{type, at}] countdown-based
  var spawnTimer = 0;

  var hearts = START_HEARTS;
  var gold = START_GOLD;
  var score = 0;
  var towers = [];          // [{type, col, row, level, invested, cd}]
  var enemies = [];         // [{type, hp, maxHp, dist, x, y, slowTimer, slowMult, freezeTimer, shield, ...}]
  var projectiles = [];
  var floats = [];          // floating damage/gold text
  var particles = [];
  var bolts = [];           // lightning visuals
  var pulses = [];          // splash/ice rings

  var nextEnemyId = 1;
  var speedMult = 1;
  var feuerTimer = 0;       // Feuer-Modus countdown
  var spellIceCd = 0, spellBlitzCd = 0, duelCd = 0;

  var streakCount = 0, bestStreak = 0;
  var mathSolved = 0, totalPrompts = 0, towersBuilt = 0;

  var buildMode = null;     // tower type selected in the build bar
  var inspectTower = null;  // tower shown in the inspector
  var pendingBuild = null;  // {type, col, row} waiting for pay/Direkt-Bau
  var hoverTile = null;     // {col, row} for the live range preview

  // ---------------------------------------------------------------- questions
  var activeQuestion = null; // { q, ctx, phase }
  var questionQueue = [];
  var questionShownAt = 0;
  var feedbackTimer = null;
  var feedbackOverride = null; // {title, answer, hint} — context reward text
  var pendingContext = null;   // a trigger waiting for the Swift question batch

  // ---------------------------------------------------------------- helpers
  function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }
  function tileKey(col, row) { return col + ',' + row; }
  function feuerActive() { return feuerTimer > 0; }
  function goldMult() { return feuerActive() ? 2 : 1; }
  function fireMult() { return feuerActive() ? 1.5 : 1; }

  function setupMap(id) {
    var m = MAPS[id] || MAPS.wiese;
    mapId = m.id;
    pathTiles = {};
    pathPoints = [];
    segLens = [];
    pathLen = 0;
    var wps = m.waypoints;
    for (var i = 0; i < wps.length; i++) pathPoints.push({ x: wps[i][0] + 0.5, y: wps[i][1] + 0.5 });
    // mark every tile along the axis-aligned segments
    for (i = 0; i < wps.length - 1; i++) {
      var a = wps[i], b = wps[i + 1];
      var dx = Math.sign(b[0] - a[0]), dy = Math.sign(b[1] - a[1]);
      var cx = a[0], cy = a[1];
      pathTiles[tileKey(cx, cy)] = true;
      while (cx !== b[0] || cy !== b[1]) {
        cx += dx; cy += dy;
        pathTiles[tileKey(cx, cy)] = true;
      }
      var len = Math.abs(b[0] - a[0]) + Math.abs(b[1] - a[1]);
      segLens.push(len);
      pathLen += len;
    }
    for (var k in mapBtnEls) mapBtnEls[k].classList.toggle('sel', k === mapId);
  }

  function isPath(col, row) { return !!pathTiles[tileKey(col, row)]; }

  function isBuildable(col, row) {
    if (col < 0 || col >= GRID_W || row < 0 || row >= GRID_H) return false;
    if (isPath(col, row)) return false;
    var last = MAPS[mapId].waypoints[MAPS[mapId].waypoints.length - 1];
    if (col === last[0] && row === last[1]) return false; // castle tile
    return towerAt(col, row) === null;
  }

  function towerAt(col, row) {
    for (var i = 0; i < towers.length; i++) {
      if (towers[i].col === col && towers[i].row === row) return towers[i];
    }
    return null;
  }

  function towerDef(type) { return TOWERS[type]; }
  function towerLevelStats(t) { return TOWERS[t.type].levels[t.level - 1]; }

  // Gold invested to reach a given level (used for the 70% sell refund).
  function investedFor(type, level) {
    var def = TOWERS[type], sum = def.cost;
    for (var i = 1; i < level; i++) sum += def.upgrades[i - 1];
    return sum;
  }

  function positionAtDist(dist) {
    var d = dist, i;
    for (i = 0; i < pathPoints.length - 1; i++) {
      var a = pathPoints[i], b = pathPoints[i + 1];
      var len = segLens[i];
      if (d <= len || i === pathPoints.length - 2) {
        var t = len > 0 ? clamp(d / len, 0, 1) : 1;
        return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t };
      }
      d -= len;
    }
    var last = pathPoints[pathPoints.length - 1];
    return { x: last.x, y: last.y };
  }

  // ---------------------------------------------------------------- geometry
  var viewW = 1024, viewH = 768;
  function geometry() {
    var w = viewW, h = viewH;
    var topPad = 96, bottomPad = 178;
    var availW = w - 24, availH = h - topPad - bottomPad;
    var tile = Math.max(24, Math.min(availW / GRID_W, availH / GRID_H));
    var ox = (w - GRID_W * tile) / 2;
    var oy = topPad + Math.max(0, (availH - GRID_H * tile) / 2);
    return { tile: tile, ox: ox, oy: oy };
  }

  function resize() {
    var dpr = (typeof window.devicePixelRatio === 'number') ? window.devicePixelRatio : 1;
    viewW = window.innerWidth || 1024;
    viewH = window.innerHeight || 768;
    canvas.width = Math.floor(viewW * dpr);
    canvas.height = Math.floor(viewH * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }

  function pixelToTile(px, py) {
    var g = geometry();
    var col = Math.floor((px - g.ox) / g.tile);
    var row = Math.floor((py - g.oy) / g.tile);
    if (col < 0 || col >= GRID_W || row < 0 || row >= GRID_H) return null;
    return { col: col, row: row };
  }

  // ---------------------------------------------------------------- enemies
  function spawnEnemy(type, waveNumber) {
    var def = ENEMIES[type];
    var hp = def.hp + def.hpPerWave * Math.max(0, waveNumber - 1);
    var e = {
      id: nextEnemyId++,
      type: type,
      hp: hp, maxHp: hp,
      speed: def.speed,
      gold: def.gold,
      hearts: def.hearts,
      armor: def.armor || 0,
      boss: !!def.boss,
      shield: !!def.boss, // Mathe-Schild: 70% less tower damage until shattered
      dist: 0,
      x: pathPoints[0].x, y: pathPoints[0].y,
      slowTimer: 0, slowMult: 1,
      freezeTimer: 0
    };
    enemies.push(e);
    return e;
  }

  function enemySpeed(e) {
    if (e.freezeTimer > 0) return e.speed * 0.2;
    if (e.slowTimer > 0) return e.speed * e.slowMult;
    return e.speed;
  }

  function damageEnemy(e, dmg, source) {
    if (e.hp <= 0) return;
    var def = ENEMIES[e.type];
    // Blitz-Turm: heavy vs armored golems & bosses, ignores armor.
    if (source === 'bolt') {
      if (e.type === 'golem' || e.boss) dmg *= 1.6;
    } else if (e.armor > 0) {
      dmg = Math.max(1, dmg - e.armor);
    }
    // Mathe-Schild reduces incoming tower damage by 70% (duel bursts bypass it).
    if (e.shield && source !== 'duel') dmg *= 0.3;
    e.hp -= dmg;
    if (e.hp <= 0) killEnemy(e);
  }

  function killEnemy(e) {
    var idx = enemies.indexOf(e);
    if (idx >= 0) enemies.splice(idx, 1);
    var gain = Math.round(e.gold * goldMult());
    gold += gain;
    score += e.boss ? 100 : 10;
    addFloat(e.x, e.y, '+' + gain + '💰', '#ffd23a');
    spawnBurst(e.x, e.y, ENEMIES[e.type].color, e.boss ? 16 : 8);
    send('soundEvent', { kind: 'hit' });
    updateHUD();
    scheduleSave();
  }

  function leakEnemy(e) {
    var idx = enemies.indexOf(e);
    if (idx >= 0) enemies.splice(idx, 1);
    hearts = Math.max(0, hearts - e.hearts);
    var last = MAPS[mapId].waypoints[MAPS[mapId].waypoints.length - 1];
    addFloat(last[0] + 0.5, last[1] + 0.5, '−' + e.hearts + ' ❤️', '#ff6b5e');
    updateHUD();
    if (hearts <= 0) gameOver('💔 Die Burg ist gefallen!');
  }

  // ---------------------------------------------------------------- waves
  function waveDef(n) {
    if (WAVE_TABLE[n]) return WAVE_TABLE[n];
    // Endlos scaling: more & tougher mixes, bosses every 5th wave.
    var groups = [
      ['slime', 6 + n],
      ['sprinter', 4 + Math.floor(n / 2)],
      ['golem', 2 + Math.floor(n / 3)]
    ];
    if (n % 5 === 0) groups.push(['boss', 1 + Math.floor(n / 15)]);
    return groups;
  }

  function buildSpawnQueue(n) {
    var q = [], t = 0.5;
    var groups = waveDef(n);
    for (var i = 0; i < groups.length; i++) {
      var type = groups[i][0], count = groups[i][1];
      var gap = type === 'boss' ? 2.0 : 1.1;
      for (var c = 0; c < count; c++) {
        t += gap;
        q.push({ type: type, at: t });
      }
      t += 1.0; // small breather between groups
    }
    return q;
  }

  function startWave() {
    if (!running || over || waveActive || activeQuestion || pendingContext) return;
    waveActive = true;
    bestWaveReached = Math.max(bestWaveReached, wave);
    spawnQueue = buildSpawnQueue(wave);
    spawnTimer = 0;
    hideInspector();
    hideBuildConfirm();
    cancelBuildMode();
    waveBtnEl.classList.add('hidden');
    send('soundEvent', { kind: 'wave' });
    updateHUD();
  }

  function updateSpawns(dt) {
    if (!running || over || !waveActive) return;
    spawnTimer += dt;
    while (spawnQueue.length > 0 && spawnQueue[0].at <= spawnTimer) {
      var item = spawnQueue.shift();
      spawnEnemy(item.type, wave);
    }
    if (spawnQueue.length === 0 && enemies.length === 0) {
      // wave cleared
      waveActive = false;
      wavesCleared += 1;
      var bonus = 20 + 6 * wave;
      gold += bonus;
      score += 50;
      addFloat(MAPS[mapId].waypoints[0][0] + 0.5, MAPS[mapId].waypoints[0][1] + 0.5,
               'Welle ' + wave + ' geschafft! +' + bonus + '💰', '#9fe8ff');
      wave += 1;
      updateHUD();
      scheduleSave();
      if (!endlessMode && wavesCleared >= FINAL_WAVE) {
        victory();
      } else {
        waveBtnEl.textContent = '▶ Welle ' + wave + ' starten';
        waveBtnEl.classList.remove('hidden');
      }
    }
  }

  // ---------------------------------------------------------------- towers & combat
  function placeTower(type, col, row, level) {
    var t = {
      type: type, col: col, row: row,
      level: level || 1,
      invested: investedFor(type, level || 1),
      cd: 0
    };
    towers.push(t);
    return t;
  }

  function sellTower(t) {
    var idx = towers.indexOf(t);
    if (idx < 0) return;
    var refund = Math.round(t.invested * 0.7);
    gold += refund;
    towers.splice(idx, 1);
    addFloat(t.col + 0.5, t.row + 0.5, '+' + refund + '💰', '#ffd23a');
    hideInspector();
    updateHUD();
    scheduleSave();
  }

  function upgradeTowerPaid(t) {
    var def = TOWERS[t.type];
    if (t.level >= 3) return false;
    var cost = def.upgrades[t.level - 1];
    if (gold < cost) return false;
    gold -= cost;
    t.invested += cost;
    t.level += 1;
    send('soundEvent', { kind: 'upgrade' });
    addFloat(t.col + 0.5, t.row + 0.5, 'Stufe ' + t.level + '!', '#9fe8ff');
    updateHUD();
    scheduleSave();
    return true;
  }

  function upgradeTowerMath(t) {
    if (t.level >= 3) return false;
    var cost = t.level === 1 ? 0 : Math.round(TOWERS[t.type].upgrades[t.level - 1] * 0.5);
    if (cost > 0 && gold < cost) {
      toast('💰 Mathe-Upgrade', 'Du brauchst ' + cost + '💰 für dieses Mathe-Upgrade.', 'Löse erst eine Gold-Aufgabe.');
      return false;
    }
    startQuestion({ kind: 'upgrade', tower: t, mathCost: cost });
    return true;
  }

  function towerFire(t, dt) {
    t.cd -= dt;
    if (t.cd > 0) return;
    var stats = towerLevelStats(t);
    var target = bestTargetInRange(t, stats.range);
    if (!target) return;
    t.cd = stats.cd / fireMult();
    var def = TOWERS[t.type];
    var tx = t.col + 0.5, ty = t.row + 0.5;
    if (t.type === 'bolt') {
      // instant chain lightning
      var chainTargets = [target];
      var cur = target;
      while (chainTargets.length < stats.chain) {
        var nxt = null, bestD = 2.2;
        for (var i = 0; i < enemies.length; i++) {
          var e = enemies[i];
          if (chainTargets.indexOf(e) >= 0) continue;
          var dx = e.x - cur.x, dy = e.y - cur.y;
          var d = Math.sqrt(dx * dx + dy * dy);
          if (d < bestD) { bestD = d; nxt = e; }
        }
        if (!nxt) break;
        chainTargets.push(nxt);
        cur = nxt;
      }
      var pts = [{ x: tx, y: ty }];
      var dmg = stats.dmg;
      for (i = 0; i < chainTargets.length; i++) {
        damageEnemy(chainTargets[i], dmg, 'bolt');
        dmg *= 0.6;
        pts.push({ x: chainTargets[i].x, y: chainTargets[i].y });
      }
      bolts.push({ pts: pts, age: 0 });
    } else {
      projectiles.push({
        x: tx, y: ty, target: target, lastX: target.x, lastY: target.y,
        type: t.type, dmg: stats.dmg, speed: 10,
        splash: stats.splash || 0, slowMult: stats.slowMult || 0, slowDur: stats.slowDur || 0
      });
    }
  }

  function bestTargetInRange(t, range) {
    var best = null, bestDist = -1;
    var tx = t.col + 0.5, ty = t.row + 0.5;
    for (var i = 0; i < enemies.length; i++) {
      var e = enemies[i];
      if (e.hp <= 0) continue;
      var dx = e.x - tx, dy = e.y - ty;
      var d = Math.sqrt(dx * dx + dy * dy);
      if (d <= range && e.dist > bestDist) { bestDist = e.dist; best = e; }
    }
    return best;
  }

  function updateProjectiles(dt) {
    for (var i = projectiles.length - 1; i >= 0; i--) {
      var p = projectiles[i];
      var tx, ty;
      if (p.target && p.target.hp > 0 && enemies.indexOf(p.target) >= 0) {
        tx = p.target.x; ty = p.target.y;
        p.lastX = tx; p.lastY = ty;
      } else {
        tx = p.lastX; ty = p.lastY;
      }
      var dx = tx - p.x, dy = ty - p.y;
      var d = Math.sqrt(dx * dx + dy * dy);
      var step = p.speed * dt;
      if (d <= step + 0.05) {
        projectiles.splice(i, 1);
        applyProjectileHit(p, tx, ty);
      } else {
        p.x += (dx / d) * step;
        p.y += (dy / d) * step;
      }
    }
  }

  function applyProjectileHit(p, hx, hy) {
    if (p.type === 'cannon') {
      pulses.push({ x: hx, y: hy, r: p.splash, age: 0, color: '#ff9c4d' });
      for (var i = enemies.length - 1; i >= 0; i--) {
        var e = enemies[i];
        var dx = e.x - hx, dy = e.y - hy;
        if (Math.sqrt(dx * dx + dy * dy) <= p.splash) damageEnemy(e, p.dmg, 'cannon');
      }
    } else if (p.target && enemies.indexOf(p.target) >= 0) {
      var e2 = p.target;
      damageEnemy(e2, p.dmg, p.type);
      if (p.type === 'ice' && e2.hp > 0) {
        if (e2.slowTimer <= 0 || p.slowMult < e2.slowMult) e2.slowMult = p.slowMult;
        e2.slowTimer = Math.max(e2.slowTimer, p.slowDur);
      }
    }
  }

  // ---------------------------------------------------------------- spells
  function castIceWave() {
    for (var i = 0; i < enemies.length; i++) enemies[i].freezeTimer = 5;
    pulses.push({ x: GRID_W / 2, y: GRID_H / 2, r: 6, age: 0, color: '#9fe8ff' });
    spellIceCd = 30;
    feedbackOverride = { title: '❄️ Eis-Welle!', answer: 'Alle Gegner sind 5 Sekunden eingefroren!', hint: 'Bau deine Türme in Ruhe aus.' };
    send('soundEvent', { kind: 'bossBreak' });
    updateHUD();
  }

  function castBlitzStrike() {
    // strike the frontmost enemy cluster: heavy area damage around the leader
    var front = null;
    for (var i = 0; i < enemies.length; i++) {
      if (!front || enemies[i].dist > front.dist) front = enemies[i];
    }
    if (front) {
      bolts.push({ pts: [{ x: front.x, y: -0.8 }, { x: front.x, y: front.y }], age: 0 });
      for (var j = enemies.length - 1; j >= 0; j--) {
        var e = enemies[j];
        var dx = e.x - front.x, dy = e.y - front.y;
        if (Math.sqrt(dx * dx + dy * dy) <= 2) damageEnemy(e, 120, 'spell');
      }
      addFloat(front.x, front.y, '⚡ 120', '#ffe14d');
    }
    spellBlitzCd = 25;
    feedbackOverride = { title: '⚡ Blitz-Schlag!', answer: '120 Schaden auf die vordere Gruppe!', hint: 'Blitz trifft auch Panzer gut.' };
    send('soundEvent', { kind: 'bossBreak' });
    updateHUD();
  }

  // boss duel reward: shatter shield + burst damage + bonus gold
  function duelBoss(e) {
    e.shield = false;
    var burst = Math.round(e.maxHp * 0.35);
    damageEnemy(e, burst, 'duel');
    var gain = Math.round(60 * goldMult());
    gold += gain;
    score += 40;
    spawnBurst(e.x, e.y, '#5fe3d7', 18);
    addFloat(e.x, e.y, '+' + gain + '💰', '#ffd23a');
    feedbackOverride = { title: '💥 Boss-Schild zerstört!', answer: '+' + gain + ' Gold und ' + burst + ' Schaden!', hint: 'Starke Mathe!' };
    send('soundEvent', { kind: 'bossBreak' });
    updateHUD();
    scheduleSave();
  }

  // ---------------------------------------------------------------- effects
  function addFloat(x, y, text, color) {
    floats.push({ x: x, y: y, text: text, color: color || '#fff', age: 0 });
  }

  function spawnBurst(x, y, color, count) {
    for (var i = 0; i < count; i++) {
      var a = Math.random() * Math.PI * 2;
      var sp = 1.5 + Math.random() * 2.5;
      particles.push({ x: x, y: y, vx: Math.cos(a) * sp, vy: Math.sin(a) * sp, age: 0, color: color });
    }
  }

  function updateEffects(dt) {
    var i;
    for (i = floats.length - 1; i >= 0; i--) {
      floats[i].age += dt;
      if (floats[i].age > 1.1) floats.splice(i, 1);
    }
    for (i = particles.length - 1; i >= 0; i--) {
      var p = particles[i];
      p.age += dt;
      p.x += p.vx * dt; p.y += p.vy * dt;
      p.vy += 3 * dt;
      if (p.age > 0.7) particles.splice(i, 1);
    }
    for (i = bolts.length - 1; i >= 0; i--) {
      bolts[i].age += dt;
      if (bolts[i].age > 0.25) bolts.splice(i, 1);
    }
    for (i = pulses.length - 1; i >= 0; i--) {
      pulses[i].age += dt;
      if (pulses[i].age > 0.4) pulses.splice(i, 1);
    }
  }

  // ---------------------------------------------------------------- question state machine
  function startQuestion(context) {
    if (activeQuestion || pendingContext) return; // keep first trigger while a batch loads
    if (!context || !context.kind) return;
    if (questionQueue.length === 0) {
      if (!hasBridge) {
        questionQueue = devQuestions();
      } else {
        send('requestQuestions', {});
        pendingContext = context; // auto-open when the batch arrives — never drop a tap
        return;
      }
    }
    pendingContext = null;
    var q = questionQueue.shift();
    activeQuestion = { q: q, ctx: context, phase: 'question' };
    questionShownAt = performance.now();
    qTopicEl.textContent = (q.topicEmoji || '🧮') + ' ' + (q.topicTitle || 'Mathe');
    qPromptEl.textContent = q.prompt || '';
    for (var i = 0; i < 3; i++) {
      var val = ansEls[i].querySelector('.val');
      if (val) val.textContent = String(q.options[i]);
    }
    questionOverlay.classList.remove('hidden');
    feedbackCard.classList.add('hidden');
    // voluntary triggers can be cancelled — boss duels cannot be dodged.
    if (cancelBtnEl) cancelBtnEl.classList.toggle('hidden', context.kind === 'boss');
    hideInspector();
    // Keep the build panel visible for a build trigger; close it for all others.
    if (context.kind !== 'build') hideBuildConfirm();
    // Early prefetch: keep the queue stocked so taps never feel unresponsive.
    if (hasBridge && questionQueue.length <= 4) send('requestQuestions', {});
  }

  function cancelQuestion() {
    if (!activeQuestion || activeQuestion.phase !== 'question') return;
    var q = activeQuestion.q;
    questionQueue.unshift(q); // fair cancel: back to the front, no penalty
    activeQuestion = null;
    questionOverlay.classList.add('hidden');
    feedbackCard.classList.add('hidden');
  }

  function answerQuestion(index) {
    if (!activeQuestion || activeQuestion.phase !== 'question') return;
    var q = activeQuestion.q;
    var ctx = activeQuestion.ctx;
    var seconds = (performance.now() - questionShownAt) / 1000;
    var correct = (index === q.correctLane);
    activeQuestion.phase = 'feedback';
    totalPrompts += 1;

    send('mathResult', {
      topicId: q.topicId,
      topicTitle: q.topicTitle,
      correct: correct,
      seconds: Math.round(seconds * 10) / 10,
      streak: correct ? streakCount + 1 : 0,
      source: ctx.kind, // gold | upgrade | build | boss | spell
      // Additive: lets the Swift adaptive layer classify the chosen option.
      questionId: q.id,
      chosen: q.options[index]
    });

    if (correct) {
      streakCount += 1;
      if (streakCount > bestStreak) bestStreak = streakCount;
      score += 20;
      mathSolved += 1;
      // 3-streak Feuer-Modus: 25 s of 1.5× fire rate and 2× gold.
      if (streakCount >= 3 && feuerTimer <= 0) {
        feuerTimer = FEUER_DURATION;
        updateHUD();
      }
      applyCorrectContext(ctx);
      showFeedback(true, q);
    } else {
      streakCount = 0;
      if (ctx.kind === 'boss' && ctx.enemy && enemies.indexOf(ctx.enemy) >= 0) {
        duelCd = DUEL_COOLDOWN; // shield stays — short cooldown, no punishment lock
      }
      showFeedback(false, q); // no softlock: the wave simply resumes
    }
    updateHUD();
    questionOverlay.classList.add('hidden');
  }

  // Per-context rewards for a correct answer.
  function applyCorrectContext(ctx) {
    if (ctx.kind === 'gold') {
      var gain = Math.round((40 + 5 * Math.max(0, wave - 1)) * goldMult());
      gold += gain;
      addFloat(MAPS[mapId].waypoints[MAPS[mapId].waypoints.length - 1][0] + 0.5,
               MAPS[mapId].waypoints[MAPS[mapId].waypoints.length - 1][1] + 0.5,
               '+' + gain + '💰', '#ffd23a');
      feedbackOverride = { title: '💰 Gold-Aufgabe gelöst!', answer: '+' + gain + ' Gold!', hint: 'Starke Mathe!' };
      scheduleSave();
    } else if (ctx.kind === 'upgrade') {
      var t = ctx.tower;
      if (t && towers.indexOf(t) >= 0 && t.level < 3) {
        gold -= ctx.mathCost;
        t.invested += ctx.mathCost;
        t.level += 1;
        send('soundEvent', { kind: 'upgrade' });
        feedbackOverride = { title: '⚡ ' + TOWERS[t.type].emoji + ' Turm auf Level ' + t.level + '!', answer: 'Upgrade mit Mathe-Aufgabe geschafft!', hint: 'Stärke + Reichweite wachsen.' };
        if (inspectTower === t) showInspector(t);
        scheduleSave();
      }
    } else if (ctx.kind === 'build') {
      var cost = Math.round(TOWERS[ctx.type].cost * 0.5);
      if (gold >= cost && isBuildable(ctx.col, ctx.row)) {
        gold -= cost;
        placeTower(ctx.type, ctx.col, ctx.row, 1);
        towersBuilt += 1;
        hideBuildConfirm();
        cancelBuildMode();
        send('soundEvent', { kind: 'build' });
        feedbackOverride = { title: '🧠 Direkt-Bau fertig! 🏗️', answer: TOWERS[ctx.type].emoji + ' ' + TOWERS[ctx.type].name + ' steht für ' + cost + '💰!', hint: '50% Rabatt mit Mathe!' };
        scheduleSave();
      }
    } else if (ctx.kind === 'boss') {
      if (ctx.enemy && enemies.indexOf(ctx.enemy) >= 0) duelBoss(ctx.enemy);
    } else if (ctx.kind === 'spell') {
      if (ctx.spell === 'ice') castIceWave();
      else if (ctx.spell === 'blitz') castBlitzStrike();
    }
  }

  function showToast(title, answer, hint, onHide) {
    fbTitle.textContent = title;
    fbAnswer.textContent = answer || '';
    fbHint.textContent = hint || '';
    feedbackCard.classList.remove('hidden');
    if (feedbackTimer) clearTimeout(feedbackTimer);
    feedbackTimer = setTimeout(function () {
      feedbackCard.classList.add('hidden');
      if (onHide) onHide();
    }, 1800);
  }

  function showFeedback(correct, q) {
    var title, answer, hint;
    if (feedbackOverride) {
      title = feedbackOverride.title;
      answer = feedbackOverride.answer;
      hint = feedbackOverride.hint;
      feedbackOverride = null;
    } else {
      title = correct ? 'Richtig! ⭐' : 'Fast! 💪';
      answer = 'Richtig ist: ' + q.options[q.correctLane];
      hint = q.hint ? q.hint : '';
    }
    showToast(title, answer, hint, function () {
      if (activeQuestion && activeQuestion.phase === 'feedback') activeQuestion = null;
    });
  }

  function toast(title, answer, hint) {
    showToast(title, answer || '', hint || '', null);
  }

  // ---------------------------------------------------------------- HUD & panels
  function updateHUD() {
    var m = MAPS[mapId];
    mapLineEl.textContent = m.emoji + ' ' + m.name + ' · Welle ' + wave + (endlessMode ? ' (Endlos)' : '/10');
    var streakTxt = streakCount > 0 ? ' · 🔥 ' + streakCount : '';
    statLineEl.textContent = '⭐ ' + score + ' · 💰 ' + gold + ' · 🧮 ' + mathSolved + streakTxt;
    heartsLineEl.textContent = '❤️ ' + hearts;
    if (feuerTimer > 0) {
      feuerPillEl.classList.remove('hidden');
      feuerPillEl.textContent = '🔥 FEUER-MODUS: ' + Math.ceil(feuerTimer) + 's';
    } else {
      feuerPillEl.classList.add('hidden');
    }
    if (spellIceCd > 0) {
      spellIceBtnEl.classList.add('cooling');
      spellIceBtnEl.textContent = '❄️ Eis-Welle (' + Math.ceil(spellIceCd) + 's)';
    } else {
      spellIceBtnEl.classList.remove('cooling');
      spellIceBtnEl.textContent = '❄️ Eis-Welle';
    }
    if (spellBlitzCd > 0) {
      spellBlitzBtnEl.classList.add('cooling');
      spellBlitzBtnEl.textContent = '⚡ Blitz-Schlag (' + Math.ceil(spellBlitzCd) + 's)';
    } else {
      spellBlitzBtnEl.classList.remove('cooling');
      spellBlitzBtnEl.textContent = '⚡ Blitz-Schlag';
    }
  }

  function renderBuildBar() {
    for (var k in buildBtnEls) {
      buildBtnEls[k].classList.toggle('sel', buildMode === k);
    }
  }

  function cancelBuildMode() {
    buildMode = null;
    pendingBuild = null;
    hoverTile = null;
    renderBuildBar();
  }

  function selectBuild(type) {
    if (!running || over || activeQuestion || pendingContext) return;
    hideInspector();
    hideBuildConfirm();
    buildMode = (buildMode === type) ? null : type;
    renderBuildBar();
  }

  function showInspector(t) {
    inspectTower = t;
    var def = TOWERS[t.type], stats = towerLevelStats(t);
    insTitleEl.textContent = def.emoji + ' ' + def.name + ' · Stufe ' + t.level;
    var extra = t.type === 'ice' ? ' · Slow ' + Math.round((1 - stats.slowMult) * 100) + '%'
              : t.type === 'cannon' ? ' · Area ' + stats.splash
              : t.type === 'bolt' ? ' · Kette ' + stats.chain : '';
    insStatsEl.textContent = 'Reichweite ' + stats.range + ' · Schaden ' + stats.dmg + extra;
    if (t.level >= 3) {
      upgradeBtnEl.textContent = '⭐ Max-Stufe';
      upgradeBtnEl.setAttribute('disabled', '');
      matheUpBtnEl.textContent = '⭐ Max-Stufe';
      matheUpBtnEl.setAttribute('disabled', '');
    } else {
      var full = def.upgrades[t.level - 1];
      upgradeBtnEl.textContent = '⬆ Upgrade ' + full + '💰';
      upgradeBtnEl.removeAttribute('disabled');
      var mCost = t.level === 1 ? 'GRATIS' : Math.round(full * 0.5) + '💰';
      matheUpBtnEl.textContent = '⚡ Mathe-Upgrade ' + mCost;
      matheUpBtnEl.removeAttribute('disabled');
    }
    sellBtnEl.textContent = '💸 Verkauf +' + Math.round(t.invested * 0.7);
    inspectorEl.classList.remove('hidden');
  }

  function hideInspector() {
    inspectTower = null;
    inspectorEl.classList.add('hidden');
  }

  function showBuildConfirm(pb) {
    pendingBuild = pb;
    var def = TOWERS[pb.type];
    var half = Math.round(def.cost * 0.5);
    bcTitleEl.textContent = def.emoji + ' ' + def.name + ' auf Feld ' + (pb.col + 1) + '/' + (pb.row + 1);
    bcCostEl.textContent = def.cost + '💰 oder 1 Mathe-Aufgabe für ' + half + '💰';
    payBtnEl.textContent = '🧱 Bauen — ' + def.cost + '💰';
    buildConfirmEl.classList.remove('hidden');
  }

  function hideBuildConfirm() {
    pendingBuild = null;
    buildConfirmEl.classList.add('hidden');
  }

  // ---------------------------------------------------------------- tile & enemy taps
  function handleEnemyTap(e) {
    if (!running || over || activeQuestion || pendingContext) return;
    if (e.boss && e.shield) {
      if (duelCd > 0) {
        toast('🛡️ Schild lädt…', 'Der Mathe-Schild ist in ' + Math.ceil(duelCd) + 's bereit.', '');
        return;
      }
      startQuestion({ kind: 'boss', enemy: e });
    }
  }

  function handleTileTap(col, row) {
    if (!running || over || activeQuestion || pendingContext) return;
    var t = towerAt(col, row);
    if (t) {
      cancelBuildMode();
      showInspector(t);
      return;
    }
    if (buildMode && isBuildable(col, row)) {
      hoverTile = { col: col, row: row };
      showBuildConfirm({ type: buildMode, col: col, row: row });
      return;
    }
    hideInspector();
    hideBuildConfirm();
  }

  function canvasTap(px, py) {
    if (!running || over || activeQuestion || pendingContext) return;
    // enemies first (boss duels & taps on moving targets)
    var g = geometry();
    for (var i = 0; i < enemies.length; i++) {
      var e = enemies[i];
      var ex = g.ox + e.x * g.tile, ey = g.oy + e.y * g.tile;
      var dx = px - ex, dy = py - ey;
      if (Math.sqrt(dx * dx + dy * dy) <= g.tile * 0.6) {
        handleEnemyTap(e);
        return;
      }
    }
    var tile = pixelToTile(px, py);
    if (tile) handleTileTap(tile.col, tile.row);
  }

  // ---------------------------------------------------------------- run lifecycle
  function startGame() {
    running = true;
    started = true;
    startOverlay.classList.add('hidden');
    waveBtnEl.textContent = '▶ Welle ' + wave + ' starten';
    if (!waveActive) waveBtnEl.classList.remove('hidden');
    updateHUD();
  }

  function sendSessionSummary(won) {
    if (summarySent || !started) return;
    summarySent = true;
    send('sessionSummary', {
      score: score,
      bestWave: Math.max(bestWaveReached, wavesCleared),
      wavesCleared: wavesCleared,
      towersBuilt: towersBuilt,
      mathSolved: mathSolved,
      totalPrompts: totalPrompts,
      bestStreak: bestStreak,
      won: !!won
    });
  }

  function statRows(el, lines) {
    el.innerHTML = '';
    for (var i = 0; i < lines.length; i++) {
      var row = document.createElement('div');
      row.className = 'statRow';
      var a = document.createElement('span');
      a.textContent = lines[i][0];
      row.appendChild(a);
      if (lines[i].length > 1) {
        var b = document.createElement('span');
        b.textContent = lines[i][1];
        row.appendChild(b);
      }
      el.appendChild(row);
    }
  }

  function victory() {
    runWon = true;
    statRows(victoryStats, [
      ['⭐ Punkte', String(score)],
      ['🌊 Wellen gestoppt', String(wavesCleared)],
      ['🧮 Mathe gelöst', String(mathSolved)],
      ['🏗️ Türme gebaut', String(towersBuilt)],
      ['🔥 Beste Serie', String(bestStreak)]
    ]);
    victoryOverlay.classList.remove('hidden');
    send('soundEvent', { kind: 'wave' });
  }

  function gameOver(title) {
    over = true;
    running = false;
    activeQuestion = null;
    pendingContext = null;
    enemies = [];
    projectiles = [];
    questionOverlay.classList.add('hidden');
    feedbackCard.classList.add('hidden');
    hideInspector();
    hideBuildConfirm();
    overTitle.textContent = title || '🏁 Runde vorbei!';
    var isNewRecord = score > personalBest && score > 0;
    if (score > personalBest) personalBest = score;
    statRows(overStats, [
      ['⭐ Punkte', String(score)],
      ['🌊 Wellen gestoppt', String(wavesCleared)],
      ['🧮 Mathe gelöst', String(mathSolved)],
      ['🏗️ Türme gebaut', String(towersBuilt)],
      ['🔥 Beste Serie', String(bestStreak)],
      isNewRecord ? ['🥇 Neuer Rekord!'] : ['🏅 Rekord', String(personalBest)]
    ]);
    overOverlay.classList.remove('hidden');
    sendSessionSummary(false);
  }

  function resetRun(newMapId, opts) {
    var clearSave = !(opts && opts.clearSave === false);
    // close out the current run first (stats + session summary)
    if (started && !summarySent) sendSessionSummary(runWon);
    if (clearSave) send('saveRun', { cleared: true });
    enemies = [];
    projectiles = [];
    floats = [];
    particles = [];
    bolts = [];
    pulses = [];
    towers = [];
    spawnQueue = [];
    waveActive = false;
    wave = 1;
    wavesCleared = 0;
    bestWaveReached = 0;
    hearts = START_HEARTS;
    gold = START_GOLD;
    score = 0;
    streakCount = 0;
    mathSolved = 0;
    totalPrompts = 0;
    towersBuilt = 0;
    feuerTimer = 0;
    spellIceCd = 0;
    spellBlitzCd = 0;
    duelCd = 0;
    speedMult = 1;
    speedBtnEl.textContent = '1×';
    over = false;
    started = false;
    summarySent = false;
    runWon = false;
    endlessMode = false;
    activeQuestion = null;
    pendingContext = null;
    questionOverlay.classList.add('hidden');
    feedbackCard.classList.add('hidden');
    victoryOverlay.classList.add('hidden');
    overOverlay.classList.add('hidden');
    hideInspector();
    hideBuildConfirm();
    cancelBuildMode();
    if (newMapId) setupMap(newMapId);
    setupMap(mapId); // refresh map buttons
    updateHUD();
    if (newMapId) {
      running = true;
      started = true;
      startOverlay.classList.add('hidden');
      waveBtnEl.textContent = '▶ Welle 1 starten';
      waveBtnEl.classList.remove('hidden');
    } else {
      running = false;
      savedLineEl.classList.add('hidden');
      startOverlay.classList.remove('hidden');
      waveBtnEl.classList.add('hidden');
    }
  }

  // ---------------------------------------------------------------- persistence
  var saveTimer = null;

  function scheduleSave() {
    if (saveTimer) return; // already debounced
    saveTimer = setTimeout(function () {
      saveTimer = null;
      flushSave();
    }, 5000);
  }

  function flushSave() {
    if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; }
    if (!started || over || summarySent) return; // nothing worth keeping
    var tw = [];
    for (var i = 0; i < towers.length; i++) {
      tw.push({ type: towers[i].type, col: towers[i].col, row: towers[i].row, level: towers[i].level });
    }
    send('saveRun', {
      mapId: mapId,
      wave: wave,
      hearts: hearts,
      gold: gold,
      score: score,
      towers: tw,
      waveActive: waveActive,
      bestStreak: bestStreak,
      mathSolved: mathSolved,
      totalPrompts: totalPrompts,
      towersBuilt: towersBuilt
    });
  }

  function applySavedRun(sr) {
    if (!sr) return false;
    try {
      resetRun(null, { clearSave: false }); // silent base state — keep the loaded save! (no summary: nothing was running)
      started = false;
      summarySent = false;
      if (MAPS[sr.mapId]) setupMap(sr.mapId);
      hearts = clamp(typeof sr.hearts === 'number' ? sr.hearts : START_HEARTS, 1, START_HEARTS);
      gold = Math.max(0, typeof sr.gold === 'number' ? sr.gold : START_GOLD);
      score = Math.max(0, typeof sr.score === 'number' ? sr.score : 0);
      wave = clamp(typeof sr.wave === 'number' ? sr.wave : 1, 1, 9999);
      wavesCleared = Math.max(0, wave - 1);
      bestWaveReached = wave;
      endlessMode = wave > FINAL_WAVE;
      bestStreak = Math.max(0, typeof sr.bestStreak === 'number' ? sr.bestStreak : 0);
      mathSolved = Math.max(0, typeof sr.mathSolved === 'number' ? sr.mathSolved : 0);
      totalPrompts = Math.max(mathSolved, typeof sr.totalPrompts === 'number' ? sr.totalPrompts : 0);
      towersBuilt = Math.max(0, typeof sr.towersBuilt === 'number' ? sr.towersBuilt : 0);
      towers = [];
      if (Array.isArray(sr.towers)) {
        for (var i = 0; i < sr.towers.length; i++) {
          var t = sr.towers[i];
          if (!t || !TOWERS[t.type]) continue;
          var col = t.col, row = t.row;
          var level = clamp(typeof t.level === 'number' ? t.level : 1, 1, 3);
          if (col < 0 || col >= GRID_W || row < 0 || row >= GRID_H) continue;
          if (isPath(col, row) || towerAt(col, row)) continue;
          placeTower(t.type, col, row, level);
        }
      }
      waveActive = false; // always resume calmly between waves
      started = true;
      savedLineEl.classList.remove('hidden');
      savedLineEl.textContent = '💾 Weiterspielen: ' + MAPS[mapId].emoji + ' ' + MAPS[mapId].name +
        ' · Welle ' + wave + ' · ❤️ ' + hearts + ' · 💰 ' + gold;
      updateHUD();
      return true;
    } catch (e) {
      send('error', { message: 'applySavedRun: ' + (e && e.message) });
      return false;
    }
  }

  // ---------------------------------------------------------------- dev fallback (browser only)
  function devQuestions() {
    return [
      {
        id: 'dev1', topicId: 'zahlendiktat', topicTitle: 'Zahlendiktat', topicEmoji: '🔢',
        prompt: 'Wie lautet die Zahl: „dreihundertfünfundvierzig“?',
        options: ['354', '345', '435'], correctLane: 1,
        hint: 'Hunderte zuerst: 300 + 45 = 345.'
      },
      {
        id: 'dev2', topicId: 'zerlegen', topicTitle: 'Zahlen zerlegen', topicEmoji: '🧩',
        prompt: 'Setze 458 000 richtig zusammen!',
        options: ['40 000 + 5 000 + 800', '4 000 + 500 + 80', '400 000 + 50 000 + 8 000'], correctLane: 2,
        hint: '4 = Hunderttausender, 5 = Zehntausender, 8 = Tausender.'
      },
      {
        id: 'dev3', topicId: 'rechenstrich', topicTitle: 'Rechenstrich', topicEmoji: '✏️',
        prompt: '250 + 175 = ?',
        options: ['425', '325', '435'], correctLane: 0,
        hint: '250 + 100 = 350, plus 75 = 425.'
      }
    ];
  }

  function setPaused(p) {
    paused = !!p;
    document.body.classList.toggle('paused', paused);
    pauseOverlay.classList.toggle('hidden', !paused);
    if (paused) flushSave();
  }

  // ---------------------------------------------------------------- input wiring
  function setupInput() {
    function canvasHandler(e) {
      e.preventDefault(); e.stopPropagation();
      var touches = e.touches && e.touches.length ? e.touches : null;
      var px, py;
      if (touches) { px = touches[0].clientX; py = touches[0].clientY; }
      else { px = e.clientX; py = e.clientY; }
      canvasTap(px, py);
    }
    canvas.addEventListener('touchstart', canvasHandler, { passive: false });
    canvas.addEventListener('click', canvasHandler);

    for (var k in buildBtnEls) {
      (function (type) {
        function h(e) { e.preventDefault(); e.stopPropagation(); selectBuild(type); }
        buildBtnEls[type].addEventListener('touchstart', h, { passive: false });
        buildBtnEls[type].addEventListener('click', h);
      })(k);
    }

    function bindClick(el, fn) {
      function h(e) { e.preventDefault(); e.stopPropagation(); fn(); }
      el.addEventListener('touchstart', h, { passive: false });
      el.addEventListener('click', h);
    }

    bindClick(startBtn, function () { startGame(); });
    bindClick(waveBtnEl, startWave);
    bindClick(goldBtnEl, function () {
      if (!running || over || activeQuestion || pendingContext) return;
      startQuestion({ kind: 'gold' });
    });
    bindClick(spellIceBtnEl, function () {
      if (!running || over || activeQuestion || pendingContext) return;
      if (spellIceCd > 0) { toast('❄️ Eis-Welle lädt…', 'Bitte warte ' + Math.ceil(spellIceCd) + 's.', ''); return; }
      startQuestion({ kind: 'spell', spell: 'ice' });
    });
    bindClick(spellBlitzBtnEl, function () {
      if (!running || over || activeQuestion || pendingContext) return;
      if (spellBlitzCd > 0) { toast('⚡ Blitz-Schlag lädt…', 'Bitte warte ' + Math.ceil(spellBlitzCd) + 's.', ''); return; }
      startQuestion({ kind: 'spell', spell: 'blitz' });
    });

    bindClick(upgradeBtnEl, function () {
      if (!inspectTower) return;
      if (!upgradeTowerPaid(inspectTower)) toast('💰 Nicht genug Gold!', '', 'Löse eine Gold-Aufgabe oder nutze ⚡ Mathe-Upgrade.');
      showInspector(inspectTower);
    });
    bindClick(matheUpBtnEl, function () {
      if (!inspectTower) return;
      upgradeTowerMath(inspectTower);
    });
    bindClick(sellBtnEl, function () { if (inspectTower) sellTower(inspectTower); });
    bindClick(closeInspBtnEl, hideInspector);

    bindClick(payBtnEl, function () {
      if (!pendingBuild) return;
      var def = TOWERS[pendingBuild.type];
      if (gold < def.cost) { toast('💰 Nicht genug Gold!', '', 'Löse eine Gold-Aufgabe oder nutze 🧠 Direkt-Bau.'); return; }
      gold -= def.cost;
      placeTower(pendingBuild.type, pendingBuild.col, pendingBuild.row, 1);
      towersBuilt += 1;
      send('soundEvent', { kind: 'build' });
      hideBuildConfirm();
      cancelBuildMode();
      updateHUD();
      scheduleSave();
    });
    bindClick(bcMathBtnEl, function () {
      if (!pendingBuild) return;
      startQuestion({ kind: 'build', type: pendingBuild.type, col: pendingBuild.col, row: pendingBuild.row });
    });
    bindClick(bcCancelBtnEl, function () { hideBuildConfirm(); hoverTile = null; });

    bindClick(speedBtnEl, function () {
      speedMult = speedMult === 1 ? 2 : 1;
      speedBtnEl.textContent = speedMult + '×';
    });
    bindClick(pauseBtnEl, function () { setPaused(!paused); });
    bindClick(resumeBtn, function () { setPaused(false); });

    bindClick(endlessBtn, function () {
      endlessMode = true;
      runWon = false; // run continues — no summary yet
      victoryOverlay.classList.add('hidden');
      waveBtnEl.textContent = '▶ Welle ' + wave + ' starten';
      waveBtnEl.classList.remove('hidden');
      updateHUD();
    });
    bindClick(replayBtn, function () { resetRun(mapId); });
    bindClick(mapsBtn, function () { sendSessionSummary(true); resetRun(null); });
    bindClick(doneBtn, function () { sendSessionSummary(true); resetRun(null); });
    bindClick(againBtn, function () { resetRun(mapId); });

    for (var mk in mapBtnEls) {
      (function (id) {
        bindClick(mapBtnEls[id], function () { setupMap(id); });
      })(mk);
    }

    for (var i = 0; i < 3; i++) {
      (function (idx) {
        function handler(e) {
          e.preventDefault(); e.stopPropagation();
          answerQuestion(idx);
        }
        ansEls[idx].addEventListener('touchstart', handler, { passive: false });
        ansEls[idx].addEventListener('click', handler);
      })(i);
    }
    if (cancelBtnEl) {
      cancelBtnEl.addEventListener('touchstart', function (e) {
        e.preventDefault(); e.stopPropagation(); cancelQuestion();
      }, { passive: false });
      cancelBtnEl.addEventListener('click', function (e) {
        e.preventDefault(); e.stopPropagation(); cancelQuestion();
      });
    }

    window.addEventListener('resize', resize);
    window.addEventListener('orientationchange', resize);
  }

  // ---------------------------------------------------------------- rendering
  var personalBest = 0;

  // --- Baked 3D sprites (Blender MCP pipeline) with procedural fallback ---
  var SPRITES = {};
  var SPRITE_NAMES = ['tower_arrow_1', 'tower_arrow_2', 'tower_arrow_3',
    'tower_ice_1', 'tower_ice_2', 'tower_ice_3',
    'tower_cannon_1', 'tower_cannon_2', 'tower_cannon_3',
    'tower_bolt_1', 'tower_bolt_2', 'tower_bolt_3',
    'enemy_slime', 'enemy_sprinter', 'enemy_golem', 'enemy_boss', 'castle'];
  function loadSprites() {
    if (typeof Image !== 'function') return; // headless test sandbox keeps procedural fallback
    SPRITE_NAMES.forEach(function (n) {
      var img = new Image();
      img.onload = function () { SPRITES[n] = img; };
      img.src = 'assets/sprites/' + n + '.png';
    });
  }
  function drawSprite(name, cx, cy, size) {
    var s = SPRITES[name];
    if (!s || !s.complete || !s.naturalWidth) return false;
    ctx.drawImage(s, cx - size / 2, cy - size / 2, size, size);
    return true;
  }

  function draw() {
    var m = MAPS[mapId];
    var g = geometry();
    ctx.clearRect(0, 0, viewW, viewH);

    // board backdrop
    ctx.fillStyle = m.bg;
    ctx.fillRect(g.ox - 8, g.oy - 8, GRID_W * g.tile + 16, GRID_H * g.tile + 16);

    var col, row, x, y;
    // subtle decor dots on buildable tiles
    ctx.fillStyle = m.bgDot;
    for (row = 0; row < GRID_H; row++) {
      for (col = 0; col < GRID_W; col++) {
        if (isPath(col, row)) continue;
        x = g.ox + col * g.tile; y = g.oy + row * g.tile;
        ctx.fillRect(x + g.tile * 0.45, y + g.tile * 0.45, 3, 3);
      }
    }

    // path tiles
    for (var key in pathTiles) {
      var parts = key.split(',');
      col = parseInt(parts[0], 10); row = parseInt(parts[1], 10);
      x = g.ox + col * g.tile; y = g.oy + row * g.tile;
      ctx.fillStyle = m.path;
      ctx.fillRect(x + 1, y + 1, g.tile - 2, g.tile - 2);
      ctx.strokeStyle = m.pathEdge;
      ctx.lineWidth = 2;
      ctx.strokeRect(x + 2, y + 2, g.tile - 4, g.tile - 4);
    }

    // spawn portal
    var spawn = m.waypoints[0];
    ctx.fillStyle = 'rgba(10, 16, 50, 0.75)';
    ctx.beginPath();
    ctx.arc(g.ox + (spawn[0] + 0.5) * g.tile, g.oy + (spawn[1] + 0.5) * g.tile, g.tile * 0.32, 0, Math.PI * 2);
    ctx.fill();
    ctx.font = Math.floor(g.tile * 0.5) + 'px -apple-system, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText('🌀', g.ox + (spawn[0] + 0.5) * g.tile, g.oy + (spawn[1] + 0.5) * g.tile);

    // castle
    var castle = m.waypoints[m.waypoints.length - 1];
    if (!drawSprite('castle', g.ox + (castle[0] + 0.5) * g.tile,
                    g.oy + (castle[1] + 0.5) * g.tile - g.tile * 0.1, g.tile * 1.7)) {
      ctx.font = Math.floor(g.tile * 0.8) + 'px -apple-system, sans-serif';
      ctx.fillText('🏰', g.ox + (castle[0] + 0.5) * g.tile, g.oy + (castle[1] + 0.5) * g.tile);
    }

    // range preview (build mode hover / inspector selection)
    var previewTower = null, previewType = null;
    if (buildMode && hoverTile && isBuildable(hoverTile.col, hoverTile.row)) {
      previewType = buildMode;
      previewTower = { col: hoverTile.col, row: hoverTile.row, type: buildMode, level: 1 };
    } else if (inspectTower) {
      previewTower = inspectTower;
    }
    if (previewTower) {
      var stats = TOWERS[previewTower.type].levels[previewTower.level - 1];
      ctx.beginPath();
      ctx.arc(g.ox + (previewTower.col + 0.5) * g.tile, g.oy + (previewTower.row + 0.5) * g.tile,
              stats.range * g.tile, 0, Math.PI * 2);
      ctx.fillStyle = 'rgba(255, 234, 0, 0.12)';
      ctx.fill();
      ctx.strokeStyle = 'rgba(255, 234, 0, 0.65)';
      ctx.lineWidth = 2;
      ctx.stroke();
    }

    // towers
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    for (var i = 0; i < towers.length; i++) {
      var t = towers[i];
      x = g.ox + (t.col + 0.5) * g.tile; y = g.oy + (t.row + 0.5) * g.tile;
      ctx.fillStyle = 'rgba(10, 16, 50, 0.35)';
      ctx.fillRect(x - g.tile * 0.36, y + g.tile * 0.28, g.tile * 0.72, g.tile * 0.1);
      if (!drawSprite('tower_' + t.type + '_' + t.level, x, y - g.tile * 0.08, g.tile * 1.05)) {
        ctx.font = Math.floor(g.tile * 0.62) + 'px -apple-system, sans-serif';
        ctx.fillText(TOWERS[t.type].emoji, x, y - g.tile * 0.05);
      }
      // level pips
      ctx.fillStyle = '#ffea00';
      for (var pip = 0; pip < t.level; pip++) {
        ctx.fillRect(x - g.tile * 0.22 + pip * g.tile * 0.16, y + g.tile * 0.3, g.tile * 0.1, g.tile * 0.08);
      }
    }

    // enemies
    for (i = 0; i < enemies.length; i++) {
      var e = enemies[i];
      var def = ENEMIES[e.type];
      x = g.ox + e.x * g.tile; y = g.oy + e.y * g.tile;
      var r = (e.boss ? 0.42 : e.type === 'sprinter' ? 0.24 : 0.3) * g.tile;
      if (!drawSprite('enemy_' + e.type, x, y, r * 2.4)) {
        ctx.beginPath();
        ctx.arc(x, y, r, 0, Math.PI * 2);
        ctx.fillStyle = def.color;
        ctx.fill();
        ctx.strokeStyle = 'rgba(10, 16, 50, 0.6)';
        ctx.lineWidth = 2;
        ctx.stroke();
        // eyes
        ctx.fillStyle = '#101632';
        ctx.fillRect(x - r * 0.35, y - r * 0.25, r * 0.16, r * 0.16);
        ctx.fillRect(x + r * 0.19, y - r * 0.25, r * 0.16, r * 0.16);
      }
      // frozen / slowed tint
      if (e.freezeTimer > 0 || e.slowTimer > 0) {
        ctx.beginPath();
        ctx.arc(x, y, r, 0, Math.PI * 2);
        ctx.fillStyle = 'rgba(159, 232, 255, 0.45)';
        ctx.fill();
      }
      // Mathe-Schild glow
      if (e.shield) {
        ctx.beginPath();
        ctx.arc(x, y, r + g.tile * 0.12, 0, Math.PI * 2);
        ctx.strokeStyle = '#5fe3d7';
        ctx.lineWidth = 3;
        ctx.stroke();
      }
      // HP bar
      var hpW = g.tile * 0.7, frac = clamp(e.hp / e.maxHp, 0, 1);
      ctx.fillStyle = 'rgba(10, 16, 50, 0.7)';
      ctx.fillRect(x - hpW / 2, y - r - g.tile * 0.22, hpW, 4);
      ctx.fillStyle = frac > 0.5 ? '#3d9432' : frac > 0.25 ? '#ffd23a' : '#d4453a';
      ctx.fillRect(x - hpW / 2, y - r - g.tile * 0.22, hpW * frac, 4);
    }

    // projectiles
    for (i = 0; i < projectiles.length; i++) {
      var p = projectiles[i];
      x = g.ox + p.x * g.tile; y = g.oy + p.y * g.tile;
      ctx.beginPath();
      ctx.arc(x, y, g.tile * (p.type === 'cannon' ? 0.14 : 0.1), 0, Math.PI * 2);
      ctx.fillStyle = p.type === 'ice' ? '#9fe8ff' : p.type === 'cannon' ? '#333' : '#ffea00';
      ctx.fill();
    }

    // lightning bolts
    for (i = 0; i < bolts.length; i++) {
      var b = bolts[i];
      ctx.strokeStyle = '#ffe14d';
      ctx.lineWidth = 3;
      ctx.beginPath();
      for (var j = 0; j < b.pts.length; j++) {
        var bx = g.ox + b.pts[j].x * g.tile, by = g.oy + b.pts[j].y * g.tile;
        if (j === 0) ctx.moveTo(bx, by); else ctx.lineTo(bx, by);
      }
      ctx.stroke();
    }

    // splash / ice pulses
    for (i = 0; i < pulses.length; i++) {
      var pu = pulses[i];
      var pr = pu.r * g.tile * clamp(pu.age / 0.4, 0, 1);
      ctx.beginPath();
      ctx.arc(g.ox + pu.x * g.tile, g.oy + pu.y * g.tile, Math.max(2, pr), 0, Math.PI * 2);
      ctx.strokeStyle = pu.color;
      ctx.lineWidth = 3;
      ctx.stroke();
    }

    // particles
    for (i = 0; i < particles.length; i++) {
      var pa = particles[i];
      ctx.fillStyle = pa.color;
      ctx.fillRect(g.ox + pa.x * g.tile - 2, g.oy + pa.y * g.tile - 2, 4, 4);
    }

    // floating text
    ctx.font = 'bold ' + Math.floor(g.tile * 0.28) + 'px -apple-system, sans-serif';
    ctx.textAlign = 'center';
    for (i = 0; i < floats.length; i++) {
      var f = floats[i];
      var fy = g.oy + f.y * g.tile - f.age * g.tile * 0.8;
      ctx.fillStyle = f.color;
      ctx.fillText(f.text, g.ox + f.x * g.tile, fy);
    }
  }

  // ---------------------------------------------------------------- Swift ↔ JS bridge API
  window.MathTower = {
    configure: function (cfg) {
      try {
        cfg = cfg || {};
        if (cfg.name) {
          startNameEl.textContent = 'Hallo ' + cfg.name + '! Baue Türme und stoppe die Wellen!';
        }
        if (cfg.accentHex) {
          document.documentElement.style.setProperty('--tower-accent', cfg.accentHex);
        }
        if (cfg.highContrast) document.body.classList.add('hc');
        if (typeof cfg.highScore === 'number') personalBest = cfg.highScore;
        if (cfg.savedRun) {
          applySavedRun(cfg.savedRun);
        } else if (started) {
          // profile switch without a save for the new child → fresh battlefield
          resetRun(null);
        }
        updateHUD();
      } catch (e) {
        send('error', { message: 'configure: ' + (e && e.message) });
      }
    },
    enqueueQuestions: function (qs) {
      try {
        if (Array.isArray(qs)) {
          for (var i = 0; i < qs.length; i++) questionQueue.push(qs[i]);
        }
        // A trigger that waited for questions opens immediately — never drop a tap.
        if (pendingContext && !activeQuestion && questionQueue.length > 0) {
          var ctx = pendingContext;
          pendingContext = null;
          startQuestion(ctx);
        }
      } catch (e) {
        send('error', { message: 'enqueueQuestions: ' + (e && e.message) });
      }
    },
    setTopicReset: function (payload) {
      try {
        questionQueue = [];
        var list = Array.isArray(payload) ? payload : (payload && payload.questions);
        if (Array.isArray(list)) {
          for (var i = 0; i < list.length; i++) questionQueue.push(list[i]);
        }
        // battlefield & run stay — only the question pool refreshes
      } catch (e) {
        send('error', { message: 'setTopicReset: ' + (e && e.message) });
      }
    },
    resetGame: function () { resetRun(null); },
    setPaused: function (p) { setPaused(p); },
    flushSave: function () { flushSave(); },
    // Test/QA hook: headless runtime tests + browser console debugging
    _test: {
      state: function () {
        return {
          running: running, paused: paused, over: over, started: started,
          mapId: mapId, wave: wave, waveActive: waveActive, wavesCleared: wavesCleared,
          endlessMode: endlessMode, hearts: hearts, gold: gold, score: score,
          streak: streakCount, bestStreak: bestStreak,
          mathSolved: mathSolved, totalPrompts: totalPrompts, towersBuilt: towersBuilt,
          queueLength: questionQueue.length,
          feuer: Math.round(feuerTimer * 10) / 10,
          enemies: enemies.length,
          spellIceCd: Math.round(spellIceCd * 10) / 10,
          spellBlitzCd: Math.round(spellBlitzCd * 10) / 10,
          duelCd: Math.round(duelCd * 10) / 10,
          speed: speedMult
        };
      },
      startGame: function () { startGame(); },
      setMap: function (id) { setupMap(id); return mapId; },
      towers: function () {
        return towers.map(function (t) {
          return { type: t.type, col: t.col, row: t.row, level: t.level, invested: t.invested };
        });
      },
      enemies: function () {
        return enemies.map(function (e) {
          return {
            id: e.id, type: e.type, hp: Math.round(e.hp), maxHp: e.maxHp,
            shield: e.shield, x: e.x, y: e.y, dist: e.dist,
            freeze: Math.round(e.freezeTimer * 10) / 10
          };
        });
      },
      spawnEnemy: function (type, waveNumber) {
        var e = spawnEnemy(type, typeof waveNumber === 'number' ? waveNumber : 1);
        return e.id;
      },
      damageEnemy: function (id, dmg, source) {
        for (var i = 0; i < enemies.length; i++) {
          if (enemies[i].id === id) {
            damageEnemy(enemies[i], dmg, source || 'test');
            return enemies[i].hp > 0 ? Math.round(enemies[i].hp) : 0;
          }
        }
        return null;
      },
      tileBuildable: function (col, row) { return isBuildable(col, row); },
      selectBuild: function (type) { selectBuild(type); return buildMode; },
      tapTile: function (col, row) { handleTileTap(col, row); },
      tapEnemy: function (id) {
        for (var i = 0; i < enemies.length; i++) {
          if (enemies[i].id === id) { handleEnemyTap(enemies[i]); return true; }
        }
        return false;
      },
      payBuild: function () {
        if (!pendingBuild) return false;
        var def = TOWERS[pendingBuild.type];
        if (gold < def.cost) return false;
        gold -= def.cost;
        placeTower(pendingBuild.type, pendingBuild.col, pendingBuild.row, 1);
        towersBuilt += 1;
        send('soundEvent', { kind: 'build' });
        hideBuildConfirm();
        cancelBuildMode();
        updateHUD();
        return true;
      },
      mathBuild: function () {
        if (!pendingBuild) return false;
        startQuestion({ kind: 'build', type: pendingBuild.type, col: pendingBuild.col, row: pendingBuild.row });
        return true;
      },
      cancelBuildPanel: function () { hideBuildConfirm(); },
      openGold: function () { startQuestion({ kind: 'gold' }); },
      openUpgrade: function (col, row) {
        var t = towerAt(col, row);
        if (!t) return false;
        showInspector(t);
        return upgradeTowerMath(t);
      },
      upgradePaid: function (col, row) {
        var t = towerAt(col, row);
        if (!t) return false;
        return upgradeTowerPaid(t);
      },
      sellTowerAt: function (col, row) {
        var t = towerAt(col, row);
        if (!t) return false;
        sellTower(t);
        return true;
      },
      castSpell: function (kind) {
        if (kind === 'ice') { if (spellIceCd > 0) return false; startQuestion({ kind: 'spell', spell: 'ice' }); }
        else if (kind === 'blitz') { if (spellBlitzCd > 0) return false; startQuestion({ kind: 'spell', spell: 'blitz' }); }
        return true;
      },
      startWave: function () { startWave(); },
      setSpeed: function (s) { speedMult = (s === 2) ? 2 : 1; speedBtnEl.textContent = speedMult + '×'; },
      cancelQuestion: function () { cancelQuestion(); },
      answerQuestion: function (i) { answerQuestion(i); },
      geometry: function () { return geometry(); },
      pathTiles: function () {
        var out = [];
        for (var key in pathTiles) out.push(key);
        return out;
      }
    }
  };

  // ---------------------------------------------------------------- main loop & boot
  var lastTime = 0;
  function loop(now) {
    requestAnimationFrame(loop);
    var dt = lastTime ? Math.min(0.05, (now - lastTime) / 1000) : 0.016;
    lastTime = now;
    var simulating = running && !paused && !over && !activeQuestion && !pendingContext;
    if (simulating) {
      var sdt = dt * speedMult;
      // enemies
      for (var i = enemies.length - 1; i >= 0; i--) {
        var e = enemies[i];
        if (!e) continue; // a leak may have cleared the field (game over)
        if (e.freezeTimer > 0) e.freezeTimer = Math.max(0, e.freezeTimer - sdt);
        if (e.slowTimer > 0) {
          e.slowTimer = Math.max(0, e.slowTimer - sdt);
          if (e.slowTimer <= 0) e.slowMult = 1;
        }
        e.dist += enemySpeed(e) * sdt;
        if (e.dist >= pathLen) {
          leakEnemy(e);
          if (over) break; // castle fell — stop processing this frame
        } else {
          var pos = positionAtDist(e.dist);
          e.x = pos.x; e.y = pos.y;
        }
      }
      updateSpawns(sdt);
      for (i = 0; i < towers.length; i++) towerFire(towers[i], sdt);
      updateProjectiles(sdt);
      if (feuerTimer > 0) feuerTimer = Math.max(0, feuerTimer - sdt);
      if (spellIceCd > 0) spellIceCd = Math.max(0, spellIceCd - sdt);
      if (spellBlitzCd > 0) spellBlitzCd = Math.max(0, spellBlitzCd - sdt);
      if (duelCd > 0) duelCd = Math.max(0, duelCd - sdt);
    }
    updateEffects(dt);
    hudTimer += dt;
    if (hudTimer >= 0.25) { hudTimer = 0; updateHUD(); }
    draw();
  }
  var hudTimer = 0;

  function boot() {
    loadSprites();
    resize();
    setupMap('wiese');
    setupInput();
    updateHUD();
    if (!hasBridge) questionQueue = devQuestions();
    window.addEventListener('pagehide', function () { flushSave(); });
    send('ready', {});
    requestAnimationFrame(loop);
  }

  try {
    boot();
  } catch (e) {
    send('error', { message: 'boot: ' + (e && e.message) });
    throw e;
  }
})();