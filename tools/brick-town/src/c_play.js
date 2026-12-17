// =====================================================================
// state（全域）與減少動態效果
// =====================================================================
let state = null;
let isTouch = false, compact = false;
const root = document.documentElement;
const mqReduce = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : { matches: false, addEventListener() {} };
function reduceMotion() {
  const m = state && state.settings.motion;
  return m === 'reduce' || (m === 'auto' && !!mqReduce.matches);
}
function applyMotion() { root.classList.toggle('reduce-motion', reduceMotion()); if (renderer && reduceMotion()) resetMovers(); }
const clamp = (v, a, b) => (v < a ? a : v > b ? b : v);
// 視角：'third'（預設）| 'first'；存在 settings.view
function viewMode() { return state && state.settings.view === 'first' ? 'first' : 'third'; }

// =====================================================================
// player：主角（原創方塊人：黃色工地帽、橘色反光背心、奶油色上衣、卡其褲、深梅灰短髮、磚頭背包；頭大身小）
// 1 px = 1/16 m，腳底 y = 0，總高 30 px = 1.875 m，頭＋帽 14 px
// =====================================================================
const PX = 1 / 16;
const HERO = { height: 30 * PX, headRatio: 14 / 30, colors: { hat: '#FFC94D', hair: '#3A3340', skin: '#F3CFA9', shirt: '#FFF6E5', vest: '#F28C28', pants: '#8C7A55', boots: '#3A2E25' } };
const player = { x: SPAWN.x, z: SPAWN.z, y: 0, yaw: 0, vx: 0, vz: 0, phase: 0, swing: 0, moving: false, group: null, bob: null, armL: null, armR: null, legL: null, legR: null, blob: null, hand: null, handPivot: null };
function buildPlayer() {
  const g = new THREE.Group(), turn = new THREE.Group(), bob = new THREE.Group();
  g.add(turn); turn.add(bob);
  turn.rotation.y = Math.PI;   // 模型臉朝 +z 畫，轉過來面向 −z（yaw 0 面北）
  const mk = (fill, x, y, z) => {
    const geo = new Geo(); fill(geo);
    const m = geoMesh(geo, MAT.atlas, 'hero');
    m.castShadow = true;
    const piv = new THREE.Group(); piv.position.set(x, y, z); piv.add(m); bob.add(piv);
    return piv;
  };
  mk(geo => {
    box(geo, { x: 0, y: 9 * PX, z: 0, w: 8 * PX, h: 7 * PX, d: 5 * PX, tiles: [TL.vestB, TL.vestB, TL.vestB, TL.vestB, TL.vestF, TL.vestB] });
    box(geo, { x: 0, y: 16 * PX, z: 0, w: 10 * PX, h: 9 * PX, d: 9 * PX, tiles: [TL.headSide, TL.headSide, TL.hair, TL.skin, TL.face, TL.headBack] });
    box(geo, { x: 0, y: 24 * PX, z: 2 * PX, w: 12 * PX, h: 1 * PX, d: 12 * PX, tile: TL.hatTop, c: lin(0xF6D080) });
    box(geo, { x: 0, y: 24 * PX, z: 0, w: 11 * PX, h: 3 * PX, d: 10 * PX, tiles: [TL.hatSide, TL.hatSide, TL.hatTop, TL.hatTop, TL.hatSide, TL.hatSide] });
    box(geo, { x: 0, y: 27 * PX, z: -0.5 * PX, w: 9 * PX, h: 2 * PX, d: 8 * PX, tile: TL.hatTop });
    box(geo, { x: 0, y: 29 * PX, z: -0.5 * PX, w: 2 * PX, h: 1 * PX, d: 9 * PX, tile: TL.hatTop, c: lin(0xF2C060) });
    box(geo, { x: 0, y: 9 * PX, z: -4.5 * PX, w: 7 * PX, h: 7 * PX, d: 4 * PX, tiles: [TL.pack, TL.pack, TL.packTop, TL.pack, TL.pack, TL.pack] });
    box(geo, { x: -1.6 * PX, y: 15.5 * PX, z: -4.5 * PX, w: 3 * PX, h: 3 * PX, d: 2.5 * PX, rz: 0.15, tile: TL.brick_food, mode: 'fit' });
    box(geo, { x: 1.4 * PX, y: 15.5 * PX, z: -4.0 * PX, w: 3 * PX, h: 2.5 * PX, d: 2.5 * PX, rz: -0.2, tile: TL.brick_transportation, mode: 'fit' });
    box(geo, { x: 0, y: 16 * PX, z: -5.6 * PX, w: 3 * PX, h: 2 * PX, d: 2 * PX, ry: 0.3, tile: TL.brick_dailyNecessities, mode: 'fit' });
  }, 0, 0, 0);
  for (const s of [-1, 1]) {
    player[s < 0 ? 'armL' : 'armR'] = mk(geo => box(geo, { x: 0, y: -7 * PX, z: 0, w: 3 * PX, h: 7 * PX, d: 3 * PX, tiles: [TL.arm, TL.arm, TL.arm, TL.skin, TL.arm, TL.arm] }), s * 5.5 * PX, 16 * PX, 0);
    player[s < 0 ? 'legL' : 'legR'] = mk(geo => {
      box(geo, { x: 0, y: -6 * PX, z: 0, w: 4 * PX, h: 6 * PX, d: 4 * PX, tile: TL.leg });
      box(geo, { x: 0, y: -9 * PX, z: 0.6 * PX, w: 4 * PX, h: 3 * PX, d: 5 * PX, tile: TL.boot });
    }, s * 2 * PX, 9 * PX, 0);
  }
  const blob = tagMesh(new THREE.Mesh(new THREE.CircleGeometry(0.45, 20).rotateX(-Math.PI / 2), MAT.blob), 'heroShadow');
  blob.position.y = 0.015; blob.renderOrder = 2;
  g.add(blob);
  player.group = g; player.bob = bob; player.blob = blob;
  scene.add(g);
  // 第一人稱只看到右手：短袖口＋黃色工作手套，手上拿著一塊磚頭（不拿工具）。掛在鏡頭底下，放在 layer 1，最後另外畫一輪（先清深度），貼牆也不會穿進牆裡
  const hg = new Geo();
  const HK = 0.62 * PX;   // 手整組縮小，只佔畫面右下一小角，重點是手套和磚頭
  box(hg, { x: 0, y: 0, z: 0, w: 2.6 * HK, h: 2.2 * HK, d: 2.6 * HK, tiles: [TL.arm, TL.arm, TL.arm, TL.arm, TL.arm, TL.arm] });
  box(hg, { x: 0, y: 2.2 * HK, z: 0, w: 3.2 * HK, h: 3 * HK, d: 3.2 * HK, tile: TL.hatSide, mode: 'fit' });
  box(hg, { x: 0.3 * HK, y: 4.8 * HK, z: 0.4 * HK, w: 4.6 * HK, h: 2.3 * HK, d: 2.6 * HK, rz: 0.12, tile: TL.brick_food, mode: 'fit' });
  const hand = geoMesh(hg, MAT.hand, 'hand');
  hand.frustumCulled = false;
  hand.layers.set(OVERLAY_LAYER);
  const hp = new THREE.Group();
  hp.position.set(HAND_POS.x, HAND_POS.y, HAND_POS.z);
  hp.rotation.set(-1.1, 0, 0.15);
  hp.add(hand);
  camera.add(hp);
  if (!camera.parent) scene.add(camera);
  player.hand = hand; player.handPivot = hp;
  applyViewVisibility();
}
// 右手的位置：手機直拿時往中間下方收一點、縮小，不會佔掉右邊四分之一
const HAND_POS = { x: 0.30, y: -0.30, z: -0.45, s: 1 };
function applyHandPose() {
  const port = camera && camera.aspect < 1;
  Object.assign(HAND_POS, port ? { x: 0.16, y: -0.42, z: -0.62, s: 0.7 } : { x: 0.30, y: -0.30, z: -0.45, s: 1 });
  if (player.handPivot) { player.handPivot.position.set(HAND_POS.x, HAND_POS.y, HAND_POS.z); player.handPivot.scale.setScalar(HAND_POS.s); }
}
function applyViewVisibility() {
  if (!player.group) return;
  const fp = viewMode() === 'first', show = !fp || camFx.w > 0.001 || !!mini;   // 玩小遊戲時一定看得到主角
  player.group.visible = show;
  player.handPivot.visible = fp && !show;
}
function speedMulAt(x, z) {
  if (inShop) return 1;   // [第 10 版] 店裡面
  const [c, r] = cellOf(x, z);
  if (!inGrid(c, r)) return 1;
  const i = r * G + c;
  return (state.roads.includes(i) || PLAZA_SET.has(i)) ? 1.35 : 1;
}
function pushOut() {
  const R = PLAYER_R;
  for (const b of colliders) {
    const nx = clamp(player.x, b.minx, b.maxx), nz = clamp(player.z, b.minz, b.maxz);
    const dx = player.x - nx, dz = player.z - nz, d2 = dx * dx + dz * dz;
    if (d2 >= R * R) continue;
    if (d2 > 1e-10) {
      const d = Math.sqrt(d2);
      player.x = nx + dx / d * R; player.z = nz + dz / d * R;
    } else {
      const l = player.x - b.minx, r = b.maxx - player.x, t = player.z - b.minz, bt = b.maxz - player.z, m = Math.min(l, r, t, bt);
      if (m === l) player.x = b.minx - R; else if (m === r) player.x = b.maxx + R; else if (m === t) player.z = b.minz - R; else player.z = b.maxz + R;
    }
  }
  // [第 10 版] 店裡面：不算磚頭塔，邊界是房間
  if (inShop) { const hx = inShop.room.w / 2 - R, hz = inShop.room.d / 2 - R; player.x = clamp(player.x, -hx, hx); player.z = clamp(player.z, -hz, hz); return; }
  const d = Math.hypot(player.x, player.z), md = TOWER_R + R;
  if (d < md) { if (d < 1e-6) player.z = md; else { player.x *= md / d; player.z *= md / d; } }
  player.x = clamp(player.x, -LIMIT, LIMIT);
  player.z = clamp(player.z, -LIMIT, LIMIT);
}
// 推出之後還跟任何一個框（或磚頭塔、地圖邊界夾住的位置）重疊，表示這一步擠進了比主角還窄的縫
function overlapsAny(x, z) {
  const R = PLAYER_R - 0.002, R2 = R * R;
  for (const b of colliders) {
    const nx = clamp(x, b.minx, b.maxx), nz = clamp(z, b.minz, b.maxz), dx = x - nx, dz = z - nz;
    if (dx * dx + dz * dz < R2) return true;
  }
  return !inShop && Math.hypot(x, z) < TOWER_R + R;
}
function stepAxis(ax, d) {
  const px = player.x, pz = player.z, wasFree = !overlapsAny(px, pz);
  player[ax] += d;
  pushOut();
  if (wasFree && overlapsAny(player.x, player.z)) {
    // 擠進比主角還窄的縫：退回原位
    player.x = px; player.z = pz;
    if (!slideAssist(ax, d)) { if (ax === 'x') player.vx = 0; else player.vz = 0; }
  } else if (wasFree && Math.abs(d) > 1e-4 && Math.abs(player[ax] - (ax === 'x' ? px : pz)) < Math.abs(d) * 0.3) {
    // 頂到牆面（被推回來、幾乎沒前進）：旁邊有縫就往縫側移
    slideAssist(ax, d);
  }
}
// 轉角輔助：往前一步被卡住、但旁邊 0.45 m 內有一條走得過去的縫（例如兩家店中間的小巷）時，先往那條縫側移一點
const SLIDE_MAX = 0.45;
function slideAssist(ax, d) {
  if (Math.abs(d) < 1e-6) return false;
  const ox = ax === 'x' ? 'z' : 'x', base = { x: player.x, z: player.z };
  const at = (side, fwd) => { const p = { x: base.x, z: base.z }; p[ox] += side; p[ax] += fwd; return p; };
  for (let k = 1; k <= 9; k++) {
    for (const sg of [1, -1]) {
      const sOff = sg * k * SLIDE_MAX / 9, A = at(sOff, 0), Bp = at(sOff, d);
      if (overlapsAny(A.x, A.z) || overlapsAny(Bp.x, Bp.z)) continue;
      // 側移的路上也不能卡住
      let clear = true;
      for (let q = 1; q < k && clear; q++) { const M = at(sg * q * SLIDE_MAX / 9, 0); if (overlapsAny(M.x, M.z)) clear = false; }
      if (!clear) continue;
      const step = sg * Math.min(Math.abs(sOff), Math.abs(d) * 0.8);
      player[ox] += step;
      pushOut();
      if (overlapsAny(player.x, player.z)) { player.x = base.x; player.z = base.z; return false; }
      return true;
    }
  }
  return false;
}
function insideCollider(x, z, pad) {
  for (const b of colliders) if (x > b.minx - pad && x < b.maxx + pad && z > b.minz - pad && z < b.maxz + pad) return b;
  return null;
}
function inputVec() {
  if (curSheet || mini) return [0, 0];
  const fp = viewMode() === 'first';
  let ix = 0, iy = 0;
  if (keys.has('KeyW') || keys.has('ArrowUp')) iy += 1;
  if (keys.has('KeyS') || keys.has('ArrowDown')) iy -= 1;
  if (keys.has('KeyA') || (!fp && keys.has('ArrowLeft'))) ix -= 1;
  if (keys.has('KeyD') || (!fp && keys.has('ArrowRight'))) ix += 1;
  ix += joy.x; iy += joy.y;
  return [ix, iy];
}
function updatePlayer(dt) {
  if (mini) return false;   // [段 3] 小遊戲自己擺主角的姿勢（miniTick）
  const fp = viewMode() === 'first';
  if (fp && !curSheet) {
    const turn = (keys.has('ArrowLeft') ? 1 : 0) - (keys.has('ArrowRight') ? 1 : 0);
    if (turn) fpv.yaw += turn * 2.2 * dt;
  }
  const [ix, iy] = inputVec();
  const camYaw = fp ? fpv.yaw : cam.yaw;
  const sy = Math.sin(camYaw), cy = Math.cos(camYaw);
  let dx = cy * ix - sy * iy, dz = -sy * ix - cy * iy;
  const len = Math.hypot(dx, dz);
  if (len > 1) { dx /= len; dz /= len; }
  const sp = 4.5 * speedMulAt(player.x, player.z);
  const k = 1 - Math.exp(-14 * dt);
  player.vx += (dx * sp - player.vx) * k;
  player.vz += (dz * sp - player.vz) * k;
  if (len < 0.01 && Math.hypot(player.vx, player.vz) < 0.03) { player.vx = 0; player.vz = 0; }
  if (player.vx || player.vz) {
    // 一步最多 0.2 m（fps 很低時拆成幾小步），細的道具（長椅、立牌）才不會被一步跨過去
    const n = Math.max(1, Math.ceil(Math.max(Math.abs(player.vx), Math.abs(player.vz)) * dt / 0.2));
    for (let k = 0; k < n; k++) { stepAxis('x', player.vx * dt / n); stepAxis('z', player.vz * dt / n); }
  }
  if (fp) player.yaw = fpv.yaw;
  else if (len > 0.05) {
    const ty = Math.atan2(-dx, -dz);
    let d = ty - player.yaw;
    d = ((d + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI;
    const mx = 12 * dt;
    player.yaw += clamp(d, -mx, mx);
  }
  const rm = reduceMotion();
  const gy = groundHeight(player.x, player.z);
  player.y = rm ? gy : player.y + (gy - player.y) * (1 - Math.exp(-20 * dt));
  if (Math.abs(player.y - gy) < 1e-4) player.y = gy;
  const spd = Math.hypot(player.vx, player.vz);
  player.moving = spd > 0.15;
  if (player.moving) { player.phase += dt * 9 * (spd / 4.5); player.swing = Math.min(1, player.swing + dt / 0.15); }
  else player.swing = Math.max(0, player.swing - dt / 0.15);
  const amp = (rm ? 0.4 : 1) * player.swing, sn = Math.sin(player.phase);
  player.legL.rotation.x = 0.6 * sn * amp; player.legR.rotation.x = -0.6 * sn * amp;
  player.armL.rotation.x = -0.7 * sn * amp; player.armR.rotation.x = 0.7 * sn * amp;
  player.bob.position.y = rm ? 0 : Math.abs(sn) * 0.04 * player.swing;
  if (player.handPivot) {
    const hb = rm ? 0 : player.swing;
    player.handPivot.position.set(HAND_POS.x + 0.015 * Math.cos(player.phase / 2) * hb, HAND_POS.y + 0.02 * Math.sin(player.phase) * hb, HAND_POS.z);
  }
  syncPlayerMesh();
  return len > 0.05;
}
function syncPlayerMesh() {
  if (!player.group) return;
  player.group.position.set(player.x, player.y, player.z);
  player.group.rotation.y = player.yaw;
}
const yawFacing = (fx, fz) => Math.atan2(-fx, -fz);
// camAssist：從大地圖「直接到門口」來的時候，第三人稱鏡頭被建築擋住就轉個方向（測試掛勾 goToDoor 不轉，鏡頭維持原樣）
function placeAtDoor(id, camAssist) {
  if (inShop) leaveShop(true);   // [第 10 版] 在店裡用大地圖「直接到門口」：先走出來
  const L = LMAP[id];
  let door, face;
  if (L) { door = L.door; face = L.face; }
  else {
    const sh = state.shops.find(s => s.id === id);
    if (!sh) return false;
    door = shopDoor(sh); face = sh.face;
  }
  const fv = FACE_VEC[face];
  player.x = door[0]; player.z = door[1];
  player.yaw = yawFacing(fv[0], fv[1]);
  player.vx = player.vz = 0;
  player.x = clamp(player.x, -LIMIT, LIMIT); player.z = clamp(player.z, -LIMIT, LIMIT);
  if (viewMode() === 'first') {
    // 第一人稱：從門點再往外退 1 m（還在 1.8 m 的互動範圍內），抬頭一點，看得到門和招牌
    const bx = player.x, bz = player.z;
    const back = camera && camera.aspect < 1 ? FP_DOOR_BACK_PORT : FP_DOOR_BACK;   // 手機直拿畫面窄，多退一點
    player.x = clamp(bx + fv[0] * back, -LIMIT, LIMIT); player.z = clamp(bz + fv[1] * back, -LIMIT, LIMIT);
    pushOut();
    if (overlapsAny(player.x, player.z) || Math.hypot(player.x - door[0], player.z - door[1]) > 1.6) { player.x = bx; player.z = bz; }
    fpv.yaw = yawFacing(-fv[0], -fv[1]); fpv.pitch = FP_DOOR_PITCH; player.yaw = fpv.yaw;
  } else if (camAssist) doorCamAssist(fv);
  afterTeleport();
  return true;
}
const FP_DOOR_BACK = 1.0, FP_DOOR_BACK_PORT = 1.5, FP_DOOR_PITCH = 0.2, FP_PITCH = -0.08;
// 第三人稱到門口：鏡頭被建築擋住時（例如門朝北的家），轉到看得到主角的方向（先試門的正面，再試左右）
function doorCamAssist(fv) {
  if (!camera || !occluders.length) return;
  const front = Math.atan2(fv[0], fv[1]);
  const cands = [cam.yaw, front, front + 0.5, front - 0.5, front + 1.0, front - 1.0];
  const save = cam.yaw;
  for (const y of cands) {
    cam.yaw = y;
    thirdPose(0, TMP.v2, TMP.v);
    const c = TMP.v2;
    let blocked = false;
    for (const hy of [0.3, 1.0, 1.8]) if (lineBlocked(c.x, c.y, c.z, player.x, hy + (player.y || 0), player.z, null)) { blocked = true; break; }
    if (!blocked) { cam.yaw = Math.atan2(Math.sin(y), Math.cos(y)); return; }
  }
  cam.yaw = save;
}
function teleportTo(x, z, yaw) {
  if (inShop) leaveShop(true);
  player.x = clamp(Number(x) || 0, -LIMIT, LIMIT); player.z = clamp(Number(z) || 0, -LIMIT, LIMIT);
  if (yaw != null && Number.isFinite(Number(yaw))) { player.yaw = Number(yaw); if (viewMode() === 'first') fpv.yaw = player.yaw; }
  player.vx = player.vz = 0;
  const b = insideCollider(player.x, player.z, PLAYER_R);
  if (b && b.bid && !b.prop) return placeAtDoor(b.bid);
  pushOut();
  afterTeleport();
  return true;
}
function teleport(c, r) {
  if (inShop) leaveShop(true);
  const [x, z] = cellCenter(c, r);
  const b = insideCollider(x, z, PLAYER_R);
  if (b && b.bid && !b.prop) return placeAtDoor(b.bid);
  return teleportTo(x, z);
}
function afterTeleport() {
  camFx.on = false; camFx.w = 0;
  player.y = groundHeight(player.x, player.z);
  applyViewVisibility();
  syncPlayerMesh();
  if (camera) updateCamera(0, true);
  updateTarget();
  scheduleSave();
}
function keepPlayerOut(sh) {
  const b = insideCollider(player.x, player.z, PLAYER_R - 0.002);
  if (b && b.bid === sh.id) placeAtDoor(sh.id);
}

// =====================================================================
// camera：第三人稱跟隨（預設）＋第一人稱
// =====================================================================
const cam = { yaw: 0, pitch: 0.75, dist: 12 };
const fpv = { yaw: 0, pitch: -0.08 };
function clampCam() { cam.pitch = clamp(cam.pitch, 0.35, 1.25); cam.dist = clamp(cam.dist, 6, 22); fpv.pitch = clamp(fpv.pitch, -1.2, 0.9); }
// 直拿（畫面比寬高 < 1）時垂直視角加大；第一人稱橫拿與桌機 70°
function fovFor(aspect) {
  if (viewMode() === 'first') {
    if (!(aspect < 1)) return 70;
    return Math.min(80, 2 * Math.atan(Math.tan(35 * Math.PI / 180) * Math.pow(1 / aspect, 0.55)) * 180 / Math.PI);
  }
  if (!(aspect < 1)) return 50;
  const t = Math.tan(25 * Math.PI / 180) * Math.pow(1 / aspect, 0.55);
  return Math.min(72, 2 * Math.atan(t) * 180 / Math.PI);
}
function applyProjection() {
  if (!camera) return;
  camera.aspect = window.innerWidth / Math.max(1, window.innerHeight);
  camera.fov = fovFor(camera.aspect);
  camera.near = viewMode() === 'first' ? 0.05 : 0.1;
  camera.updateProjectionMatrix();
  applyHandPose();
}
const lookAhead = () => (camera && camera.aspect < 1 ? clamp((1 - camera.aspect) * 6, 0, 3.2) : 0);
const distMul = () => (camera && camera.aspect < 1 ? 1 + (1 - camera.aspect) * 0.45 : 1);
// 蓋好／擴大營業時，鏡頭暫時拉遠、轉到店的正面，把整棟店框進來，之後慢慢回來（減少動態效果時不做）
const camFx = { on: false, t: 0, w: 0, hold: 2.3, x: 0, y: 0, z: 0, yaw: 0 };
function startShowcase(sh, height) {
  if (reduceMotion() || !camera) return;
  const { x, z } = shopBox(sh), v = FACE_VEC[sh.face], base = Math.atan2(v[0], v[1]);
  Object.assign(camFx, { on: true, t: 0, x, z, y: Math.max(1.1, height * 0.45), yaw: base });
  // 先試正面，再試左右偏 0.6、1.0：挑一個看過去不會被別的建築、磚頭塔擋住的角度
  const corner = s => [x + v[0] * 1.7 + v[1] * 1.4 * s, 1.5, z + v[1] * 1.7 - v[0] * 1.4 * s];
  const pts = [[x, 0.6, z], [x, height * 0.5, z], [x, height * 0.95, z], corner(1), corner(-1)];
  for (const d of [0, 0.6, -0.6, 1.0, -1.0]) {
    camFx.yaw = base + d;
    thirdPose(1, TMP.v2, TMP.v);
    const c = TMP.v2;
    if (!pts.some(q => lineBlocked(c.x, c.y, c.z, q[0], q[1], q[2], sh.id))) { camFx.blocked = false; return; }
  }
  camFx.yaw = base; camFx.blocked = true;
}
const angDiff = (a, b) => { let d = (a - b) % (Math.PI * 2); if (d > Math.PI) d -= Math.PI * 2; if (d < -Math.PI) d += Math.PI * 2; return d; };
function tickCamFx(dt, moving) {
  if (!camFx.on) return 0;
  if (reduceMotion()) { camFx.on = false; camFx.w = 0; applyViewVisibility(); return 0; }
  camFx.t += dt;
  if (moving && camFx.t > 0.3 && camFx.t < camFx.hold) camFx.t = camFx.hold;
  const goal = camFx.t < camFx.hold ? 1 : 0;
  camFx.w = goal > camFx.w ? Math.min(1, camFx.w + dt / 0.7) : Math.max(0, camFx.w - dt / 0.9);
  if (!goal && camFx.w <= 0) camFx.on = false;
  applyViewVisibility();
  return camFx.w * camFx.w * (3 - 2 * camFx.w);
}
// 開場明信片鏡頭：歡迎卡開著時，鏡頭壓低、看得到天空和方塊雲；按「開始走走」後 0.7 秒滑回平常的角度
const introCam = { on: false, w: 0, t: 0 };
function setIntroCam(on) {
  introCam.on = on; introCam.t = 0;
  if (on && viewMode() === 'third') { introCam.w = 1; if (camera) updateCamera(0, true); }
  if (!on && reduceMotion()) introCam.w = 0;
}
function tickIntroCam(dt) {
  if (introCam.on || introCam.w <= 0) return;
  if (reduceMotion()) { introCam.w = 0; return; }
  introCam.t += dt;
  const p = Math.min(1, introCam.t / 0.7);
  introCam.w = 1 - (1 - Math.pow(1 - p, 3));
}
// 鏡頭不出小鎮外 ±CAM_BOX（邊界格只種矮灌木、高的樹都在更外面）：要出去時先把鏡頭抬高，抬到底再拉近
const CAM_BOX = 25.5, PITCH_MAX = 1.3;
function camBoxLimit(tx, tz, yaw, pitch, dist) {
  const sx = Math.sin(yaw), sz = Math.cos(yaw);
  let hmax = Infinity;
  if (sx > 1e-4) hmax = Math.min(hmax, (CAM_BOX - tx) / sx); else if (sx < -1e-4) hmax = Math.min(hmax, (CAM_BOX + tx) / -sx);
  if (sz > 1e-4) hmax = Math.min(hmax, (CAM_BOX - tz) / sz); else if (sz < -1e-4) hmax = Math.min(hmax, (CAM_BOX + tz) / -sz);
  hmax = Math.max(0.5, hmax);
  if (Math.cos(pitch) * dist <= hmax) return [pitch, dist];
  const p = Math.acos(clamp(hmax / dist, -1, 1));
  if (p <= PITCH_MAX) return [p, dist];
  return [PITCH_MAX, hmax / Math.cos(PITCH_MAX)];
}
// 第三人稱的鏡頭位置（w：展示鏡頭的權重）
function thirdPose(w, outPos, outLook) {
  let yaw = cam.yaw, pitch = cam.pitch, dist = cam.dist * distMul(), tx = player.x, ty = 1.1 + (player.y || 0), tz = player.z;
  const fp = viewMode() === 'first';
  if (fp) { yaw = fpv.yaw; dist = 12 * distMul(); pitch = 0.75; }
  const iw = fp ? 0 : introCam.w * (1 - w);
  if (iw > 0) { pitch += (0.12 - pitch) * iw; dist += 5 * iw; }
  if (w > 0) {
    yaw += angDiff(camFx.yaw, yaw) * w;
    pitch += (0.55 - pitch) * w;
    dist += (Math.min(26, Math.max(dist, 12) + 6) - dist) * w;
    tx += (camFx.x - tx) * w; ty += (camFx.y - ty) * w; tz += (camFx.z - tz) * w;
  }
  // [第 10 版] 店裡面：鏡頭抬高、拉近一點（像從上面看娃娃屋）
  // 手機直拿畫面高：往下看多一點，不往前多看（不然上半部都是房間外面）
  if (inShop && !fp) { pitch = Math.max(pitch, camera && camera.aspect < 1 ? 1.12 : 0.85); dist = Math.min(dist, (7 + inShop.room.d * 0.45) * distMul()); }
  const ah = inShop ? 0 : lookAhead() * (1 - w) * (1 - iw);
  if (ah > 0) { tx -= Math.sin(yaw) * ah; tz -= Math.cos(yaw) * ah; }
  [pitch, dist] = camBoxLimit(tx, tz, yaw, pitch, dist);
  outLook.set(tx, ty, tz);
  const cp = Math.cos(pitch);
  outPos.set(tx + Math.sin(yaw) * cp * dist, ty + Math.sin(pitch) * dist, tz + Math.cos(yaw) * cp * dist);
}
function updateCamera(dt, snap, fxW) {
  if (mini) { miniCamera(dt, snap); return; }   // [段 3] 小遊戲：鏡頭固定在球道／打擊區後面
  const w = fxW || 0;
  if (viewMode() === 'first') {
    const eyeY = (player.y || 0) + 1.45;
    TMP.q.setFromEuler(TMP.e.set(fpv.pitch, fpv.yaw, 0, 'YXZ'));
    if (w > 0) {
      // 蓋好、擴大營業：暫時從眼睛移到第三人稱的展示位置，之後回到眼睛
      thirdPose(1, TMP.v2, TMP.v);
      camera.position.copy(TMP.v2);
      camera.lookAt(TMP.v);
      TMP.q2.copy(camera.quaternion);
      camera.position.set(player.x, eyeY, player.z).lerp(TMP.v2, w);
      camera.quaternion.copy(TMP.q).slerp(TMP.q2, w);
    } else {
      camera.position.set(player.x, eyeY, player.z);
      camera.quaternion.copy(TMP.q);
    }
    return;
  }
  thirdPose(w, TMP.v2, TMP.v);
  if (snap || reduceMotion()) camera.position.copy(TMP.v2);
  else camera.position.lerp(TMP.v2, 1 - Math.exp(-8 * dt));
  camera.lookAt(TMP.v);
}
// 切換視角（設定、V 鍵、測試掛勾共用）：存檔＋Toast
function setView(v, quiet) {
  const nv = v === 'first' ? 'first' : 'third';
  if (nv === viewMode()) return nv;
  if (nv === 'first') {
    fpv.yaw = cam.yaw; fpv.pitch = FP_PITCH; player.yaw = fpv.yaw;
    // 站在門口切第一人稱：照「直接到門口」的做法往外退一步、面向門，畫面才看得到門和招牌
    const t = computeTarget();
    if (t && t.kind === 'door') {
      const L = LMAP[t.id], sh = L ? null : state.shops.find(x => x.id === t.id);
      const dp = L ? L.door : sh ? shopDoor(sh) : null;
      if (dp && Math.hypot(player.x - dp[0], player.z - dp[1]) < 1.0) { state.settings.view = nv; placeAtDoor(t.id); }
    }
  }
  else { cam.yaw = fpv.yaw; }
  state.settings.view = nv;
  camFx.on = false; camFx.w = 0;
  applyProjection();
  applyViewVisibility();
  if (renderer) { for (const o of occluders) if (o.rec.faded) setFaded(o.rec, false); syncPlayerMesh(); updateCamera(0, true); }
  if (!quiet) toast(nv === 'first' ? '換成第一人稱' : '換成第三人稱');
  scheduleSave();
  return nv;
}

// =====================================================================
// input：鍵盤、滑鼠、觸控、搖桿
// =====================================================================
const keys = new Set();
const MOVE_KEYS = new Set(['KeyW', 'KeyA', 'KeyS', 'KeyD', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight']);
const joy = { x: 0, y: 0, id: null, cx: 0, cy: 0 };
const drags = new Map();
let pinchD = 0;
const isTypingTarget = t => !!t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.tagName === 'SELECT' || t.isContentEditable);
function clearInput() {
  keys.clear();
  joy.x = joy.y = 0;
  if (joy.id != null) { joy.id = null; if (el.knob) el.knob.style.transform = ''; }
}
// 對話框打開那一刻還按著的鍵（例如按住空白鍵進門）：之後的自動重複 keydown 和放開時的 keyup 都不要打到對話框裡的按鈕
const downCodes = new Set(), guardCodes = new Set();
function armKeyGuard() { guardCodes.clear(); for (const c of downCodes) guardCodes.add(c); }
function clearKeyGuard() { guardCodes.clear(); }
function bindKeyGuard() {
  window.addEventListener('keydown', e => {
    if (guardCodes.has(e.code)) {
      if (e.repeat) { e.preventDefault(); e.stopImmediatePropagation(); return; }
      guardCodes.delete(e.code);
    }
    downCodes.add(e.code);
  }, true);
  window.addEventListener('keyup', e => {
    downCodes.delete(e.code);
    if (guardCodes.has(e.code)) { guardCodes.delete(e.code); e.preventDefault(); e.stopImmediatePropagation(); }
  }, true);
  window.addEventListener('blur', () => { downCodes.clear(); guardCodes.clear(); });
}
function focusCanvas() { try { el.canvas.focus({ preventScroll: true }); } catch (e) { /* 不影響遊戲 */ } }
function setTouchMode(v) {
  if (isTouch === v) return;
  isTouch = v;
  applyLayout();
  lastPromptKey = '';
  updateTarget();
}
function onKeyDown(e) {
  if (curSheet) { onSheetKey(e); return; }
  if (isTypingTarget(e.target)) return;
  const c = e.code;
  if ((c === 'Space' || c === 'Enter' || c === 'NumpadEnter') && e.target !== el.canvas && e.target && e.target.closest && e.target.closest('button,[role=button],a,summary')) return;
  if (mini && (c === 'Escape' || c === 'KeyV')) { e.preventDefault(); if (c === 'Escape' && !e.repeat) endMini(); return; }
  if (mini && c === 'KeyQ') { e.preventDefault(); if (!e.repeat && (mini.kind === 'batting' ? miniSpeed() : miniSpin())) miniHudUpdate(mini); return; }   // [12/9] 保齡球換曲球、[12/10] 撞球換桿法、[12/12] 打擊練習換球速
  if (mini && mini.kind === 'batting' && (c === 'KeyW' || c === 'ArrowUp' || c === 'KeyS' || c === 'ArrowDown')) { e.preventDefault(); if (!e.repeat && miniZone(c === 'KeyW' || c === 'ArrowUp' ? 1 : -1)) miniHudUpdate(mini); return; }   // [12/10] 打擊練習選高低
  if (MOVE_KEYS.has(c)) { keys.add(c); e.preventDefault(); return; }
  if (c === 'Space' || c === 'KeyE') { e.preventDefault(); if (!e.repeat) interact(); return; }
  if (e.repeat) return;
  if (c === 'KeyM') { e.preventDefault(); openMap(); }
  else if (c === 'KeyL') { e.preventDefault(); openLedger(); }
  else if (c === 'KeyB') { e.preventDefault(); openBricks(); }
  else if (c === 'KeyV') { e.preventDefault(); setView(viewMode() === 'first' ? 'third' : 'first'); }
}
function bindInput() {
  bindKeyGuard();
  window.addEventListener('keydown', onKeyDown);
  window.addEventListener('keyup', e => keys.delete(e.code));
  window.addEventListener('blur', clearInput);
  const cv = el.canvas;
  cv.addEventListener('contextmenu', e => e.preventDefault());
  cv.addEventListener('pointerdown', e => {
    if (e.pointerType === 'touch') setTouchMode(true);
    focusCanvas();
    if (mini) { if (e.button === 0 || e.pointerType === 'touch') miniAction(); return; }   // [段 3] 小遊戲：點畫面＝按空白鍵
    drags.set(e.pointerId, { x: e.clientX, y: e.clientY });
    try { cv.setPointerCapture(e.pointerId); } catch (err) { /* 舊瀏覽器 */ }
    if (drags.size === 2) { const [a, b] = [...drags.values()]; pinchD = Math.hypot(a.x - b.x, a.y - b.y); }
  });
  cv.addEventListener('pointermove', e => {
    const d = drags.get(e.pointerId);
    if (!d) return;
    const dx = e.clientX - d.x, dy = e.clientY - d.y;
    d.x = e.clientX; d.y = e.clientY;
    const fp = viewMode() === 'first';
    if (drags.size === 1) {
      if (fp) { fpv.yaw -= dx * 0.005; fpv.pitch -= dy * 0.004; }
      else { cam.yaw -= dx * 0.005; cam.pitch += dy * 0.004; }
      clampCam();
    } else if (drags.size === 2 && !fp) {
      const [a, b] = [...drags.values()];
      const nd = Math.hypot(a.x - b.x, a.y - b.y);
      if (pinchD > 10 && nd > 10) { cam.dist *= pinchD / nd; clampCam(); }
      pinchD = nd;
    }
  });
  const endDrag = e => { if (drags.delete(e.pointerId) && drags.size < 2) pinchD = 0; if (!drags.size) scheduleSave(); };
  cv.addEventListener('pointerup', endDrag);
  cv.addEventListener('pointercancel', endDrag);
  cv.addEventListener('wheel', e => {
    e.preventDefault();
    if (viewMode() === 'first') return;
    cam.dist *= 1 + e.deltaY * 0.001;
    clampCam();
    scheduleSave();
  }, { passive: false });
  // 搖桿
  const J = el.joystick;
  const moveJoy = e => {
    let dx = e.clientX - joy.cx, dy = e.clientY - joy.cy;
    const L = Math.hypot(dx, dy);
    if (L > 48) { dx *= 48 / L; dy *= 48 / L; }
    el.knob.style.transform = 'translate(' + dx.toFixed(1) + 'px,' + dy.toFixed(1) + 'px)';
    const m = Math.min(L, 48) / 48;
    const mag = m < 0.12 ? 0 : Math.min(1, (m - 0.12) / (0.85 - 0.12));
    if (L > 0.001 && mag > 0) { const lx = dx / Math.hypot(dx, dy), ly = dy / Math.hypot(dx, dy); joy.x = lx * mag; joy.y = -ly * mag; }
    else { joy.x = 0; joy.y = 0; }
  };
  J.addEventListener('pointerdown', e => {
    e.preventDefault();
    if (e.pointerType === 'touch') setTouchMode(true);
    if (curSheet) return;
    joy.id = e.pointerId;
    try { J.setPointerCapture(e.pointerId); } catch (err) { /* 舊瀏覽器 */ }
    const r = J.getBoundingClientRect();
    joy.cx = r.left + r.width / 2; joy.cy = r.top + r.height / 2;
    moveJoy(e);
  });
  J.addEventListener('pointermove', e => { if (e.pointerId === joy.id) moveJoy(e); });
  const endJoy = e => { if (e.pointerId !== joy.id) return; joy.id = null; joy.x = joy.y = 0; el.knob.style.transform = ''; };
  J.addEventListener('pointerup', endJoy);
  J.addEventListener('pointercancel', endJoy);
  J.addEventListener('lostpointercapture', endJoy);
  el.actionBtn.addEventListener('click', () => { interact(); });
  el.prompt.addEventListener('click', () => { interact(); if (!curSheet) focusCanvas(); });
  window.addEventListener('pointerdown', e => { if (e.pointerType === 'touch') setTouchMode(true); }, true);
}

// =====================================================================
// interact：目標判斷、提示（判定不看視線：主角站的位置、門點距離、腳下那格）
// =====================================================================
let curTarget = null, lastPromptKey = '';
function computeTarget() {
  if (mini) return miniTarget();   // [段 3] 玩小遊戲：提示列寫怎麼操作
  if (inShop) return insideTarget();   // [第 10 版] 店裡面：櫃台、門口
  let best = null, bd = 1.8;
  for (const L of LANDMARKS) {
    const d = Math.hypot(player.x - L.door[0], player.z - L.door[1]);
    if (d < bd) { bd = d; best = { kind: 'door', id: L.id, label: L.name, verb: L.verb }; }
  }
  for (const sh of state.shops) {
    const dp = shopDoor(sh), d = Math.hypot(player.x - dp[0], player.z - dp[1]);
    if (d < bd) { bd = d; best = { kind: 'door', id: sh.id, label: sh.name, verb: '進入「' + sh.name + '」' }; }
  }
  const pre = isTouch ? '點右下按鈕' : '按空白鍵';
  if (best) return { kind: 'door', id: best.id, label: best.label, prompt: pre + best.verb, action: '進入' };
  if (Math.hypot(player.x, player.z) < 2.2) return { kind: 'tower', id: 'tower', label: '磚頭塔', prompt: pre + '看看磚頭塔', action: '看看' };
  const [c, r] = cellOf(player.x, player.z);
  if (!inGrid(c, r)) return null;
  const i = r * G + c, ch = state.land[i];
  if (ch === 'O' && rules.canBuildHere(state, i)) return { kind: 'lot', id: 'cell-' + i, i, label: '空地', prompt: pre + '在這塊空地蓋東西', action: '蓋' };
  if (ch === 'W') {
    if (rules.claimable(state, i)) return { kind: 'claim', id: 'cell-' + i, i, label: '可以圈的地', prompt: pre + '圈這塊地', action: '圈地' };
    return { kind: 'far', id: 'cell-' + i, i, label: '野地', prompt: '這塊地要先圈旁邊的地，才接得上小鎮', action: '' };
  }
  return null;
}
function updateTarget() {
  curTarget = curSheet ? null : computeTarget();
  renderPrompt();
}
function renderPrompt() {
  if (!el.prompt) return;
  const t = curTarget;
  updateMarker(t);
  const key = t ? t.kind + '|' + t.id + '|' + t.prompt + '|' + isTouch : '';
  if (key === lastPromptKey) return;
  lastPromptKey = key;
  if (!t) {
    el.promptWrap.hidden = true; el.prompt.textContent = ''; el.actionBtn.hidden = true;
    return;
  }
  el.prompt.textContent = t.prompt;
  el.prompt.classList.toggle('info', t.kind === 'far');
  el.promptKey.hidden = t.kind === 'far' || isTouch;
  el.promptWrap.hidden = false;
  el.actionBtn.hidden = !isTouch || t.kind === 'far';
  el.actionBtn.textContent = t.action;
}
function interact() {
  if (curSheet || !renderer) return;
  const t = computeTarget();
  if (!t) return;
  if (t.kind === 'mini') miniAction();
  else if (t.kind === 'door') openDoor(t.id);
  else if (t.kind === 'exit' || t.kind === 'counter' || t.kind === 'game' || t.kind === 'ticket') insideInteract(t);   // [12/12] 稅務的抽號碼機
  else if (t.kind === 'tower') openTower();
  else if (t.kind === 'lot') openBuild(t.i);
  else if (t.kind === 'claim') openClaim(t.i);
}
function openDoor(id) {
  if (id === 'conv' || id === 'super') openExpense(id);
  else if (id === 'office') openOffice('checkin');
  else if (id === 'home') openHome();
  else if (id === 'post') openPost();
  else enterShop(id);   // [第 10 版] 自己的店：走進去（店家卡在櫃台）
}
