/*
 * MatheCraft — voxel mining & building × 4th-grade math.
 * Offline Three.js (r149 UMD) inside WKWebView. No external assets:
 * the texture atlas is painted procedurally onto a canvas at boot.
 *
 * Bridge (JS → Swift):  ready, requestQuestions, mathResult, blockEvent,
 *                       saveWorld, sessionSummary, error
 * Bridge (Swift → JS):  window.MathCraft.{configure, enqueueQuestions,
 *                       setTopicReset, setPaused, flushSave, resetWorld}
 */
(function () {
  'use strict';

  // ---------------------------------------------------------------- bridge
  var hasBridge = typeof window.webkit !== 'undefined' &&
                  window.webkit.messageHandlers &&
                  window.webkit.messageHandlers.mathCraft;

  function send(type, payload) {
    var msg = Object.assign({ type: type }, payload || {});
    if (hasBridge) {
      try { window.webkit.messageHandlers.mathCraft.postMessage(msg); }
      catch (e) { /* dev browser */ }
    }
  }

  // ---------------------------------------------------------------- constants
  var WORLD_X = 32, WORLD_Y = 16, WORLD_Z = 32;
  var CHUNK = 16;
  var REACH = 5;

  var B = {
    AIR: 0, GRASS: 1, DIRT: 2, STONE: 3, WOOD: 4, LEAVES: 5, SAND: 6,
    WATER: 7, PLANK: 8, BRICK: 9, GLASS: 10, GLOWSTONE: 11,
    COAL: 12, IRON: 13, GOLD: 14, DIAMOND: 15, PEDESTAL: 16
  };
  var ORE_IDS = [B.COAL, B.IRON, B.GOLD, B.DIAMOND];

  // Atlas tiles (16px each, 16 per row, 2 rows → 256×32 canvas).
  var T = {
    GRASS_TOP: 0, GRASS_SIDE: 1, DIRT: 2, STONE: 3, WOOD_SIDE: 4, WOOD_TOP: 5,
    LEAVES: 6, SAND: 7, WATER: 8, PLANK: 9, BRICK: 10, GLASS: 11,
    GLOWSTONE: 12, COAL: 13, IRON: 14, GOLD: 15, DIAMOND: 16, PEDESTAL: 17
  };

  // Per-block face tiles: { top, bottom, side }
  var FACE_TILES = {};
  FACE_TILES[B.GRASS]     = { top: T.GRASS_TOP, bottom: T.DIRT, side: T.GRASS_SIDE };
  FACE_TILES[B.DIRT]      = { top: T.DIRT, bottom: T.DIRT, side: T.DIRT };
  FACE_TILES[B.STONE]     = { top: T.STONE, bottom: T.STONE, side: T.STONE };
  FACE_TILES[B.WOOD]      = { top: T.WOOD_TOP, bottom: T.WOOD_TOP, side: T.WOOD_SIDE };
  FACE_TILES[B.LEAVES]    = { top: T.LEAVES, bottom: T.LEAVES, side: T.LEAVES };
  FACE_TILES[B.SAND]      = { top: T.SAND, bottom: T.SAND, side: T.SAND };
  FACE_TILES[B.WATER]     = { top: T.WATER, bottom: T.WATER, side: T.WATER };
  FACE_TILES[B.PLANK]     = { top: T.PLANK, bottom: T.PLANK, side: T.PLANK };
  FACE_TILES[B.BRICK]     = { top: T.BRICK, bottom: T.BRICK, side: T.BRICK };
  FACE_TILES[B.GLASS]     = { top: T.GLASS, bottom: T.GLASS, side: T.GLASS };
  FACE_TILES[B.GLOWSTONE] = { top: T.GLOWSTONE, bottom: T.GLOWSTONE, side: T.GLOWSTONE };
  FACE_TILES[B.COAL]      = { top: T.COAL, bottom: T.COAL, side: T.COAL };
  FACE_TILES[B.IRON]      = { top: T.IRON, bottom: T.IRON, side: T.IRON };
  FACE_TILES[B.GOLD]      = { top: T.GOLD, bottom: T.GOLD, side: T.GOLD };
  FACE_TILES[B.DIAMOND]   = { top: T.DIAMOND, bottom: T.DIAMOND, side: T.DIAMOND };
  FACE_TILES[B.PEDESTAL]  = { top: T.PEDESTAL, bottom: T.PEDESTAL, side: T.PEDESTAL };

  // Solid = collidable & raycast-hittable. Water is pass-through.
  function isSolid(id) { return id !== B.AIR && id !== B.WATER; }
  // Neighbours that do NOT cull a face (transparent-ish).
  function isCullable(id) { return id === B.AIR || id === B.WATER || id === B.GLASS; }

  // Classic voxel face table: outward CCW winding, per-corner UVs.
  var FACES = [
    { dir: [-1, 0, 0], corners: [[0,1,0],[0,0,0],[0,1,1],[0,0,1]], uvs: [[0,1],[0,0],[1,1],[1,0]] },
    { dir: [ 1, 0, 0], corners: [[1,1,1],[1,0,1],[1,1,0],[1,0,0]], uvs: [[1,1],[1,0],[0,1],[0,0]] },
    { dir: [0, -1, 0], corners: [[1,0,1],[0,0,1],[1,0,0],[0,0,0]], uvs: [[1,1],[0,1],[1,0],[0,0]] },
    { dir: [0,  1, 0], corners: [[0,1,1],[1,1,1],[0,1,0],[1,1,0]], uvs: [[0,1],[1,1],[0,0],[1,0]] },
    { dir: [0, 0, -1], corners: [[0,0,0],[0,1,0],[1,0,0],[1,1,0]], uvs: [[0,0],[0,1],[1,0],[1,1]] },
    { dir: [0, 0,  1], corners: [[0,0,1],[1,0,1],[0,1,1],[1,1,1]], uvs: [[0,0],[1,0],[0,1],[1,1]] }
  ];

  // ---------------------------------------------------------------- PRNG
  function mulberry32(a) {
    return function () {
      a |= 0; a = (a + 0x6D2B79F5) | 0;
      var t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  // ---------------------------------------------------------------- DOM
  function $(id) { return document.getElementById(id); }
  var glRoot = $('gl');
  var hudEl = $('hud'), modeLineEl = $('modeLine'), statLineEl = $('statLine'), heartsEl = $('heartsLine');
  var hotbarEl = $('hotbar');
  var joyZone = $('joyZone'), lookZone = $('lookZone'), joyBase = $('joyBase'), joyKnob = $('joyKnob');
  var questionOverlay = $('questionOverlay'), qTopicEl = $('qTopic'), qPromptEl = $('qPrompt');
  var ansEls = [$('ans0'), $('ans1'), $('ans2')];
  var feedbackCard = $('feedbackCard'), fbTitle = $('fbTitle'), fbAnswer = $('fbAnswer'), fbHint = $('fbHint');
  var startOverlay = $('startOverlay'), pauseOverlay = $('pauseOverlay'), overOverlay = $('overOverlay');
  var startNameEl = $('startName'), overTitle = $('overTitle'), overStats = $('overStats');
  var modeKreativBtn = $('modeKreativ'), modeAbenteuerBtn = $('modeAbenteuer');
  var compassLineEl = $('compassLine');
  var craftBtnEl = $('craftBtn'), craftPickerEl = $('craftPicker'), refillPillEl = $('refillPill');
  var goldRauschLineEl = $('goldRauschLine'), cancelBtnEl = $('cancelBtn');

  // ---------------------------------------------------------------- texture atlas
  var atlasCanvas = null, atlasTexture = null;

  function paintAtlas() {
    atlasCanvas = document.createElement('canvas');
    atlasCanvas.width = 256;
    atlasCanvas.height = 32;
    var ctx = atlasCanvas.getContext('2d');
    ctx.clearRect(0, 0, 256, 32);

    function cell(tile) { return { ox: (tile % 16) * 16, oy: Math.floor(tile / 16) * 16 }; }
    function rand(tile, salt) { return mulberry32(tile * 7919 + salt * 104729 + 13); }
    function fill(c, color) { ctx.fillStyle = color; ctx.fillRect(c.ox, c.oy, 16, 16); }
    function dot(c, x, y, color) { ctx.fillStyle = color; ctx.fillRect(c.ox + x, c.oy + y, 1, 1); }
    function noise(c, r, base, colors, count) {
      fill(c, base);
      for (var i = 0; i < count; i++) {
        dot(c, Math.floor(r() * 16), Math.floor(r() * 16), colors[Math.floor(r() * colors.length)]);
      }
    }

    var c, r, i, x, y;

    c = cell(T.GRASS_TOP); r = rand(T.GRASS_TOP, 1);
    noise(c, r, '#58a832', ['#4c9a2b', '#66b93d', '#3f8a24'], 40);

    c = cell(T.GRASS_SIDE); r = rand(T.GRASS_SIDE, 2);
    noise(c, r, '#8a5a2b', ['#7c4f24', '#96653a'], 30);
    for (x = 0; x < 16; x++) {
      var capH = 3 + (r() < 0.5 ? 1 : 0);
      for (y = 0; y < capH; y++) dot(c, x, y, y === capH - 1 ? '#4c9a2b' : '#58a832');
    }

    c = cell(T.DIRT); r = rand(T.DIRT, 3);
    noise(c, r, '#8a5a2b', ['#7c4f24', '#96653a', '#6e4520'], 45);

    c = cell(T.STONE); r = rand(T.STONE, 4);
    noise(c, r, '#8b8b8b', ['#7d7d7d', '#9a9a9a', '#6f6f6f'], 45);

    c = cell(T.WOOD_SIDE); r = rand(T.WOOD_SIDE, 5);
    noise(c, r, '#6b4a26', ['#5d3f1f', '#7a5530'], 20);
    ctx.fillStyle = '#5d3f1f';
    for (x = 0; x < 16; x += 4) ctx.fillRect(c.ox + x, c.oy, 1, 16);

    c = cell(T.WOOD_TOP); r = rand(T.WOOD_TOP, 6);
    noise(c, r, '#9c6b30', ['#8a5c28', '#a97a3c'], 25);
    ctx.fillStyle = '#7a5530';
    ctx.fillRect(c.ox + 3, c.oy + 3, 10, 1); ctx.fillRect(c.ox + 3, c.oy + 12, 10, 1);
    ctx.fillRect(c.ox + 3, c.oy + 4, 1, 8); ctx.fillRect(c.ox + 12, c.oy + 4, 1, 8);
    ctx.fillRect(c.ox + 6, c.oy + 6, 4, 1); ctx.fillRect(c.ox + 6, c.oy + 9, 4, 1);
    ctx.fillRect(c.ox + 6, c.oy + 7, 1, 2); ctx.fillRect(c.ox + 9, c.oy + 7, 1, 2);

    c = cell(T.LEAVES); r = rand(T.LEAVES, 7);
    noise(c, r, '#3e7a24', ['#356a1d', '#48892c', '#2c5a16'], 55);

    c = cell(T.SAND); r = rand(T.SAND, 8);
    noise(c, r, '#e7d9a0', ['#dcc98e', '#f0e4b2'], 45);

    c = cell(T.WATER); r = rand(T.WATER, 9);
    noise(c, r, '#3a7de0', ['#3472cf', '#4a8ce8'], 30);
    ctx.fillStyle = '#5b9bee';
    for (y = 2; y < 16; y += 5) {
      for (x = (y % 2); x < 16; x += 3) ctx.fillRect(c.ox + x, c.oy + y, 2, 1);
    }

    c = cell(T.PLANK); r = rand(T.PLANK, 10);
    noise(c, r, '#b7844a', ['#a97a42', '#c29158'], 25);
    ctx.fillStyle = '#8a5c28';
    for (y = 3; y < 16; y += 4) ctx.fillRect(c.ox, c.oy + y, 16, 1);

    c = cell(T.BRICK); r = rand(T.BRICK, 11);
    noise(c, r, '#a4483c', ['#964136', '#b05548'], 25);
    ctx.fillStyle = '#d8cfc4';
    for (y = 0; y < 16; y += 4) ctx.fillRect(c.ox, c.oy + y, 16, 1);
    for (i = 0; i < 4; i++) {
      var off = (i % 2) * 4;
      for (x = off; x < 16; x += 8) ctx.fillRect(c.ox + x, c.oy + i * 4 + 1, 1, 3);
    }

    c = cell(T.GLASS); r = rand(T.GLASS, 12);
    noise(c, r, '#cfe8f5', ['#bcd9ea', '#dff0fa'], 15);
    ctx.fillStyle = '#eef8ff';
    ctx.fillRect(c.ox, c.oy, 16, 1); ctx.fillRect(c.ox, c.oy + 15, 16, 1);
    ctx.fillRect(c.ox, c.oy, 1, 16); ctx.fillRect(c.ox + 15, c.oy, 1, 16);
    ctx.fillRect(c.ox + 3, c.oy + 3, 1, 5); ctx.fillRect(c.ox + 4, c.oy + 2, 1, 5);

    c = cell(T.GLOWSTONE); r = rand(T.GLOWSTONE, 13);
    noise(c, r, '#f7d23e', ['#e8b92c', '#fbe27a', '#d99f22'], 55);

    function ore(tile, salt, blob, blobDark) {
      var cc = cell(tile), rr = rand(tile, salt);
      noise(cc, rr, '#8b8b8b', ['#7d7d7d', '#9a9a9a'], 35);
      for (i = 0; i < 7; i++) {
        var bx = 1 + Math.floor(rr() * 13), by = 1 + Math.floor(rr() * 13);
        ctx.fillStyle = blob; ctx.fillRect(cc.ox + bx, cc.oy + by, 2, 2);
        ctx.fillStyle = blobDark;
        ctx.fillRect(cc.ox + bx + (rr() < 0.5 ? 0 : 1), cc.oy + by + (rr() < 0.5 ? 0 : 1), 1, 1);
      }
    }
    ore(T.COAL, 14, '#2b2b2b', '#111111');
    ore(T.IRON, 15, '#d78d59', '#b06f3f');
    ore(T.GOLD, 16, '#f7d23e', '#d99f22');
    ore(T.DIAMOND, 17, '#5fe3d7', '#37b3aa');

    // Blueprint pedestal: dark stone with a glowing cyan rune.
    c = cell(T.PEDESTAL); r = rand(T.PEDESTAL, 18);
    noise(c, r, '#3a3f52', ['#32374a', '#454b60'], 35);
    ctx.fillStyle = '#5fe3d7';
    ctx.fillRect(c.ox + 7, c.oy + 3, 2, 10);
    ctx.fillRect(c.ox + 4, c.oy + 6, 8, 2);
    ctx.fillRect(c.ox + 5, c.oy + 11, 6, 2);
    ctx.fillStyle = '#9fe8ff';
    ctx.fillRect(c.ox + 7, c.oy + 5, 2, 2);

    atlasTexture = new THREE.CanvasTexture(atlasCanvas);
    atlasTexture.magFilter = THREE.NearestFilter;
    atlasTexture.minFilter = THREE.NearestFilter;
    atlasTexture.generateMipmaps = false;
  }

  // UV rect for a tile with a half-texel inset (avoids bleeding at edges).
  function tileUV(tile) {
    var col = tile % 16, row = Math.floor(tile / 16);
    var u0 = col / 16, u1 = (col + 1) / 16;
    var v0 = 1 - (row + 1) / 2, v1 = 1 - row / 2;
    return { u0: u0 + 0.001, v0: v0 + 0.001, u1: u1 - 0.001, v1: v1 - 0.001 };
  }

  // ---------------------------------------------------------------- world data
  var world = new Uint8Array(WORLD_X * WORLD_Y * WORLD_Z);
  var seed = 12345;
  var edits = {}; // "x,y,z" -> blockId (delta map on top of generated terrain)

  function wIdx(x, y, z) { return x + WORLD_X * (z + WORLD_X * y); }

  function getBlock(x, y, z) {
    if (x < 0 || x >= WORLD_X || y < 0 || y >= WORLD_Y || z < 0 || z >= WORLD_Z) return B.AIR;
    return world[wIdx(x, y, z)];
  }

  function setBlockRaw(x, y, z, id) {
    if (x < 0 || x >= WORLD_X || y < 0 || y >= WORLD_Y || z < 0 || z >= WORLD_Z) return;
    world[wIdx(x, y, z)] = id;
  }

  // Solid for physics: world floor below y=0 counts as solid.
  function solidAt(x, y, z) {
    if (y < 0) return true;
    return isSolid(getBlock(Math.floor(x), Math.floor(y), Math.floor(z)));
  }

  // ---------------------------------------------------------------- terrain
  var heights = new Int16Array(WORLD_X * WORLD_Z);

  function generateTerrain(s) {
    seed = s;
    world.fill(B.AIR);
    edits = {};
    var rand = mulberry32(s);

    // --- value-noise heightmap (8×8 control grid) ---
    var NG = 8, ctrl = [];
    for (var i = 0; i < NG * NG; i++) ctrl.push(rand());
    function cval(ix, iz) {
      ix = Math.max(0, Math.min(NG - 1, ix));
      iz = Math.max(0, Math.min(NG - 1, iz));
      return ctrl[iz * NG + ix];
    }
    function noise2(x, z) {
      var gx = (x / WORLD_X) * (NG - 1), gz = (z / WORLD_Z) * (NG - 1);
      var x0 = Math.floor(gx), z0 = Math.floor(gz);
      var fx = gx - x0, fz = gz - z0;
      var sx = fx * fx * (3 - 2 * fx), sz = fz * fz * (3 - 2 * fz);
      var a = cval(x0, z0) * (1 - sx) + cval(x0 + 1, z0) * sx;
      var b = cval(x0, z0 + 1) * (1 - sx) + cval(x0 + 1, z0 + 1) * sx;
      return a * (1 - sz) + b * sz;
    }
    for (var z = 0; z < WORLD_Z; z++) {
      for (var x = 0; x < WORLD_X; x++) {
        heights[z * WORLD_X + x] = 2 + Math.round(noise2(x, z) * 4); // 2..6
      }
    }

    // --- pond: lowest-ish spot, 1-deep water, sandy shore ---
    var pcx = 6 + Math.floor(rand() * 20), pcz = 6 + Math.floor(rand() * 20);
    var pr = 3 + Math.floor(rand() * 2);
    for (z = 0; z < WORLD_Z; z++) {
      for (x = 0; x < WORLD_X; x++) {
        var d = Math.sqrt((x - pcx) * (x - pcx) + (z - pcz) * (z - pcz));
        if (d < pr) heights[z * WORLD_X + x] = 2;
        else if (d < pr + 1.6) heights[z * WORLD_X + x] = Math.min(heights[z * WORLD_X + x], 3);
      }
    }

    // --- stone outcrops (ore host) ---
    var outcrops = [];
    for (i = 0; i < 2; i++) {
      var ox = 4 + Math.floor(rand() * 24), oz = 4 + Math.floor(rand() * 24);
      outcrops.push({ x: ox, z: oz, r: 3 + Math.floor(rand() * 2) });
    }
    for (i = 0; i < outcrops.length; i++) {
      var oc = outcrops[i];
      for (z = 0; z < WORLD_Z; z++) {
        for (x = 0; x < WORLD_X; x++) {
          var dd = Math.sqrt((x - oc.x) * (x - oc.x) + (z - oc.z) * (z - oc.z));
          if (dd < oc.r) heights[z * WORLD_X + x] += 2 + (dd < oc.r * 0.6 ? 1 : 0);
        }
      }
    }

    // --- fill columns ---
    function nearPond(x, z) {
      var d = Math.sqrt((x - pcx) * (x - pcx) + (z - pcz) * (z - pcz));
      return d < pr + 1.6;
    }
    function inOutcrop(x, z) {
      for (var k = 0; k < outcrops.length; k++) {
        var oc2 = outcrops[k];
        var d2 = Math.sqrt((x - oc2.x) * (x - oc2.x) + (z - oc2.z) * (z - oc2.z));
        if (d2 < oc2.r) return true;
      }
      return false;
    }
    for (z = 0; z < WORLD_Z; z++) {
      for (x = 0; x < WORLD_X; x++) {
        var h = Math.min(WORLD_Y - 3, heights[z * WORLD_X + x]);
        for (var y = 0; y < h; y++) {
          var id;
          if (y === h - 1) {
            id = (nearPond(x, z) || inOutcrop(x, z) || h <= 2) ? B.SAND : B.GRASS;
            if (inOutcrop(x, z)) id = B.STONE; // rocky hilltops
          } else if (y >= h - 3) {
            id = B.DIRT;
          } else {
            id = B.STONE;
          }
          if (y === 0) id = B.STONE; // bedrock layer
          setBlockRaw(x, y, z, id);
        }
        // pond water (surface at y=2 over flattened ground)
        if (nearPond(x, z) && heights[z * WORLD_X + x] <= 2) {
          setBlockRaw(x, 2, z, B.WATER);
        }
      }
    }

    // --- oak trees on grass ---
    var trees = 5 + Math.floor(rand() * 4);
    for (i = 0; i < trees; i++) {
      var tx = 2 + Math.floor(rand() * (WORLD_X - 4));
      var tz = 2 + Math.floor(rand() * (WORLD_Z - 4));
      var th = heights[tz * WORLD_X + tx];
      if (th < 3 || nearPond(tx, tz) || inOutcrop(tx, tz)) continue;
      if (getBlock(tx, th - 1, tz) !== B.GRASS) continue;
      var trunkH = 3 + Math.floor(rand() * 2);
      var topY = Math.min(WORLD_Y - 2, th - 1 + trunkH);
      for (var ty = th - 1; ty <= topY; ty++) setBlockRaw(tx, ty, tz, B.WOOD);
      // leaf blob
      for (var ly = topY - 1; ly <= Math.min(WORLD_Y - 1, topY + 1); ly++) {
        var lr = (ly === topY + 1) ? 1 : 2;
        for (var lx = -lr; lx <= lr; lx++) {
          for (var lz = -lr; lz <= lr; lz++) {
            if (Math.abs(lx) === lr && Math.abs(lz) === lr && rand() < 0.6) continue;
            var bx3 = tx + lx, bz3 = tz + lz;
            if (bx3 < 0 || bx3 >= WORLD_X || bz3 < 0 || bz3 >= WORLD_Z) continue;
            if (ly >= WORLD_Y) continue;
            if (getBlock(bx3, ly, bz3) === B.AIR) setBlockRaw(bx3, ly, bz3, B.LEAVES);
          }
        }
      }
    }

    // --- blueprint pedestals (Pillar C): build challenges on flat ground ---
    blueprints = [];
    function flatScore(x, z, r) {
      if (x - r < 1 || x + r >= WORLD_X - 1 || z - r < 1 || z + r >= WORLD_Z - 1) return -1;
      var h0 = heights[z * WORLD_X + x];
      if (h0 < 3 || nearPond(x, z) || inOutcrop(x, z)) return -1;
      var spread = 0;
      for (var dz = -r; dz <= r; dz++) {
        for (var dx = -r; dx <= r; dx++) {
          spread = Math.max(spread, Math.abs(heights[(z + dz) * WORLD_X + (x + dx)] - h0));
        }
      }
      // no trees inside the footprint
      for (var tz2 = z - r; tz2 <= z + r; tz2++) {
        for (var tx2 = x - r; tx2 <= x + r; tx2++) {
          for (var ty2 = h0; ty2 < WORLD_Y; ty2++) {
            var tid = getBlock(tx2, ty2, tz2);
            if (tid === B.WOOD || tid === B.LEAVES) return -1;
          }
        }
      }
      return spread; // 0 = perfectly flat
    }
    function levelArea(x, z, r, h0) {
      for (var dz = -r; dz <= r; dz++) {
        for (var dx = -r; dx <= r; dx++) {
          var xx = x + dx, zz = z + dz;
          heights[zz * WORLD_X + xx] = h0;
          for (var y = 0; y < h0; y++) {
            var id2;
            if (y === h0 - 1) id2 = B.GRASS;
            else if (y >= h0 - 3) id2 = B.DIRT;
            else id2 = B.STONE;
            if (y === 0) id2 = B.STONE;
            setBlockRaw(xx, y, zz, id2);
          }
          for (var y2 = h0; y2 < WORLD_Y; y2++) setBlockRaw(xx, y2, zz, B.AIR);
        }
      }
    }
    var chosenSpots = [];
    function chooseFlatSpot(minDist) {
      var best = null, bestScore = 999;
      for (var z2 = 6; z2 < WORLD_Z - 6; z2++) {
        for (var x2 = 6; x2 < WORLD_X - 6; x2++) {
          var sc = flatScore(x2, z2, 2);
          if (sc < 0 || sc >= bestScore) continue;
          var tooClose = false;
          for (var k = 0; k < chosenSpots.length; k++) {
            if (Math.abs(chosenSpots[k].x - x2) + Math.abs(chosenSpots[k].z - z2) < minDist) { tooClose = true; break; }
          }
          if (tooClose) continue;
          bestScore = sc; best = { x: x2, z: z2 };
        }
      }
      return best;
    }
    function ringCells(px, pz, r, y, skipDoor, blockId) {
      var cells = [];
      for (var dz = -r; dz <= r; dz++) {
        for (var dx = -r; dx <= r; dx++) {
          if (Math.max(Math.abs(dx), Math.abs(dz)) !== r) continue; // perimeter only
          if (skipDoor && dx === 0 && dz === -r) continue; // doorway gap
          cells.push([px + dx, y, pz + dz, blockId]);
        }
      }
      return cells;
    }
    function fullCells(px, pz, r, y, blockId) {
      var cells = [];
      for (var dz = -r; dz <= r; dz++) {
        for (var dx = -r; dx <= r; dx++) cells.push([px + dx, y, pz + dz, blockId]);
      }
      return cells;
    }

    // --- Kleines Haus: 5×5 footprint, 4 layers, 71 blocks ---
    var houseSpot = chooseFlatSpot(0);
    if (houseSpot) {
      chosenSpots.push(houseSpot);
      var hpy = heights[houseSpot.z * WORLD_X + houseSpot.x];
      levelArea(houseSpot.x, houseSpot.z, 2, hpy);
      var hpx = houseSpot.x, hpz = houseSpot.z;
      setBlockRaw(hpx, hpy, hpz, B.PEDESTAL);
      var hL3 = ringCells(hpx, hpz, 2, hpy + 2, true, B.PLANK);
      for (var hc = 0; hc < hL3.length; hc++) {
        var cell3 = hL3[hc];
        var isSideMid = (Math.abs(cell3[0] - hpx) === 2 && cell3[2] === hpz) || (cell3[0] === hpx && cell3[2] === hpz + 2);
        if (isSideMid) cell3[3] = B.GLASS;
      }
      blueprints.push({
        key: 'haus', name: 'Kleines Haus', emoji: '🏠',
        pos: { x: hpx, y: hpy, z: hpz },
        layers: [
          { label: 'Fundament', cells: ringCells(hpx, hpz, 2, hpy, false, B.STONE) },
          { label: 'Wände', cells: ringCells(hpx, hpz, 2, hpy + 1, true, B.PLANK) },
          { label: 'Fenster', cells: hL3 },
          { label: 'Dach', cells: fullCells(hpx, hpz, 2, hpy + 3, B.BRICK) }
        ]
      });
    }

    // --- Wachturm: 3×3 footprint, 3 layers, 33 blocks ---
    var towerSpot = chooseFlatSpot(8);
    if (towerSpot) {
      chosenSpots.push(towerSpot);
      var tpy = heights[towerSpot.z * WORLD_X + towerSpot.x];
      levelArea(towerSpot.x, towerSpot.z, 1, tpy);
      var tpx = towerSpot.x, tpz = towerSpot.z;
      setBlockRaw(tpx, tpy, tpz, B.PEDESTAL);
      var tL2 = ringCells(tpx, tpz, 1, tpy + 1, false, B.WOOD)
        .concat(ringCells(tpx, tpz, 1, tpy + 2, false, B.WOOD));
      blueprints.push({
        key: 'turm', name: 'Wachturm', emoji: '🗼',
        pos: { x: tpx, y: tpy, z: tpz },
        layers: [
          { label: 'Fundament', cells: ringCells(tpx, tpz, 1, tpy, false, B.STONE) },
          { label: 'Turm', cells: tL2 },
          { label: 'Licht', cells: fullCells(tpx, tpz, 1, tpy + 3, B.GLOWSTONE) }
        ]
      });
    }

    // --- Teich-Brücke: 3 layers across the pond, pedestal at the west shore ---
    var bX0 = Math.max(1, pcx - pr - 1), bX1 = Math.min(WORLD_X - 2, pcx + pr + 1);
    var bZ0 = Math.max(0, pcz - 1), bZ1 = Math.min(WORLD_Z - 1, pcz + 1);
    // Level the deck corridor so the bridge is visible and buildable —
    // outcrops/trees must not bury the deck cells.
    for (var ccx = bX0; ccx <= bX1; ccx++) {
      for (var ccz = bZ0; ccz <= bZ1; ccz++) {
        heights[ccz * WORLD_X + ccx] = 2;
        setBlockRaw(ccx, 0, ccz, B.STONE);
        setBlockRaw(ccx, 1, ccz, B.SAND);
        for (var ccy = 2; ccy < WORLD_Y; ccy++) setBlockRaw(ccx, ccy, ccz, B.AIR);
      }
    }
    var bridgePos = null;
    var shoreEnds = [[bX0, pcz - 2], [bX1, pcz - 2]];
    for (var se = 0; se < shoreEnds.length && !bridgePos; se++) {
      var ex = shoreEnds[se][0], ez = shoreEnds[se][1];
      if (ez < 1 || ez >= WORLD_Z - 1) continue;
      var ey = surfaceY(ex, ez);
      if (ey >= 1 && getBlock(ex, ey, ez) !== B.WATER && getBlock(ex, ey + 1, ez) === B.AIR) {
        bridgePos = { x: ex, y: ey + 1, z: ez };
      }
    }
    if (bridgePos) {
      setBlockRaw(bridgePos.x, bridgePos.y, bridgePos.z, B.PEDESTAL);
      var bL1 = [], bL2 = [], bL3 = [];
      for (var bx = bX0; bx <= bX1; bx++) {
        for (var bz = bZ0; bz <= bZ1; bz++) {
          bL1.push([bx, 2, bz, B.STONE]);
          bL2.push([bx, 3, bz, B.PLANK]);
        }
        bL3.push([bx, 4, bZ0, B.BRICK]);
        bL3.push([bx, 4, bZ1, B.BRICK]);
      }
      blueprints.push({
        key: 'bruecke', name: 'Teich-Brücke', emoji: '🌉',
        pos: bridgePos,
        layers: [
          { label: 'Fundament', cells: bL1 },
          { label: 'Fahrbahn', cells: bL2 },
          { label: 'Geländer', cells: bL3 }
        ]
      });
    }

    // --- math ores sprinkled into stone ---
    sprinkleOres(rand, 10, 6, 4, 3);

    // --- exposed surface math ores (visible objectives, Pillar A) ---
    exposeSurfaceOres(rand);
  }

  function sprinkleOres(rand, coal, iron, gold, diamond) {
    var placed = { coal: 0, iron: 0, gold: 0, diamond: 0 };
    var targets = [
      [coal, B.COAL, 'coal'], [iron, B.IRON, 'iron'],
      [gold, B.GOLD, 'gold'], [diamond, B.DIAMOND, 'diamond']
    ];
    for (var t = 0; t < targets.length; t++) {
      var want = targets[t][0], id = targets[t][1], name = targets[t][2];
      var guard = 0;
      while (placed[name] < want && guard < 400) {
        guard++;
        var x = Math.floor(rand() * WORLD_X);
        var y = 1 + Math.floor(rand() * 3); // shallow stone (bedrock y=0 stays)
        var z = Math.floor(rand() * WORLD_Z);
        if (getBlock(x, y, z) === B.STONE) {
          setBlockRaw(x, y, z, id);
          placed[name]++;
        }
      }
    }
  }

  // Slow ore replenishment so the island never runs dry.
  var oreTimer = 0;
  function replenishOres(dt) {
    oreTimer += dt;
    if (oreTimer < 25) return;
    oreTimer = 0;
    var count = 0;
    for (var i2 = 0; i2 < world.length; i2++) {
      if (world[i2] >= B.COAL && world[i2] <= B.DIAMOND) count++;
    }
    if (count >= 14) return;
    var rand = mulberry32((seed + count * 7919) | 0);
    for (var k = 0; k < 2; k++) {
      var x = Math.floor(rand() * WORLD_X);
      var y = 1 + Math.floor(rand() * 3);
      var z = Math.floor(rand() * WORLD_Z);
      if (getBlock(x, y, z) === B.STONE) {
        var roll = rand();
        var id = roll < 0.5 ? B.COAL : roll < 0.8 ? B.IRON : roll < 0.95 ? B.GOLD : B.DIAMOND;
        setBlockRaw(x, y, z, id);
        markChunkDirty(x, z);
      }
    }
  }

  // ---------------------------------------------------------------- surface math targets (Pillar A)
  // Exposed ores (air above) and later blueprint pedestals become visible
  // objectives: each gets a light beacon, and the HUD compass points to the
  // nearest one.
  var surfaceTargets = []; // [{x, y, z, kind: 'ore'|'plan'}]
  var beaconGroup = null;
  var beaconBob = [];      // [{obj, baseY, phase}]
  var beaconPhase = 0;
  var compassTimer = 0;
  var goldRauschTimer = 0; // 3-streak "Gold-Rausch": 30 s of double drops

  function updateGoldRauschPill() {
    if (!goldRauschLineEl) return;
    if (goldRauschTimer > 0) {
      goldRauschLineEl.textContent = '🔥 GOLD-RAUSCH 2×: ' + Math.ceil(goldRauschTimer) + 's';
      goldRauschLineEl.classList.remove('hidden');
    } else {
      goldRauschLineEl.classList.add('hidden');
    }
  }

  function surfaceY(x, z) {
    for (var y = WORLD_Y - 1; y >= 0; y--) {
      if (isSolid(getBlock(x, y, z))) return y;
    }
    return -1;
  }

  function refreshSurfaceTargets() {
    surfaceTargets = [];
    for (var z = 0; z < WORLD_Z; z++) {
      for (var x = 0; x < WORLD_X; x++) {
        for (var y = WORLD_Y - 1; y >= 1; y--) {
          var id = getBlock(x, y, z);
          if (id === B.AIR) continue;
          if ((id >= B.COAL && id <= B.DIAMOND) && getBlock(x, y + 1, z) === B.AIR) {
            surfaceTargets.push({ x: x, y: y, z: z, kind: 'ore' });
          } else if (id === B.PEDESTAL) {
            surfaceTargets.push({ x: x, y: y, z: z, kind: 'plan' });
          }
          break; // only the topmost solid block of this column matters
        }
      }
    }
  }

  // Expose 4–6 ores directly on the surface so math is visible on frame 1.
  function exposeSurfaceOres(rand) {
    var kinds = [B.COAL, B.IRON, B.GOLD, B.DIAMOND];
    var want = 4 + Math.floor(rand() * 3); // 4..6
    var placed = 0, guard = 0;
    while (placed < want && guard < 400) {
      guard++;
      var x = 2 + Math.floor(rand() * (WORLD_X - 4));
      var z = 2 + Math.floor(rand() * (WORLD_Z - 4));
      var y = surfaceY(x, z);
      if (y < 1) continue;
      var top = getBlock(x, y, z);
      if (top !== B.GRASS && top !== B.STONE && top !== B.SAND) continue;
      if (getBlock(x, y + 1, z) !== B.AIR) continue; // tree or leaves above
      setBlockRaw(x, y, z, kinds[Math.floor(rand() * kinds.length)]);
      markChunkDirty(x, z);
      placed++;
    }
  }

  // Guarantee at least one exposed ore within ~8 blocks of the spawn on fresh
  // worlds only — restored worlds never magic-respawn mined ore.
  function guaranteeSpawnOre() {
    for (var i = 0; i < surfaceTargets.length; i++) {
      if (surfaceTargets[i].kind !== 'ore') continue;
      var dx = surfaceTargets[i].x + 0.5 - player.x;
      var dz = surfaceTargets[i].z + 0.5 - player.z;
      if (Math.sqrt(dx * dx + dz * dz) <= 8) return;
    }
    for (var r = 6; r <= 8; r++) {
      for (var a = 0; a < 12; a++) {
        var ang = (a / 12) * Math.PI * 2 + 0.37;
        var x = Math.round(player.x + Math.cos(ang) * r);
        var z = Math.round(player.z + Math.sin(ang) * r);
        if (x < 1 || x >= WORLD_X - 1 || z < 1 || z >= WORLD_Z - 1) continue;
        var y = surfaceY(x, z);
        if (y < 1) continue;
        var top = getBlock(x, y, z);
        if (top !== B.GRASS && top !== B.STONE && top !== B.SAND) continue;
        if (getBlock(x, y + 1, z) !== B.AIR) continue;
        setBlockRaw(x, y, z, B.GOLD);
        markChunkDirty(x, z);
        return;
      }
    }
  }

  function setupBeacons() {
    beaconGroup = new THREE.Group();
    scene.add(beaconGroup);
  }

  function disposeBeaconChildren() {
    if (!beaconGroup) return;
    for (var i = 0; i < beaconGroup.children.length; i++) {
      var ch = beaconGroup.children[i];
      if (ch.geometry && ch.geometry.dispose) ch.geometry.dispose();
      var m = ch.material;
      if (m) {
        if (m.map && m.map.dispose) m.map.dispose();
        if (m.dispose) m.dispose();
      }
      beaconGroup.remove(ch);
    }
    beaconBob = [];
  }

  function refreshBeacons() {
    if (!beaconGroup) return;
    disposeBeaconChildren();
    for (var i = 0; i < surfaceTargets.length; i++) {
      var t = surfaceTargets[i];
      var beam = new THREE.Mesh(
        new THREE.BoxGeometry(0.3, 9, 0.3),
        new THREE.MeshBasicMaterial({ color: 0xffea00, transparent: true, opacity: 0.3, depthWrite: false })
      );
      var beamY = t.y + 5;
      beam.position.set(t.x + 0.5, beamY, t.z + 0.5);
      beaconGroup.add(beam);
      beaconBob.push({ obj: beam, baseY: beamY, phase: i * 1.3 });
      var spr = makeLabelSprite(t.kind === 'plan' ? '🏗️' : '💎');
      spr.scale.set(1.1, 0.42, 1);
      var sprY = t.y + 9.9;
      spr.position.set(t.x + 0.5, sprY, t.z + 0.5);
      beaconGroup.add(spr);
      beaconBob.push({ obj: spr, baseY: sprY, phase: i * 1.3 + 0.6 });
    }
  }

  function updateBeaconBob(dt) {
    beaconPhase += dt;
    for (var i = 0; i < beaconBob.length; i++) {
      var b = beaconBob[i];
      b.obj.position.y = b.baseY + Math.sin(beaconPhase * 2 + b.phase) * 0.18;
    }
  }

  // HUD compass: nearest exposed math target with distance + direction arrow.
  var COMPASS_SECTORS = ['⬆', '↗', '➡', '↘', '⬇', '↙', '⬅', '↖'];
  function updateCompass() {
    if (!compassLineEl) return;
    if (surfaceTargets.length === 0) {
      compassLineEl.textContent = '🧭 —';
      return;
    }
    var best = null, bestD = Infinity;
    for (var i = 0; i < surfaceTargets.length; i++) {
      var t = surfaceTargets[i];
      var dx = t.x + 0.5 - player.x, dz = t.z + 0.5 - player.z;
      var d = Math.sqrt(dx * dx + dz * dz);
      if (d < bestD) { bestD = d; best = t; }
    }
    var dx2 = best.x + 0.5 - player.x, dz2 = best.z + 0.5 - player.z;
    var fwdX = -Math.sin(player.yaw), fwdZ = -Math.cos(player.yaw);
    var rightX = Math.cos(player.yaw), rightZ = -Math.sin(player.yaw);
    var fAmt = dx2 * fwdX + dz2 * fwdZ;
    var rAmt = dx2 * rightX + dz2 * rightZ;
    var ang = Math.atan2(rAmt, fAmt); // 0 = ahead, +π/2 = right
    var idx = ((Math.round(ang / (Math.PI / 4)) % 8) + 8) % 8;
    var label = best.kind === 'plan' ? 'Bauplan' : 'Erz';
    compassLineEl.textContent = '🧭 ' + label + ': ' + Math.round(bestD) + 'm ' + COMPASS_SECTORS[idx];
  }

  // ---------------------------------------------------------------- werkbank craft bundles (Pillar B)
  var BUNDLES = [
    { block: B.PLANK, count: 12, label: 'Bretter' },
    { block: B.BRICK, count: 10, label: 'Ziegel' },
    { block: B.GLASS, count: 8, label: 'Glas' },
    { block: B.GLOWSTONE, count: 6, label: 'Leuchtstein' },
    { block: B.DIAMOND, count: 4, label: 'Diamant' }
  ];
  var refillTimer = null;

  function toggleCraftPicker() {
    if (!running || paused || over || activeQuestion) return;
    hideRefillPill();
    craftPickerEl.classList.toggle('hidden');
  }
  function hideCraftPicker() {
    if (craftPickerEl) craftPickerEl.classList.add('hidden');
  }
  function chooseBundle(i) {
    if (!BUNDLES[i]) return;
    hideCraftPicker();
    startQuestion({ kind: 'craft', bundle: BUNDLES[i] });
  }
  function showRefillPill() {
    if (!refillPillEl || activeQuestion) return;
    hideCraftPicker();
    refillPillEl.classList.remove('hidden');
    if (refillTimer) clearTimeout(refillTimer);
    refillTimer = setTimeout(function () { refillPillEl.classList.add('hidden'); }, 5000);
  }
  function hideRefillPill() {
    if (!refillPillEl) return;
    refillPillEl.classList.add('hidden');
    if (refillTimer) { clearTimeout(refillTimer); refillTimer = null; }
  }
  function startRefillQuestion() {
    hideRefillPill();
    var slot = inventory[selectedSlot];
    var type = (slot && slot.id !== B.AIR) ? slot.id : B.PLANK;
    startQuestion({ kind: 'craft', refill: selectedSlot, blockType: type });
  }

  // ---------------------------------------------------------------- blueprint plans (Pillar C)
  // 2–3 build challenges (Kleines Haus, Wachturm, Teich-Brücke). Each tap on
  // a glowing pedestal stamps exactly one layer after one correct math answer.
  // Progress is derived from the world, so it survives reloads via the edit map.
  var blueprints = []; // [{key, name, emoji, pos, layers: [{label, cells: [[x,y,z,blockId],...]}]}]

  function findBlueprintAt(x, y, z) {
    for (var i = 0; i < blueprints.length; i++) {
      var bp = blueprints[i];
      if (bp.pos.x === x && bp.pos.y === y && bp.pos.z === z) return bp;
    }
    return null;
  }

  function findBlueprint(key) {
    for (var i = 0; i < blueprints.length; i++) {
      if (blueprints[i].key === key) return blueprints[i];
    }
    return null;
  }

  function blueprintBuiltCount(bp) {
    var built = 0;
    for (var i = 0; i < bp.layers.length; i++) {
      var cells = bp.layers[i].cells;
      if (cells.length && getBlock(cells[0][0], cells[0][1], cells[0][2]) !== B.AIR) built++;
    }
    return built;
  }

  function stampBlueprintLayer(bp, layerIdx) {
    var layer = bp.layers[layerIdx];
    if (!layer || !layer.cells.length) return;
    var cx = 0, cy = 0, cz = 0;
    for (var i = 0; i < layer.cells.length; i++) {
      var c = layer.cells[i];
      setBlockWithEdit(c[0], c[1], c[2], c[3]);
      cx += c[0]; cy += c[1]; cz += c[2];
    }
    var n = layer.cells.length;
    spawnParticles(cx / n + 0.5, cy / n + 0.5, cz / n + 0.5, layer.cells[0][3], 16);
    blocksPlaced += layer.cells.length;
    send('blockEvent', { action: 'place' });
    refreshSurfaceTargets();
    refreshBeacons();
    updateCompass();
  }

  // ---------------------------------------------------------------- chunk mesher
  var scene = null, camera = null, renderer = null;
  var chunkMeshes = {}; // "cx,cz" -> THREE.Mesh
  var chunkMat = null;
  var dirtyChunks = {};

  function markChunkDirty(x, z) {
    var cx = Math.floor(x / CHUNK), cz = Math.floor(z / CHUNK);
    dirtyChunks[cx + ',' + cz] = true;
    // Edits on a chunk border also affect the neighbour chunk.
    if (x % CHUNK === 0 && cx > 0) dirtyChunks[(cx - 1) + ',' + cz] = true;
    if (x % CHUNK === CHUNK - 1 && cx < WORLD_X / CHUNK - 1) dirtyChunks[(cx + 1) + ',' + cz] = true;
    if (z % CHUNK === 0 && cz > 0) dirtyChunks[cx + ',' + (cz - 1)] = true;
    if (z % CHUNK === CHUNK - 1 && cz < WORLD_Z / CHUNK - 1) dirtyChunks[cx + ',' + (cz + 1)] = true;
  }

  function buildChunk(cx, cz) {
    var positions = [], normals = [], uvs = [], indices = [];
    var x0 = cx * CHUNK, z0 = cz * CHUNK;
    for (var y = 0; y < WORLD_Y; y++) {
      for (var z = z0; z < z0 + CHUNK; z++) {
        for (var x = x0; x < x0 + CHUNK; x++) {
          var id = getBlock(x, y, z);
          if (id === B.AIR) continue;
          var tiles = FACE_TILES[id];
          if (!tiles) continue;
          for (var f = 0; f < 6; f++) {
            var face = FACES[f];
            var nx = x + face.dir[0], ny = y + face.dir[1], nz = z + face.dir[2];
            // cull: only faces exposed to air / water / glass (or world top)
            if (ny >= 0 && ny < WORLD_Y && nx >= 0 && nx < WORLD_X && nz >= 0 && nz < WORLD_Z) {
              if (!isCullable(getBlock(nx, ny, nz))) continue;
            } else if (ny < 0) {
              continue; // world floor bottom never visible
            }
            var tile = (f === 3) ? tiles.top : (f === 2) ? tiles.bottom : tiles.side;
            var uv = tileUV(tile);
            var base = positions.length / 3;
            for (var ci = 0; ci < 4; ci++) {
              var cc = face.corners[ci];
              positions.push(x + cc[0], y + cc[1], z + cc[2]);
              normals.push(face.dir[0], face.dir[1], face.dir[2]);
              uvs.push(uv.u0 + face.uvs[ci][0] * (uv.u1 - uv.u0),
                        uv.v0 + face.uvs[ci][1] * (uv.v1 - uv.v0));
            }
            indices.push(base, base + 1, base + 2, base + 2, base + 1, base + 3);
          }
        }
      }
    }
    var key = cx + ',' + cz;
    var old = chunkMeshes[key];
    if (old) {
      scene.remove(old);
      if (old.geometry && old.geometry.dispose) old.geometry.dispose();
    }
    if (positions.length === 0) { delete chunkMeshes[key]; return; }
    var geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.BufferAttribute(new Float32Array(positions), 3));
    geo.setAttribute('normal', new THREE.BufferAttribute(new Float32Array(normals), 3));
    geo.setAttribute('uv', new THREE.BufferAttribute(new Float32Array(uvs), 2));
    geo.setIndex(indices);
    if (geo.computeBoundingSphere) geo.computeBoundingSphere();
    var mesh = new THREE.Mesh(geo, chunkMat);
    mesh.frustumCulled = true;
    scene.add(mesh);
    chunkMeshes[key] = mesh;
  }

  function buildAllChunks() {
    for (var cx = 0; cx < WORLD_X / CHUNK; cx++) {
      for (var cz = 0; cz < WORLD_Z / CHUNK; cz++) buildChunk(cx, cz);
    }
    dirtyChunks = {};
  }

  function rebuildDirty() {
    for (var key in dirtyChunks) {
      var parts = key.split(',');
      buildChunk(parseInt(parts[0], 10), parseInt(parts[1], 10));
    }
    dirtyChunks = {};
  }

  // ---------------------------------------------------------------- scene setup
  function setupScene() {
    renderer = new THREE.WebGLRenderer({ antialias: false });
    renderer.setPixelRatio(Math.min(2, window.devicePixelRatio || 1));
    renderer.setSize(window.innerWidth, window.innerHeight);
    glRoot.appendChild(renderer.domElement);

    scene = new THREE.Scene();
    scene.background = new THREE.Color(0x78c8ff);
    scene.fog = new THREE.Fog(0x78c8ff, 30, 90);

    var hemi = new THREE.HemisphereLight(0xcfe8ff, 0x8a6a4a, 0.95);
    scene.add(hemi);
    var dir = new THREE.DirectionalLight(0xffffff, 0.85);
    dir.position.set(30, 50, 20);
    scene.add(dir);

    camera = new THREE.PerspectiveCamera(70, window.innerWidth / Math.max(1, window.innerHeight), 0.1, 200);
    camera.rotation.order = 'YXZ';

    chunkMat = new THREE.MeshLambertMaterial({ map: atlasTexture });

    window.addEventListener('resize', function () {
      camera.aspect = window.innerWidth / Math.max(1, window.innerHeight);
      camera.updateProjectionMatrix();
      renderer.setSize(window.innerWidth, window.innerHeight);
    });
  }
  // ---------------------------------------------------------------- player
  var player = { x: 16, y: 8, z: 16, vx: 0, vy: 0, vz: 0, yaw: 0, pitch: 0, onGround: false };
  var HALF_W = 0.3, PLAYER_H = 1.8, EYE = 1.62;
  var MOVE_SPEED = 4.6, GRAVITY = -22, JUMP_V = 8.4;
  var thirdPerson = false;
  var avatar = null;
  var spawnPoint = { x: 16, y: 8, z: 16 };

  function collidesAt(px, py, pz) {
    var x0 = Math.floor(px - HALF_W), x1 = Math.floor(px + HALF_W);
    var y0 = Math.floor(py), y1 = Math.floor(py + PLAYER_H - 0.02);
    var z0 = Math.floor(pz - HALF_W), z1 = Math.floor(pz + HALF_W);
    for (var y = y0; y <= y1; y++) {
      for (var z = z0; z <= z1; z++) {
        for (var x = x0; x <= x1; x++) {
          if (solidAt(x, y, z)) return true;
        }
      }
    }
    return false;
  }

  function findSpawn() {
    // Prefer the island center; search outward for a dry, solid column.
    for (var radius = 0; radius < 12; radius++) {
      for (var dz = -radius; dz <= radius; dz++) {
        for (var dx = -radius; dx <= radius; dx++) {
          var x = 16 + dx, z = 16 + dz;
          if (x < 1 || x >= WORLD_X - 1 || z < 1 || z >= WORLD_Z - 1) continue;
          for (var y = WORLD_Y - 1; y >= 0; y--) {
            var id = getBlock(x, y, z);
            if (isSolid(id)) {
              if (getBlock(x, y + 1, z) === B.AIR && getBlock(x, y + 2, z) === B.AIR) {
                spawnPoint = { x: x + 0.5, y: y + 1, z: z + 0.5 };
                return;
              }
            } else if (id === B.WATER) {
              break; // water column — keep searching upward? skip this column
            }
          }
        }
      }
    }
    spawnPoint = { x: 16.5, y: WORLD_Y - 2, z: 16.5 };
  }

  function respawnPlayer() {
    player.x = spawnPoint.x; player.y = spawnPoint.y; player.z = spawnPoint.z;
    player.vx = 0; player.vy = 0; player.vz = 0;
  }

  function buildAvatar(accentHex) {
    avatar = new THREE.Group();
    var bodyMat = new THREE.MeshLambertMaterial({ color: new THREE.Color(accentHex || '#2b6fd4') });
    var skinMat = new THREE.MeshLambertMaterial({ color: new THREE.Color('#e8b080') });
    var body = new THREE.Mesh(new THREE.BoxGeometry(0.6, 1.1, 0.35), bodyMat);
    body.position.y = 0.85;
    var head = new THREE.Mesh(new THREE.BoxGeometry(0.5, 0.5, 0.5), skinMat);
    head.position.y = 1.65;
    avatar.add(body);
    avatar.add(head);
    avatar.visible = false;
    scene.add(avatar);
  }

  function updateCamera() {
    if (thirdPerson && avatar) {
      avatar.visible = true;
      avatar.position.set(player.x, player.y, player.z);
      avatar.rotation.y = player.yaw;
      var cp = Math.cos(player.pitch), sp = Math.sin(player.pitch);
      var fx = -Math.sin(player.yaw) * cp, fy = sp, fz = -Math.cos(player.yaw) * cp;
      var dist = 4.5;
      camera.position.set(player.x - fx * dist, player.y + EYE - fy * dist + 0.6, player.z - fz * dist);
      camera.lookAt(player.x, player.y + EYE, player.z);
    } else {
      if (avatar) avatar.visible = false;
      camera.position.set(player.x, player.y + EYE, player.z);
      camera.rotation.set(player.pitch, player.yaw, 0);
    }
  }

  function movePlayer(dt) {
    readInput();
    var fwd = -inputZ, strafe = inputX;
    var sinY = Math.sin(player.yaw), cosY = Math.cos(player.yaw);
    var vx = (-sinY * fwd + cosY * strafe) * MOVE_SPEED;
    var vz = (-cosY * fwd - sinY * strafe) * MOVE_SPEED;

    // gentle knockback impulse from friendly slimes (never costs a heart)
    if (knockTimer > 0) {
      knockTimer -= dt;
      vx += knockX * 7;
      vz += knockZ * 7;
    }

    // horizontal, per axis, with 1-block auto-step assist
    var nx = player.x + vx * dt;
    if (!collidesAt(nx, player.y, player.z)) {
      player.x = nx;
    } else if (player.onGround && !collidesAt(nx, player.y + 1.05, player.z)) {
      player.x = nx; player.y += 1.05;
    }
    var nz = player.z + vz * dt;
    if (!collidesAt(player.x, player.y, nz)) {
      player.z = nz;
    } else if (player.onGround && !collidesAt(player.x, player.y + 1.05, nz)) {
      player.z = nz; player.y += 1.05;
    }

    // vertical with small substeps
    player.vy += GRAVITY * dt;
    if (player.vy < -30) player.vy = -30;
    player.onGround = false;
    var steps = Math.max(1, Math.ceil(Math.abs(player.vy * dt) / 0.05));
    for (var s = 0; s < steps; s++) {
      var tryY = player.y + player.vy * dt / steps;
      if (collidesAt(player.x, tryY, player.z)) {
        if (player.vy < 0) {
          player.onGround = true;
          player.y = Math.floor(tryY) + 1;
        }
        player.vy = 0;
        break;
      } else {
        player.y = tryY;
      }
    }

    // void safety
    if (player.y < -6) respawnPlayer();
  }

  function tryJump() {
    if (player.onGround && !paused && !over && running) {
      player.vy = JUMP_V;
      player.onGround = false;
    }
  }

  // ---------------------------------------------------------------- input
  var inputX = 0, inputZ = 0;
  var keys = {};
  var joyId = null, joyOrigin = { x: 0, y: 0 }, joyVec = { x: 0, y: 0 };
  var JOY_RADIUS = 55;
  var lookId = null, lookLast = { x: 0, y: 0 }, lookStart = { x: 0, y: 0, t: 0 }, lookMoved = 0;

  function clamp(v, lo, hi) { return v < lo ? lo : v > hi ? hi : v; }

  function readInput() {
    var kx = 0, kz = 0;
    if (keys['w'] || keys['arrowup']) kz -= 1;
    if (keys['s'] || keys['arrowdown']) kz += 1;
    if (keys['a'] || keys['arrowleft']) kx -= 1;
    if (keys['d'] || keys['arrowright']) kx += 1;
    inputX = clamp(joyVec.x + kx, -1, 1);
    inputZ = clamp(joyVec.y + kz, -1, 1);
  }

  function setupControls() {
    // --- left virtual joystick ---
    joyZone.addEventListener('touchstart', function (e) {
      e.preventDefault();
      if (joyId !== null) return;
      var t = e.changedTouches[0];
      joyId = t.identifier;
      joyOrigin.x = t.clientX; joyOrigin.y = t.clientY;
      joyVec.x = 0; joyVec.y = 0;
      joyBase.style.display = 'block';
      joyBase.style.left = joyOrigin.x + 'px';
      joyBase.style.top = joyOrigin.y + 'px';
      joyKnob.style.display = 'block';
      joyKnob.style.left = joyOrigin.x + 'px';
      joyKnob.style.top = joyOrigin.y + 'px';
    }, { passive: false });

    joyZone.addEventListener('touchmove', function (e) {
      e.preventDefault();
      for (var i = 0; i < e.changedTouches.length; i++) {
        var t = e.changedTouches[i];
        if (t.identifier !== joyId) continue;
        var dx = t.clientX - joyOrigin.x, dy = t.clientY - joyOrigin.y;
        var len = Math.sqrt(dx * dx + dy * dy);
        if (len > JOY_RADIUS) { dx = dx / len * JOY_RADIUS; dy = dy / len * JOY_RADIUS; }
        joyVec.x = dx / JOY_RADIUS; joyVec.y = dy / JOY_RADIUS;
        joyKnob.style.left = (joyOrigin.x + dx) + 'px';
        joyKnob.style.top = (joyOrigin.y + dy) + 'px';
      }
    }, { passive: false });

    function endJoy(e) {
      for (var i = 0; i < e.changedTouches.length; i++) {
        if (e.changedTouches[i].identifier === joyId) {
          joyId = null; joyVec.x = 0; joyVec.y = 0;
          joyBase.style.display = 'none';
          joyKnob.style.display = 'none';
        }
      }
    }
    joyZone.addEventListener('touchend', endJoy);
    joyZone.addEventListener('touchcancel', endJoy);

    // --- right side: look drag + tap-to-mine ---
    lookZone.addEventListener('touchstart', function (e) {
      e.preventDefault();
      if (lookId !== null) return;
      var t = e.changedTouches[0];
      lookId = t.identifier;
      lookLast.x = t.clientX; lookLast.y = t.clientY;
      lookStart.x = t.clientX; lookStart.y = t.clientY; lookStart.t = performance.now();
      lookMoved = 0;
    }, { passive: false });

    lookZone.addEventListener('touchmove', function (e) {
      e.preventDefault();
      for (var i = 0; i < e.changedTouches.length; i++) {
        var t = e.changedTouches[i];
        if (t.identifier !== lookId) continue;
        var dx = t.clientX - lookLast.x, dy = t.clientY - lookLast.y;
        lookLast.x = t.clientX; lookLast.y = t.clientY;
        lookMoved += Math.abs(dx) + Math.abs(dy);
        player.yaw -= dx * 0.005;
        player.pitch = clamp(player.pitch - dy * 0.005, -1.4, 1.4); // ±80°
      }
    }, { passive: false });

    function endLook(e) {
      for (var i = 0; i < e.changedTouches.length; i++) {
        var t = e.changedTouches[i];
        if (t.identifier !== lookId) continue;
        var dt = performance.now() - lookStart.t;
        var dist = Math.abs(t.clientX - lookStart.x) + Math.abs(t.clientY - lookStart.y);
        lookId = null;
        // quick, small tap → answer a cube (while a question is open),
        // otherwise mine the targeted block
        if (dist < 12 && dt < 250 && running && !paused && !over) {
          if (activeQuestion) {
            var ci = raycastCubes();
            if (ci >= 0) answerQuestion(ci);
          } else {
            // Tap a slime → duel (1 math question, correct answer zaps it)
            var slime = findSlimeTarget();
            if (slime) { startQuestion({ kind: 'slime', slime: slime }); return; }
            var hit = raycastVoxel(REACH);
            if (hit) mineTarget(hit);
          }
        }
      }
    }
    lookZone.addEventListener('touchend', endLook);
    lookZone.addEventListener('touchcancel', function (e) {
      for (var i = 0; i < e.changedTouches.length; i++) {
        if (e.changedTouches[i].identifier === lookId) lookId = null;
      }
    });

    // --- action buttons (preventDefault + stopPropagation so taps never
    //     leak into the camera-drag zone) ---
    function bindBtn(id, fn) {
      var el = $(id);
      el.addEventListener('touchstart', function (e) {
        e.preventDefault(); e.stopPropagation(); fn();
      }, { passive: false });
      el.addEventListener('click', function (e) {
        e.preventDefault(); e.stopPropagation(); fn();
      });
    }
    bindBtn('mineBtn', function () {
      if (!running || paused || over) return;
      if (activeQuestion) {
        var ci = raycastCubes();
        if (ci >= 0) answerQuestion(ci);
        return;
      }
      // Tap a slime → duel; otherwise mine the targeted block
      var slime = findSlimeTarget();
      if (slime) { startQuestion({ kind: 'slime', slime: slime }); return; }
      mineTarget(raycastVoxel(REACH));
    });
    bindBtn('placeBtn', function () {
      if (!running || paused || over) return;
      // Empty selected slot → offer a 1-tap math refill instead of failing silently.
      var slot = inventory[selectedSlot];
      if (!slot || slot.count <= 0) { showRefillPill(); return; }
      placeTarget();
    });
    bindBtn('jumpBtn', tryJump);
    bindBtn('viewBtn', function () { thirdPerson = !thirdPerson; });
    bindBtn('pauseBtn', function () { if (running && !over) setPaused(!paused); });
    bindBtn('craftBtn', toggleCraftPicker);
    for (var b = 0; b < BUNDLES.length; b++) {
      (function (idx) {
        var el = $('bundle' + idx);
        if (!el) return;
        el.addEventListener('touchstart', function (e) {
          e.preventDefault(); e.stopPropagation(); chooseBundle(idx);
        }, { passive: false });
        el.addEventListener('click', function (e) {
          e.preventDefault(); e.stopPropagation(); chooseBundle(idx);
        });
      })(b);
    }
    if (refillPillEl) {
      refillPillEl.addEventListener('touchstart', function (e) {
        e.preventDefault(); e.stopPropagation(); startRefillQuestion();
      }, { passive: false });
      refillPillEl.addEventListener('click', function (e) {
        e.preventDefault(); e.stopPropagation(); startRefillQuestion();
      });
    }

    // --- keyboard ---
    window.addEventListener('keydown', function (e) {
      var k = (e.key || '').toLowerCase();
      keys[k] = true;
      if (k === ' ' || e.code === 'Space') { e.preventDefault(); tryJump(); }
      if (k >= '1' && k <= '8') selectSlot(parseInt(k, 10) - 1);
      if (k === 'p' && running && !over) setPaused(!paused);
    });
    window.addEventListener('keyup', function (e) {
      keys[(e.key || '').toLowerCase()] = false;
    });

    // --- start / pause / over buttons ---
    $('startBtn').addEventListener('click', function () {
      startOverlay.classList.add('hidden');
      resetRunState();
      running = true;
    });
    $('resumeBtn').addEventListener('click', function () { setPaused(false); });
    $('againBtn').addEventListener('click', function () {
      overOverlay.classList.add('hidden');
      over = false;
      resetRunState();
      running = true;
    });
    modeKreativBtn.addEventListener('click', function () { setMode('kreativ'); });
    modeAbenteuerBtn.addEventListener('click', function () { setMode('abenteuer'); });
  }

  // ---------------------------------------------------------------- raycast (voxel DDA)
  function raycastVoxel(maxDist) {
    var cp = Math.cos(player.pitch), sp = Math.sin(player.pitch);
    var dx = -Math.sin(player.yaw) * cp;
    var dy = sp;
    var dz = -Math.cos(player.yaw) * cp;
    var ox = player.x, oy = player.y + EYE, oz = player.z;

    var x = Math.floor(ox), y = Math.floor(oy), z = Math.floor(oz);
    var stepX = dx > 0 ? 1 : -1, stepY = dy > 0 ? 1 : -1, stepZ = dz > 0 ? 1 : -1;
    var tMaxX = dx !== 0 ? ((stepX > 0 ? (x + 1 - ox) : (ox - x)) / Math.abs(dx)) : Infinity;
    var tMaxY = dy !== 0 ? ((stepY > 0 ? (y + 1 - oy) : (oy - y)) / Math.abs(dy)) : Infinity;
    var tMaxZ = dz !== 0 ? ((stepZ > 0 ? (z + 1 - oz) : (oz - z)) / Math.abs(dz)) : Infinity;
    var tDeltaX = dx !== 0 ? 1 / Math.abs(dx) : Infinity;
    var tDeltaY = dy !== 0 ? 1 / Math.abs(dy) : Infinity;
    var tDeltaZ = dz !== 0 ? 1 / Math.abs(dz) : Infinity;

    var lastX = x, lastY = y, lastZ = z;
    var t = 0;
    while (t <= maxDist) {
      var id = getBlock(x, y, z);
      if (isSolid(id)) {
        return { x: x, y: y, z: z, id: id, px: lastX, py: lastY, pz: lastZ };
      }
      if (tMaxX < tMaxY && tMaxX < tMaxZ) {
        lastX = x; x += stepX; t = tMaxX; tMaxX += tDeltaX;
      } else if (tMaxY < tMaxZ) {
        lastY = y; y += stepY; t = tMaxY; tMaxY += tDeltaY;
      } else {
        lastZ = z; z += stepZ; t = tMaxZ; tMaxZ += tDeltaZ;
      }
      if (y < -1 || y > WORLD_Y + 1) break;
    }
    return null;
  }

  var highlight = null;
  function setupHighlight() {
    var geo = new THREE.EdgesGeometry(new THREE.BoxGeometry(1.002, 1.002, 1.002));
    var mat = new THREE.LineBasicMaterial({ color: 0x101828 });
    highlight = new THREE.LineSegments(geo, mat);
    highlight.visible = false;
    scene.add(highlight);
  }

  function updateHighlight() {
    var hit = raycastVoxel(REACH);
    if (hit && running && !paused && !over) {
      highlight.visible = true;
      highlight.position.set(hit.x + 0.5, hit.y + 0.5, hit.z + 0.5);
    } else {
      highlight.visible = false;
    }
    return hit;
  }

  // ---------------------------------------------------------------- mining & placing
  function setBlockWithEdit(x, y, z, id) {
    setBlockRaw(x, y, z, id);
    edits[x + ',' + y + ',' + z] = id;
    markChunkDirty(x, z);
    scheduleSave();
  }

  function aabbOverlapsPlayer(bx, by, bz) {
    return !(player.x + HALF_W <= bx || player.x - HALF_W >= bx + 1 ||
             player.y + PLAYER_H <= by || player.y >= by + 1 ||
             player.z + HALF_W <= bz || player.z - HALF_W >= bz + 1);
  }

  function mineTarget(hit) {
    if (!hit) return;
    if (hit.y === 0) return; // bedrock stays
    var id = hit.id;
    if (id >= B.COAL && id <= B.DIAMOND) { startOreQuestion(hit, id); return; }
    if (id === B.PEDESTAL) {
      var bp = findBlueprintAt(hit.x, hit.y, hit.z);
      if (bp) {
        var built = blueprintBuiltCount(bp);
        if (built >= bp.layers.length) {
          spawnParticles(hit.x + 0.5, hit.y + 1.2, hit.z + 0.5, B.GLOWSTONE, 10);
          showToast(bp.emoji + ' ' + bp.name + ' ist fertig! 🎉', 'Supergebaut!', 'Baue weiter oder starte eine neue Insel.');
          return;
        }
        startQuestion({ kind: 'blueprint', bp: bp, layer: built });
        return;
      }
      return; // pedestal without a plan (should not happen) — it stays
    }
    setBlockWithEdit(hit.x, hit.y, hit.z, B.AIR);
    spawnParticles(hit.x + 0.5, hit.y + 0.5, hit.z + 0.5, id, 10);
    addToInventory(id, goldRauschTimer > 0 ? 2 : 1); // Gold-Rausch doubles drops
    blocksMined++;
    send('blockEvent', { action: 'mine' });
  }

  function placeTarget() {
    var hit = raycastVoxel(REACH);
    if (!hit) return;
    var slot = inventory[selectedSlot];
    if (!slot || slot.id === B.AIR || slot.count <= 0) return;
    var px = hit.px, py = hit.py, pz = hit.pz;
    if (py < 0 || py >= WORLD_Y) return;
    if (getBlock(px, py, pz) !== B.AIR) return;
    if (aabbOverlapsPlayer(px, py, pz)) return;
    setBlockWithEdit(px, py, pz, slot.id);
    slot.count--;
    blocksPlaced++;
    renderHotbar();
    send('blockEvent', { action: 'place' });
  }

  // ---------------------------------------------------------------- inventory & hotbar
  var inventory = [];
  var selectedSlot = 0;
  var slotEls = [];

  function initInventory() {
    inventory = [];
    for (var i = 0; i < 8; i++) inventory.push({ id: B.AIR, count: 0 });
    // Leaner starter bag (Pillar B): enough to build right away, but math
    // refills earn far more blocks than free loot ever did.
    inventory[0] = { id: B.PLANK, count: 8 };
    inventory[1] = { id: B.BRICK, count: 4 };
    inventory[2] = { id: B.GLASS, count: 4 };
    inventory[3] = { id: B.GLOWSTONE, count: 2 };
  }

  function addToInventory(id, n) {
    if (id === B.AIR) return;
    for (var i = 0; i < 8; i++) {
      if (inventory[i].id === id) { inventory[i].count += n; renderHotbar(); return; }
    }
    for (i = 0; i < 8; i++) {
      if (inventory[i].id === B.AIR && inventory[i].count === 0) {
        inventory[i] = { id: id, count: n }; renderHotbar(); return;
      }
    }
    // Tasche voll → Block geht verloren (kindgerecht einfach gehalten)
  }

  function selectSlot(i) {
    if (i < 0 || i > 7) return;
    selectedSlot = i;
    renderHotbar();
  }

  function buildHotbar() {
    hotbarEl.innerHTML = '';
    slotEls = [];
    for (var i = 0; i < 8; i++) {
      var slot = document.createElement('div');
      slot.className = 'slot';
      var canvas = document.createElement('canvas');
      canvas.width = 34; canvas.height = 34;
      var cnt = document.createElement('div'); cnt.className = 'cnt'; cnt.textContent = '';
      var key = document.createElement('div'); key.className = 'key'; key.textContent = String(i + 1);
      slot.appendChild(canvas); slot.appendChild(cnt); slot.appendChild(key);
      hotbarEl.appendChild(slot);
      slotEls.push({ root: slot, canvas: canvas, cnt: cnt });
      (function (idx) {
        slot.addEventListener('touchstart', function (e) {
          e.preventDefault(); e.stopPropagation(); selectSlot(idx);
        }, { passive: false });
        slot.addEventListener('click', function (e) {
          e.preventDefault(); e.stopPropagation(); selectSlot(idx);
        });
      })(i);
    }
    renderHotbar();
  }

  function renderHotbar() {
    for (var i = 0; i < 8; i++) {
      var el = slotEls[i];
      if (!el) continue;
      var slot = inventory[i];
      el.root.className = 'slot' + (i === selectedSlot ? ' sel' : '');
      var ctx = el.canvas.getContext('2d');
      ctx.clearRect(0, 0, 34, 34);
      ctx.imageSmoothingEnabled = false;
      if (slot && slot.id !== B.AIR && atlasCanvas) {
        var tile = FACE_TILES[slot.id] ? FACE_TILES[slot.id].side : T.STONE;
        var sx = (tile % 16) * 16, sy = Math.floor(tile / 16) * 16;
        ctx.drawImage(atlasCanvas, sx, sy, 16, 16, 0, 0, 34, 34);
      }
      el.cnt.textContent = (slot && slot.count > 0) ? String(slot.count) : '';
    }
  }

  // ---------------------------------------------------------------- particles
  var particles = [];
  var particleMats = {};
  var PARTICLE_POOL = 48;

  var PARTICLE_COLORS = {};
  PARTICLE_COLORS[B.GRASS] = 0x58a832;
  PARTICLE_COLORS[B.DIRT] = 0x8a5a2b;
  PARTICLE_COLORS[B.STONE] = 0x8b8b8b;
  PARTICLE_COLORS[B.WOOD] = 0x6b4a26;
  PARTICLE_COLORS[B.LEAVES] = 0x3e7a24;
  PARTICLE_COLORS[B.SAND] = 0xe7d9a0;
  PARTICLE_COLORS[B.WATER] = 0x3a7de0;
  PARTICLE_COLORS[B.PLANK] = 0xb7844a;
  PARTICLE_COLORS[B.BRICK] = 0xa4483c;
  PARTICLE_COLORS[B.GLASS] = 0xcfe8f5;
  PARTICLE_COLORS[B.GLOWSTONE] = 0xf7d23e;
  PARTICLE_COLORS[B.COAL] = 0x2b2b2b;
  PARTICLE_COLORS[B.IRON] = 0xd78d59;
  PARTICLE_COLORS[B.GOLD] = 0xf7d23e;
  PARTICLE_COLORS[B.DIAMOND] = 0x5fe3d7;
  PARTICLE_COLORS[B.PEDESTAL] = 0x5fe3d7;

  function initParticles() {
    for (var key in PARTICLE_COLORS) {
      particleMats[key] = new THREE.MeshBasicMaterial({ color: PARTICLE_COLORS[key] });
    }
    var geo = new THREE.BoxGeometry(0.12, 0.12, 0.12);
    for (var i = 0; i < PARTICLE_POOL; i++) {
      var m = new THREE.Mesh(geo, particleMats[B.STONE]);
      m.visible = false;
      scene.add(m);
      particles.push({ mesh: m, vx: 0, vy: 0, vz: 0, life: 0 });
    }
  }

  function spawnParticles(x, y, z, blockId, count) {
    var spawned = 0;
    for (var i = 0; i < particles.length && spawned < count; i++) {
      var p = particles[i];
      if (p.life > 0) continue;
      p.mesh.material = particleMats[blockId] || particleMats[B.STONE];
      p.mesh.position.set(x, y, z);
      p.mesh.visible = true;
      p.vx = (Math.random() - 0.5) * 4;
      p.vy = 2 + Math.random() * 3;
      p.vz = (Math.random() - 0.5) * 4;
      p.life = 0.7;
      spawned++;
    }
  }

  function updateParticles(dt) {
    for (var i = 0; i < particles.length; i++) {
      var p = particles[i];
      if (p.life <= 0) continue;
      p.life -= dt;
      p.vy += GRAVITY * 0.6 * dt;
      p.mesh.position.x += p.vx * dt;
      p.mesh.position.y += p.vy * dt;
      p.mesh.position.z += p.vz * dt;
      if (p.life <= 0) p.mesh.visible = false;
    }
  }  // ---------------------------------------------------------------- session state
  var running = false, paused = false, over = false;
  var gameMode = 'kreativ';
  var hearts = 3;
  var oreCorrect = 0, oreWrong = 0;
  var blocksMined = 0, blocksPlaced = 0;
  var score = 0, streakCount = 0, bestStreak = 0;
  var highScore = 0;
  var childName = '';

  function resetRunState() {
    hearts = 3; oreCorrect = 0; oreWrong = 0;
    blocksMined = 0; blocksPlaced = 0;
    score = 0; streakCount = 0; bestStreak = 0;
    oreTimer = 0;
    goldRauschTimer = 0;
    pendingContext = null;
    updateGoldRauschPill();
    hideCraftPicker();
    hideRefillPill();
    initInventory();
    renderHotbar();
    respawnPlayer();
    clearSlimes();
    spawnSlimes();
    updateHUD();
  }

  function setMode(m) {
    gameMode = (m === 'abenteuer') ? 'abenteuer' : 'kreativ';
    modeKreativBtn.className = 'modeBtn' + (gameMode === 'kreativ' ? ' sel' : '');
    modeAbenteuerBtn.className = 'modeBtn' + (gameMode === 'abenteuer' ? ' sel' : '');
    updateHUD();
  }

  function updateHUD() {
    modeLineEl.textContent = gameMode === 'kreativ' ? '🎨 Kreativ-Mathe' : '⚔️ Abenteuer';
    statLineEl.textContent = '⭐ ' + oreCorrect + ' · 🔥 ' + streakCount + ' · Punkte ' + score;
    var h;
    if (gameMode === 'abenteuer') {
      h = '';
      for (var i = 0; i < hearts; i++) h += '❤️';
      for (i = hearts; i < 3; i++) h += '🖤';
    } else {
      h = '♾️';
    }
    heartsEl.textContent = h;
  }

  // ---------------------------------------------------------------- friendly slimes (Abenteuer)
  var slimes = [];
  var slimeRespawnTimer = 0;
  var knockTimer = 0, knockX = 0, knockZ = 0;

  function disposeObject(obj) {
    if (obj.geometry && obj.geometry.dispose) obj.geometry.dispose();
    var m = obj.material;
    if (m) {
      if (Array.isArray(m)) {
        for (var i = 0; i < m.length; i++) if (m[i] && m[i].dispose) m[i].dispose();
      } else if (m.dispose) {
        m.dispose();
      }
    }
  }

  function disposeGroup(group) {
    for (var i = 0; i < group.children.length; i++) disposeObject(group.children[i]);
  }

  function slimeGroundY(x, z) {
    for (var y = WORLD_Y - 1; y >= 0; y--) {
      if (isSolid(getBlock(Math.floor(x), y, Math.floor(z)))) return y + 1;
    }
    return 2;
  }

  function makeSlime(x, z) {
    var group = new THREE.Group();
    var body = new THREE.Mesh(
      new THREE.BoxGeometry(0.8, 0.55, 0.8),
      new THREE.MeshLambertMaterial({ color: 0x6ecb3c })
    );
    body.position.y = 0.28;
    group.add(body);
    var eyeMat = new THREE.MeshLambertMaterial({ color: 0xffffff });
    var eyeGeo = new THREE.BoxGeometry(0.14, 0.14, 0.1);
    var eye1 = new THREE.Mesh(eyeGeo, eyeMat);
    eye1.position.set(-0.18, 0.4, 0.41);
    var eye2 = new THREE.Mesh(eyeGeo, eyeMat);
    eye2.position.set(0.18, 0.4, 0.41);
    group.add(eye1);
    group.add(eye2);
    group.position.set(x, slimeGroundY(x, z), z);
    scene.add(group);
    var s = { mesh: group, hopT: Math.random() * 2, dirX: 0, dirZ: 1, phase: Math.random() * 6, cool: 0 };
    slimes.push(s);
    return s;
  }

  function clearSlimes() {
    for (var i = 0; i < slimes.length; i++) {
      scene.remove(slimes[i].mesh);
      disposeGroup(slimes[i].mesh);
    }
    slimes = [];
  }

  function spawnSlimes() {
    if (gameMode !== 'abenteuer') return;
    clearSlimes();
    for (var i = 0; i < 3; i++) {
      var x = 2 + Math.random() * (WORLD_X - 4);
      var z = 2 + Math.random() * (WORLD_Z - 4);
      if (Math.abs(x - player.x) + Math.abs(z - player.z) < 6) { x = WORLD_X - x; z = WORLD_Z - z; }
      makeSlime(clamp(x, 1, WORLD_X - 1), clamp(z, 1, WORLD_Z - 1));
    }
  }

  function spawnOneSlime() {
    if (gameMode !== 'abenteuer' || slimes.length >= 3) return;
    var x = 2 + Math.random() * (WORLD_X - 4);
    var z = 2 + Math.random() * (WORLD_Z - 4);
    makeSlime(clamp(x, 1, WORLD_X - 1), clamp(z, 1, WORLD_Z - 1));
  }

  function updateSlimes(dt) {
    if (gameMode !== 'abenteuer') return;
    slimeRespawnTimer += dt;
    if (slimeRespawnTimer > 30 && slimes.length < 3) {
      slimeRespawnTimer = 0;
      spawnOneSlime();
    }
    for (var i = 0; i < slimes.length; i++) {
      var s = slimes[i];
      s.cool = Math.max(0, s.cool - dt);
      s.hopT -= dt;
      if (s.hopT <= 0) {
        s.hopT = 1.2 + Math.random() * 1.5;
        var dx = player.x - s.mesh.position.x, dz = player.z - s.mesh.position.z;
        var len = Math.sqrt(dx * dx + dz * dz) || 1;
        s.dirX = dx / len + (Math.random() - 0.5) * 0.8;
        s.dirZ = dz / len + (Math.random() - 0.5) * 0.8;
      }
      var nx = clamp(s.mesh.position.x + s.dirX * 0.55 * dt, 1, WORLD_X - 1);
      var nz = clamp(s.mesh.position.z + s.dirZ * 0.55 * dt, 1, WORLD_Z - 1);
      s.mesh.position.x = nx;
      s.mesh.position.z = nz;
      s.phase += dt * 5;
      var gy = slimeGroundY(nx, nz);
      s.mesh.position.y = gy + Math.abs(Math.sin(s.phase)) * 0.3;
      s.mesh.rotation.y = Math.atan2(player.x - nx, player.z - nz);

      // gentle contact: knockback only — slimes never cost a heart
      var pdx = player.x - nx, pdz = player.z - nz;
      var pd = Math.sqrt(pdx * pdx + pdz * pdz);
      if (pd < 1.0 && s.cool <= 0 && !over && !paused) {
        s.cool = 1.5;
        knockX = pdx / (pd || 1);
        knockZ = pdz / (pd || 1);
        knockTimer = 0.35;
        // slime hops back a little
        s.mesh.position.x = clamp(nx - knockX * 0.6, 1, WORLD_X - 1);
        s.mesh.position.z = clamp(nz - knockZ * 0.6, 1, WORLD_Z - 1);
      }
    }
  }

  // Tap a slime to duel: 1 math question; a correct answer zaps that slime
  // into +4 GLOWSTONE + stars + particles (Abenteuer only).
  function findSlimeTarget() {
    if (gameMode !== 'abenteuer') return null;
    var fx = -Math.sin(player.yaw), fz = -Math.cos(player.yaw);
    var best = null, bestD = Infinity;
    for (var i = 0; i < slimes.length; i++) {
      var s = slimes[i];
      var dx = s.mesh.position.x - player.x, dz = s.mesh.position.z - player.z;
      var d = Math.sqrt(dx * dx + dz * dz);
      if (d > 5) continue; // duel range
      var dot = (dx * fx + dz * fz) / (d || 1);
      if (dot < 0.35) continue; // must be roughly in front of the player
      if (d < bestD) { bestD = d; best = s; }
    }
    return best;
  }

  function duelSlime(slime) {
    var idx = slimes.indexOf(slime);
    if (idx < 0) return;
    var p = slime.mesh.position;
    spawnParticles(p.x, p.y + 0.3, p.z, B.GLOWSTONE, 14);
    scene.remove(slime.mesh);
    disposeGroup(slime.mesh);
    slimes.splice(idx, 1);
    addToInventory(B.GLOWSTONE, 4);
    renderHotbar();
    score += 150;
    updateHUD();
    feedbackOverride = { title: '⚔️ Slime besiegt!', answer: '+4 Leuchtstein', hint: 'Starke Mathe!' };
  }

  // Correct answer zaps nearby slimes into bonus blocks.
  function zapSlimes() {
    for (var i = 0; i < slimes.length; i++) {
      var p = slimes[i].mesh.position;
      spawnParticles(p.x, p.y + 0.3, p.z, B.LEAVES, 8);
    }
    if (slimes.length > 0) {
      addToInventory(B.GLOWSTONE, 2 * slimes.length);
      renderHotbar();
    }
    clearSlimes();
    slimeRespawnTimer = 0;
  }

  // ---------------------------------------------------------------- questions & answer cubes
  var activeQuestion = null; // { q, hit, oreTier, phase }
  var questionQueue = [];
  var answerCubes = [];
  var questionShownAt = 0;
  var feedbackTimer = null;
  var feedbackOverride = null; // {title, answer, hint} — set by context rewards (slime duel, finished blueprint)
  var CUBE_COLORS = [0xd4453a, 0x2b6fd4, 0x3d9432]; // match ans0/ans1/ans2

  function setupQuestionButtons() {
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
  }

  // Kreativ-only cancel: the question goes back to the front of the queue,
  // so the next tap on the same target re-opens it. Never in Abenteuer.
  function cancelQuestion() {
    if (!activeQuestion || gameMode !== 'kreativ') return;
    var q = activeQuestion.q;
    questionQueue.unshift(q);
    activeQuestion = null;
    questionOverlay.classList.add('hidden');
    feedbackCard.classList.add('hidden');
    clearAnswerCubes();
    hideCraftPicker();
    hideRefillPill();
  }

  // Unified question state machine: one entry point for every math trigger —
  // 'ore', 'craft' (bundle/refill), 'blueprint', 'slime'. Shared flow: HUD card,
  // answer cubes, timer, mathResult bridge, streak/stars, feedback, hearts.
  var pendingContext = null; // a trigger waiting for the Swift question batch

  function startQuestion(context) {
    if (activeQuestion || pendingContext) return; // keep first trigger while a batch loads
    if (!context || !context.kind) return;
    if (questionQueue.length === 0) {
      if (!hasBridge) {
        questionQueue = devQuestions();
      } else {
        send('requestQuestions', {});
        pendingContext = context; // auto-open when the batch arrives — never drop a tap
        return; // the target stays intact; no silent failure
      }
    }
    pendingContext = null;
    var q = questionQueue.shift();
    activeQuestion = {
      q: q, ctx: context,
      oreTier: (context.kind === 'ore' ? context.oreId : null),
      phase: 'question'
    };
    questionShownAt = performance.now();
    qTopicEl.textContent = (q.topicEmoji || '🧮') + ' ' + (q.topicTitle || 'Mathe');
    qPromptEl.textContent = q.prompt || '';
    for (var i = 0; i < 3; i++) {
      var val = ansEls[i].querySelector('.val');
      if (val) val.textContent = String(q.options[i]);
    }
    questionOverlay.classList.remove('hidden');
    feedbackCard.classList.add('hidden');
    // Kreativ: accidental taps can be cancelled. Abenteuer: no heart dodging.
    if (cancelBtnEl) cancelBtnEl.classList.toggle('hidden', gameMode !== 'kreativ');
    hideCraftPicker();
    hideRefillPill();
    spawnAnswerCubes(q);
    // Early prefetch: keep the queue stocked so taps never feel unresponsive.
    if (hasBridge && questionQueue.length <= 4) send('requestQuestions', {});
  }

  function startOreQuestion(hit, oreId) {
    startQuestion({ kind: 'ore', hit: hit, oreId: oreId });
  }

  function makeLabelSprite(text) {
    var c = document.createElement('canvas');
    c.width = 256; c.height = 64;
    var ctx = c.getContext('2d');
    ctx.fillStyle = 'rgba(10, 16, 50, 0.92)';
    ctx.fillRect(0, 0, 256, 64);
    ctx.strokeStyle = '#ffea00';
    ctx.lineWidth = 4;
    ctx.strokeRect(2, 2, 252, 60);
    ctx.fillStyle = '#ffffff';
    ctx.font = 'bold 38px -apple-system, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(String(text), 128, 34);
    var tex = new THREE.CanvasTexture(c);
    var mat = new THREE.SpriteMaterial({ map: tex });
    var spr = new THREE.Sprite(mat);
    spr.scale.set(1.7, 0.45, 1);
    return spr;
  }

  function spawnAnswerCubes(q) {
    clearAnswerCubes();
    var fx = -Math.sin(player.yaw), fz = -Math.cos(player.yaw);
    var baseX = player.x + fx * 2.2, baseZ = player.z + fz * 2.2;
    var baseY = player.y + 1.15;
    var rx = Math.cos(player.yaw), rz = -Math.sin(player.yaw); // right vector
    for (var i = 0; i < 3; i++) {
      var offset = (i - 1) * 1.15;
      var cx = baseX + rx * offset, cz = baseZ + rz * offset;
      var mesh = new THREE.Mesh(
        new THREE.BoxGeometry(0.9, 0.9, 0.9),
        new THREE.MeshLambertMaterial({ color: CUBE_COLORS[i] })
      );
      mesh.position.set(cx, baseY, cz);
      scene.add(mesh);
      var sprite = makeLabelSprite(q.options[i]);
      sprite.position.set(cx, baseY + 0.85, cz);
      scene.add(sprite);
      answerCubes.push({ mesh: mesh, sprite: sprite, index: i });
    }
  }

  function clearAnswerCubes() {
    for (var i = 0; i < answerCubes.length; i++) {
      var c = answerCubes[i];
      scene.remove(c.mesh);
      disposeObject(c.mesh);
      scene.remove(c.sprite);
      if (c.sprite.material) {
        if (c.sprite.material.map && c.sprite.material.map.dispose) c.sprite.material.map.dispose();
        c.sprite.material.dispose();
      }
    }
    answerCubes = [];
  }

  function rayBoxHit(ox, oy, oz, dx, dy, dz, minx, miny, minz, maxx, maxy, maxz) {
    var tmin = 0, tmax = 6, t1, t2, tmp;
    if (Math.abs(dx) < 1e-8) {
      if (ox < minx || ox > maxx) return -1;
    } else {
      t1 = (minx - ox) / dx; t2 = (maxx - ox) / dx;
      if (t1 > t2) { tmp = t1; t1 = t2; t2 = tmp; }
      if (t1 > tmin) tmin = t1;
      if (t2 < tmax) tmax = t2;
      if (tmin > tmax) return -1;
    }
    if (Math.abs(dy) < 1e-8) {
      if (oy < miny || oy > maxy) return -1;
    } else {
      t1 = (miny - oy) / dy; t2 = (maxy - oy) / dy;
      if (t1 > t2) { tmp = t1; t1 = t2; t2 = tmp; }
      if (t1 > tmin) tmin = t1;
      if (t2 < tmax) tmax = t2;
      if (tmin > tmax) return -1;
    }
    if (Math.abs(dz) < 1e-8) {
      if (oz < minz || oz > maxz) return -1;
    } else {
      t1 = (minz - oz) / dz; t2 = (maxz - oz) / dz;
      if (t1 > t2) { tmp = t1; t1 = t2; t2 = tmp; }
      if (t1 > tmin) tmin = t1;
      if (t2 < tmax) tmax = t2;
      if (tmin > tmax) return -1;
    }
    return tmin;
  }

  function raycastCubes() {
    if (!activeQuestion || answerCubes.length === 0) return -1;
    var cp = Math.cos(player.pitch), sp = Math.sin(player.pitch);
    var dx = -Math.sin(player.yaw) * cp;
    var dy = sp;
    var dz = -Math.cos(player.yaw) * cp;
    var ox = player.x, oy = player.y + EYE, oz = player.z;
    var best = -1, bestT = 6;
    for (var i = 0; i < answerCubes.length; i++) {
      var p = answerCubes[i].mesh.position;
      var t = rayBoxHit(ox, oy, oz, dx, dy, dz,
        p.x - 0.55, p.y - 0.55, p.z - 0.55,
        p.x + 0.55, p.y + 0.55, p.z + 0.55);
      if (t >= 0 && t < bestT) { bestT = t; best = answerCubes[i].index; }
    }
    return best;
  }

  function answerQuestion(index) {
    if (!activeQuestion || activeQuestion.phase !== 'question') return;
    var q = activeQuestion.q;
    var ctx = activeQuestion.ctx || { kind: 'ore', hit: activeQuestion.hit, oreId: activeQuestion.oreTier };
    var seconds = (performance.now() - questionShownAt) / 1000;
    var correct = (index === q.correctLane);
    activeQuestion.phase = 'feedback';

    send('mathResult', {
      topicId: q.topicId,
      topicTitle: q.topicTitle,
      correct: correct,
      seconds: Math.round(seconds * 10) / 10,
      streak: correct ? streakCount + 1 : 0,
      oreTier: activeQuestion.oreTier,
      source: ctx.kind, // additive — Swift ignores unknown keys
      // Additive: lets the Swift adaptive layer classify the chosen option.
      questionId: q.id,
      chosen: q.options[index]
    });

    if (correct) {
      streakCount++;
      if (streakCount > bestStreak) bestStreak = streakCount;
      score += 100 * streakCount;
      oreCorrect++;
      // 3-streak "Gold-Rausch": 30 s of double drops (mining + craft bundles).
      if (streakCount >= 3 && goldRauschTimer <= 0) {
        goldRauschTimer = 30;
        spawnParticles(player.x, player.y + 1.2, player.z, B.GLOWSTONE, 18);
        updateGoldRauschPill();
      }
      applyCorrectContext(ctx);
      showFeedback(true, q);
    } else {
      streakCount = 0;
      oreWrong++;
      if (gameMode === 'abenteuer') {
        hearts--;
        updateHUD();
        if (hearts <= 0) {
          questionOverlay.classList.add('hidden');
          clearAnswerCubes();
          activeQuestion = null;
          updateHUD();
          gameOver('💔 Runde vorbei!');
          return;
        }
      }
      showFeedback(false, q); // ore stays — child can try again
    }
    updateHUD();
    clearAnswerCubes();
    questionOverlay.classList.add('hidden');
  }

  // Per-context rewards for a correct answer.
  function applyCorrectContext(ctx) {
    if (ctx.kind === 'ore') {
      var hit = ctx.hit;
      setBlockWithEdit(hit.x, hit.y, hit.z, B.AIR);
      spawnParticles(hit.x + 0.5, hit.y + 0.5, hit.z + 0.5, hit.id, 14);
      // reward: +4..+8 rare building blocks
      var pool = [B.PLANK, B.BRICK, B.GLASS, B.GLOWSTONE, B.GOLD, B.DIAMOND];
      var reward = pool[Math.floor(Math.random() * pool.length)];
      addToInventory(reward, 4 + Math.floor(Math.random() * 5));
      blocksMined++;
      send('blockEvent', { action: 'mine' });
      refreshSurfaceTargets();
      refreshBeacons();
      updateCompass();
      if (gameMode === 'abenteuer') zapSlimes();
    } else if (ctx.kind === 'craft') {
      var mult = goldRauschTimer > 0 ? 2 : 1; // Gold-Rausch doubles crafted bundles
      if (ctx.bundle) {
        addToInventory(ctx.bundle.block, ctx.bundle.count * mult);
        renderHotbar();
      } else if (typeof ctx.refill === 'number') {
        var slot = inventory[ctx.refill];
        if (slot) {
          slot.id = ctx.blockType;
          slot.count = 10 * mult;
          renderHotbar();
        }
      }
    } else if (ctx.kind === 'blueprint') {
      stampBlueprintLayer(ctx.bp, ctx.layer);
      if (blueprintBuiltCount(ctx.bp) >= ctx.bp.layers.length) {
        feedbackOverride = {
          title: ctx.bp.emoji + ' ' + ctx.bp.name + ' ist fertig! 🎉',
          answer: 'Supergebaut!',
          hint: 'Baue weiter oder starte eine neue Insel.'
        };
      }
    } else if (ctx.kind === 'slime') {
      duelSlime(ctx.slime);
    }
    scheduleSave();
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

  function gameOver(title) {
    over = true;
    running = false;
    activeQuestion = null;
    clearAnswerCubes();
    questionOverlay.classList.add('hidden');
    feedbackCard.classList.add('hidden');
    overTitle.textContent = title || '🏁 Runde vorbei!';
    overStats.innerHTML = '';
    var isNewRecord = score > highScore && score > 0;
    if (score > highScore) highScore = score;
    var lines = [
      ['⭐ Ore gelöst', String(oreCorrect)],
      ['💡 Fast war\'s', String(oreWrong)],
      ['🏆 Punkte', String(score)],
      ['🔥 Beste Serie', String(bestStreak)],
      ['⛏️ Blöcke abgebaut', String(blocksMined)],
      ['🧱 Blöcke gesetzt', String(blocksPlaced)],
      isNewRecord ? ['🥇 Neuer Rekord!'] : ['🏅 Rekord', String(highScore)]
    ];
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
      overStats.appendChild(row);
    }
    overOverlay.classList.remove('hidden');
    send('sessionSummary', {
      score: score,
      oresSolved: oreCorrect,
      totalPrompts: oreCorrect + oreWrong,
      bestStreak: bestStreak,
      blocksMined: blocksMined,
      blocksPlaced: blocksPlaced
    });
  }

  // ---------------------------------------------------------------- persistence (delta map)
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
    var inv = [];
    for (var i = 0; i < inventory.length; i++) {
      inv.push({ id: inventory[i].id, count: inventory[i].count });
    }
    send('saveWorld', {
      seed: seed,
      edits: edits,
      inventory: inv,
      playerPos: {
        x: Math.round(player.x * 100) / 100,
        y: Math.round(player.y * 100) / 100,
        z: Math.round(player.z * 100) / 100
      }
    });
  }

  function applySavedWorld(sw) {
    if (!sw) return false;
    try {
      var s = (typeof sw.seed === 'number') ? sw.seed : seed;
      generateTerrain(s);
      var ed = sw.edits || {};
      for (var key in ed) {
        var parts = key.split(',');
        var x = parseInt(parts[0], 10), y = parseInt(parts[1], 10), z = parseInt(parts[2], 10);
        var id = ed[key];
        if (x >= 0 && x < WORLD_X && y >= 0 && y < WORLD_Y && z >= 0 && z < WORLD_Z && typeof id === 'number') {
          setBlockRaw(x, y, z, id);
          edits[key] = id;
        }
      }
      buildAllChunks();
      if (Array.isArray(sw.inventory) && sw.inventory.length === 8) {
        inventory = sw.inventory.map(function (s) {
          return {
            id: (typeof s.id === 'number') ? s.id : B.AIR,
            count: (typeof s.count === 'number') ? Math.max(0, s.count) : 0
          };
        });
        renderHotbar();
      }
      if (sw.playerPos && typeof sw.playerPos.x === 'number') {
        player.x = clamp(sw.playerPos.x, 1, WORLD_X - 1);
        player.y = clamp(sw.playerPos.y, 0, WORLD_Y);
        player.z = clamp(sw.playerPos.z, 1, WORLD_Z - 1);
        player.vx = 0; player.vy = 0; player.vz = 0;
      } else {
        findSpawn();
        respawnPlayer();
      }
      refreshSurfaceTargets();
      refreshBeacons();
      updateCompass();
      return true;
    } catch (e) {
      send('error', { message: 'applySavedWorld: ' + (e && e.message) });
      return false;
    }
  }

  function resetWorld(newSeed) {
    // close out the current run first (stats + session summary)
    if (running || oreCorrect + blocksMined > 0) {
      send('sessionSummary', {
        score: score,
        oresSolved: oreCorrect,
        totalPrompts: oreCorrect + oreWrong,
        bestStreak: bestStreak,
        blocksMined: blocksMined,
        blocksPlaced: blocksPlaced
      });
    }
    var s = (typeof newSeed === 'number') ? newSeed : (Date.now() % 1000000);
    generateTerrain(s);
    buildAllChunks();
    findSpawn();
    over = false;
    overOverlay.classList.add('hidden');
    questionOverlay.classList.add('hidden');
    feedbackCard.classList.add('hidden');
    clearAnswerCubes();
    activeQuestion = null;
    resetRunState();
    guaranteeSpawnOre();
    refreshSurfaceTargets();
    refreshBeacons();
    updateCompass();
    running = true;
    startOverlay.classList.add('hidden');
    flushSave();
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

  // ---------------------------------------------------------------- Swift ↔ JS bridge API
  window.MathCraft = {
    configure: function (cfg) {
      try {
        cfg = cfg || {};
        if (cfg.name) {
          childName = cfg.name;
          startNameEl.textContent = 'Hallo ' + cfg.name + '!';
        }
        if (cfg.accentHex && avatar && avatar.children.length > 0) {
          avatar.children[0].material.color.set(cfg.accentHex);
        }
        if (cfg.highContrast) document.body.classList.add('hc');
        if (typeof cfg.highScore === 'number') highScore = cfg.highScore;
        if (cfg.savedWorld) {
          applySavedWorld(cfg.savedWorld);
        } else if (cfg.name) {
          // first play: deterministic per-child island from the child's name
          var h = 0;
          for (var i = 0; i < cfg.name.length; i++) h = (h * 31 + cfg.name.charCodeAt(i)) | 0;
          generateTerrain(12345 + Math.abs(h % 100000));
          buildAllChunks();
          findSpawn();
          respawnPlayer();
          guaranteeSpawnOre();
          refreshSurfaceTargets();
          refreshBeacons();
          updateCompass();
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
        payload = payload || {};
        questionQueue = [];
        if (Array.isArray(payload.questions)) {
          for (var i = 0; i < payload.questions.length; i++) questionQueue.push(payload.questions[i]);
        }
        // world & run stay — only the question batch refreshes
      } catch (e) {
        send('error', { message: 'setTopicReset: ' + (e && e.message) });
      }
    },
    setPaused: function (p) { setPaused(p); },
    flushSave: function () { flushSave(); },
    resetWorld: function (newSeed) { resetWorld(newSeed); },
    // Test/QA hook: headless runtime tests + browser console debugging
    _test: {
      faces: FACES,
      startOreQuestion: function (hit, oreId) { startOreQuestion(hit, oreId); },
      answerQuestion: function (index) { answerQuestion(index); },
      setMode: function (m) { setMode(m); },
      state: function () {
        return {
          running: running, paused: paused, over: over, mode: gameMode,
          hearts: hearts, oreCorrect: oreCorrect, oreWrong: oreWrong,
          score: score, streak: streakCount, bestStreak: bestStreak,
          blocksMined: blocksMined, blocksPlaced: blocksPlaced,
          queueLength: questionQueue.length,
          goldRausch: Math.round(goldRauschTimer * 10) / 10,
          slimes: slimes.length
        };
      },
      player: function () { return { x: player.x, y: player.y, z: player.z }; },
      surfaceTargets: function () {
        return surfaceTargets.map(function (t) { return { x: t.x, y: t.y, z: t.z, kind: t.kind }; });
      },
      inventorySlot: function (i) { return { id: inventory[i].id, count: inventory[i].count }; },
      getBlock: function (x, y, z) { return getBlock(x, y, z); },
      chooseBundle: function (i) { chooseBundle(i); },
      selectSlot: function (i) { selectedSlot = i; renderHotbar(); },
      blueprintInfo: function () {
        return blueprints.map(function (bp) {
          return {
            key: bp.key, name: bp.name, emoji: bp.emoji,
            pos: { x: bp.pos.x, y: bp.pos.y, z: bp.pos.z },
            layerCount: bp.layers.length,
            built: blueprintBuiltCount(bp),
            layerMarkers: bp.layers.map(function (l) {
              return l.cells.length ? [l.cells[0][0], l.cells[0][1], l.cells[0][2]] : null;
            })
          };
        });
      },
      startBlueprintQuestion: function (key) {
        var bp = findBlueprint(key);
        if (!bp) return false;
        mineTarget({ x: bp.pos.x, y: bp.pos.y, z: bp.pos.z, id: B.PEDESTAL, px: bp.pos.x, py: bp.pos.y + 1, pz: bp.pos.z });
        return true;
      },
      duelSlimeAt: function (i) {
        if (!slimes[i]) return false;
        startQuestion({ kind: 'slime', slime: slimes[i] });
        return true;
      },
      mineAt: function (x, y, z) {
        var id = getBlock(x, y, z);
        if (id === B.AIR) return false;
        mineTarget({ x: x, y: y, z: z, id: id, px: x, py: y + 1, pz: z });
        return true;
      },
      placeEmptyRefill: function () { showRefillPill(); return !refillPillEl.classList.contains('hidden'); },
      tapRefill: function () { startRefillQuestion(); }
    }
  };

  // ---------------------------------------------------------------- main loop & boot
  var lastTime = 0;
  function loop(now) {
    requestAnimationFrame(loop);
    var dt = lastTime ? Math.min(0.05, (now - lastTime) / 1000) : 0.016;
    lastTime = now;
    if (running && !paused && !over) {
      movePlayer(dt);
      updateSlimes(dt);
      replenishOres(dt);
      if (goldRauschTimer > 0) goldRauschTimer = Math.max(0, goldRauschTimer - dt);
      compassTimer += dt;
      if (compassTimer >= 0.5) { compassTimer = 0; updateCompass(); updateGoldRauschPill(); }
    }
    updateBeaconBob(dt);
    updateHighlight();
    updateParticles(dt);
    updateCamera();
    rebuildDirty();
    renderer.render(scene, camera);
  }

  function boot() {
    paintAtlas();
    setupScene();
    setupHighlight();
    initParticles();
    initInventory();
    buildHotbar();
    buildAvatar('#2b6fd4');
    generateTerrain(seed);
    buildAllChunks();
    findSpawn();
    respawnPlayer();
    setupBeacons();
    guaranteeSpawnOre();
    refreshSurfaceTargets();
    refreshBeacons();
    updateCompass();
    setupControls();
    setupQuestionButtons();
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