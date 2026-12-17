// =====================================================================
// 動作：跑 rules，成功後更新 3D、HUD、動畫並存檔（UI 與測試掛勾共用）
// =====================================================================
function doAction(name, ...args) {
  const fn = rules[name];
  if (typeof fn !== 'function') return { ok: false, why: '沒有這個動作' };
  const res = fn(state, ...args);
  if (MUTATING.has(name) && res && res.ok) afterAction(name, args, res);
  return res;
}
function afterAction(name, args, res) {
  const has3d = !!renderer;
  // [第 10 版] 在店裡擴大營業、用大地圖蓋東西：先走到店外，照原本的動畫看（改名就留在店裡）
  if (inShop && name !== 'renameShop') leaveShop(true);
  switch (name) {
    case 'addExpense': {
      // [第 9 版] 朋友請客的那頓換朋友磚頭（res.key＝friends）
      const C = CAT[res.entry.cat], K = CAT[res.key || res.entry.cat];
      const l2 = res.bricks > 0 ? '+' + res.bricks + ' ' + K.brick : '零頭 +' + money(res.entry.amount);
      toast('記好了：' + C.name + ' ' + money(res.entry.amount), l2);
      floatText(l2);
      fxGain(res.key || res.entry.cat, res.bricks);
      beep(SND.brick);
      break;
    }
    case 'addIncome':
      toast('收入記好了：' + ICAT[res.entry.cat].name + ' ' + money(res.entry.amount), '收入不換磚頭');
      break;
    case 'checkIn': case 'undoCheckIn':
      if (has3d) updateLamps();
      break;
    case 'buildShop':
      if (has3d) {
        const v = addShopVisual(res.shop);
        rebuildColliders();
        keepPlayerOut(res.shop);
        fxBuild(res.shop, v);
        afterShopChange(res.shop);
        updateTower();
        startShowcase(res.shop, v.height);
      }
      toast('「' + res.shop.name + '」蓋好了！');
      beep(SND.build);
      break;
    case 'expandShop':
      if (has3d) {
        removeShopVisual(res.shop.id);
        const v = addShopVisual(res.shop);
        rebuildColliders();
        keepPlayerOut(res.shop);
        fxBuild(res.shop, v, res.shop.size - 1);
        updateTower();
        startShowcase(res.shop, v.height);
      }
      toast('「' + res.shop.name + '」擴大營業了！', '現在是' + shopSizeName(res.shop));
      beep(SND.build);
      break;
    case 'renameShop':
      if (has3d) renameShopVisual(res.shop);
      insideRename(res.shop);
      toast('店名換好了：「' + res.shop.name + '」');
      break;
    case 'layRoad':
      if (has3d) { fxRoad(res.i); updateTower(); }
      toast('馬路鋪好了');
      beep(SND.tick);
      break;
    case 'claimLand':
      if (has3d) { fxClaim(res.i); updateTower(); }
      toast('這塊地圈進小鎮了，可以在上面蓋店');
      beep(SND.tick);
      break;
    case 'deleteEntry':
      toast('這筆帳拿掉了', res.entry.kind !== 'expense' ? null : res.take > 0 ? '收回 ' + res.take + ' 塊' + CAT[brickKey(res.entry)].brick
        : res.give > 0 ? '多了 ' + res.give + ' 塊' + CAT[brickKey(res.entry)].brick : null);
      break;
    default: break;
  }
  refreshHud();
  mapDirty = true;
  lastPromptKey = '';
  scheduleSave();
}
function debugGrant(cat, n) {
  if (!CAT[cat]) return false;
  const k = Math.max(0, Math.floor(Number(n) || 0));
  state.inv[cat] += k;
  refreshHud();
  scheduleSave();
  return state.inv[cat];
}
function doReset() {
  if (inShop) leaveShop(true);
  for (const a of anims.splice(0)) { try { if (a.step) a.step(1); if (a.done) a.done(); } catch (e) { /* 收尾 */ } }
  roadsAnimating.clear(); claimPending.clear();
  const view = viewMode();
  state = store.makeDefault(today());
  state.seenIntro = true;
  state.settings.view = view;
  applyMotion();
  player.x = SPAWN.x; player.z = SPAWN.z; player.yaw = SPAWN.yaw; player.vx = player.vz = 0; player.y = 0;
  fpv.yaw = SPAWN.yaw; fpv.pitch = FP_PITCH;
  Object.assign(cam, CAM_DEFAULT);
  camFx.on = false; camFx.w = 0;
  if (renderer) {
    rebuildAllShops(); rebuildRoads(); updateTower(); updateLamps();
    applyViewVisibility(); syncPlayerMesh(); updateCamera(0, true);
  }
  refreshHud();
  saveNow();
  closeSheet();
  toast('回到一開始的示範資料了');
}

// =====================================================================
// 存檔
// =====================================================================
let saveTimer = 0;
function syncPlayerToState() {
  // [第 10 版] 在店裡：記店門口（重新整理從外面開始）
  const p = inShop ? inShop.ret : player;
  state.player = { x: Math.round(p.x * 1000) / 1000, z: Math.round(p.z * 1000) / 1000, yaw: Math.round(p.yaw * 1000) / 1000 };
  state.cam = { yaw: inShop ? inShop.ret.camYaw : cam.yaw, pitch: cam.pitch, dist: cam.dist };
}
function saveNow() {
  if (saveTimer) { clearTimeout(saveTimer); saveTimer = 0; }
  if (!state) return;
  syncPlayerToState();
  state.savedAt = new Date().toISOString();
  store.write(state);
}
function scheduleSave() {
  if (saveTimer) return;
  saveTimer = setTimeout(() => { saveTimer = 0; saveNow(); }, 250);
}

// =====================================================================
// loop、畫質
// =====================================================================
let lastT = 0, booted = false, lastInfo = { calls: 0, triangles: 0 }, lastPosSave = 0;
const frameTimes = [];
const quality = { t0: 0, frames: 0, done: false };
function fps() {
  if (frameTimes.length < 2) return 0;
  const span = frameTimes[frameTimes.length - 1] - frameTimes[0];
  return span > 0 ? Math.round((frameTimes.length - 1) / span * 1000 * 10) / 10 : 0;
}
function setShadows(on) {
  renderer.shadowMap.enabled = !!on;
  sun.castShadow = !!on;
  if (W.decal) W.decal.material.opacity = on ? 0.28 : 0.42;
  scene.traverse(o => { if (o.material && o.material.needsUpdate !== undefined) o.material.needsUpdate = true; });
}
// 桌機：連續 3 秒 < 40fps → 關陰影、pixelRatio 1（一次）
function lowerQuality() {
  quality.done = true;
  setShadows(false);
  renderer.setPixelRatio(1);
  renderer.setSize(window.innerWidth, window.innerHeight, false);
}
// 手機：第一階 pixelRatio 1、雲隱藏；第二階最外圈 12 個地形區塊隱藏（只留中間 2×2）
function lowerMobile(tier) {
  if (tier >= 1 && qualityState.tier < 1) {
    renderer.setPixelRatio(1);
    renderer.setSize(window.innerWidth, window.innerHeight, false);
    qualityState.cloudsHidden = true;
    for (const m of W.clouds) m.visible = false;
  }
  if (tier >= 2 && qualityState.tier < 2) {
    qualityState.farHidden = true;
    for (const m of W.chunks) if (m && !m.userData.town) m.visible = false;
  }
  qualityState.tier = Math.max(qualityState.tier, tier);
}
function tickQuality(now) {
  if (qualityState.locked || quality.done) return;
  if (!quality.t0) { quality.t0 = now; quality.frames = 0; return; }
  quality.frames++;
  const span = now - quality.t0;
  if (!isTouch) {
    if (!renderer.shadowMap.enabled) { quality.done = true; return; }
    if (span >= 3000) { if ((quality.frames - 1) / span * 1000 < 40) lowerQuality(); quality.t0 = now; quality.frames = 0; }
  } else if (span >= 4000) {
    const f = (quality.frames - 1) / span * 1000;
    if (qualityState.tier === 0 && f < 24) lowerMobile(1);
    else if (qualityState.tier === 1 && f < 20) { lowerMobile(2); quality.done = true; }
    quality.t0 = now; quality.frames = 0;
  }
}
function frame(now) {
  requestAnimationFrame(frame);
  if (document.hidden) { lastT = 0; return; }
  const dt = lastT ? Math.min(0.1, Math.max(0, (now - lastT) / 1000)) : 1 / 60;
  lastT = now;
  if (root.classList.contains('reduce-motion') !== reduceMotion()) applyMotion();
  const moving = updatePlayer(dt);
  miniTick(dt);
  tickIntroCam(dt);
  updateCamera(dt, false, tickCamFx(dt, moving));
  updateOcclusion();
  frame.lodT = (frame.lodT || 0) + dt;
  if (frame.lodT >= 0.25) { frame.lodT = 0; updateSignLod(); }
  if (!curSheet) updateTarget();
  tickMarker();
  tickAnims();
  if (!reduceMotion()) { tickMovers(dt); updateClouds(dt); }
  tickFloats(dt);
  frame.mapT = (frame.mapT || 0) + dt;
  if (frame.mapT >= 0.1 || mapDirty) { frame.mapT = 0; drawMinimap(); }
  insideLive(dt);   // [12/12] 稅務叫號燈
  insideTick();
  renderer.info.reset();
  renderer.render(scene, camera);
  if (viewMode() === 'first' && ((player.handPivot && player.handPivot.visible) || FX.overlay > 0)) renderOverlay();
  lastInfo = { calls: renderer.info.render.calls, triangles: renderer.info.render.triangles };
  frameTimes.push(now);
  while (frameTimes.length > 2 && now - frameTimes[0] > 2000) frameTimes.shift();
  tickQuality(now);
  if (player.moving && now - lastPosSave > 3000) { lastPosSave = now; scheduleSave(); }
  if (!booted) {
    booted = true;
    hooks.ready = true;
    document.body.dataset.townReady = '1';
  }
}
// 第一人稱的右手、飛進背包的小磚：清掉深度後另外畫一輪（只畫 layer 1），永遠在最上面、自己照深度排好
function renderOverlay() {
  const ac = renderer.autoClear, su = renderer.shadowMap.autoUpdate, bg = scene.background;
  renderer.autoClear = false; renderer.shadowMap.autoUpdate = false; scene.background = null;
  renderer.clearDepth();
  camera.layers.set(OVERLAY_LAYER);
  try { renderer.render(scene, camera); }
  finally { camera.layers.set(0); scene.background = bg; renderer.autoClear = ac; renderer.shadowMap.autoUpdate = su; }
}
function onResize() {
  applyLayout();
  if (!renderer) return;
  renderer.setSize(window.innerWidth, window.innerHeight, false);
  applyProjection();
}

// =====================================================================
// 測試掛勾 window.brickTown
// =====================================================================
const r3 = v => Math.round(v * 1000) / 1000;
function findRec(id) { return landmarkVis[id] || shopVis.get(id) || null; }
function chunksVisible() {
  if (!camera) return 0;
  camera.updateMatrixWorld();
  TMP.m4.multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse);
  const fr = new THREE.Frustum().setFromProjectionMatrix(TMP.m4);
  return W.chunks.filter(m => m && m.visible && fr.intersectsObject(m)).length;
}
const hooks = {
  version: 2,
  look: 'voxel',
  ready: false,
  getState() { syncPlayerToState(); return deepCopy(state); },
  getPlayer() { const [c, r] = cellOf(player.x, player.z); return { x: player.x, z: player.z, y: player.y, yaw: player.yaw, c, r, moving: player.moving, speedMul: speedMulAt(player.x, player.z), view: viewMode(), inShop: inShop ? inShop.id : null, mini: mini ? mini.kind : null }; },
  // [第 10 版] 店裡面
  inside() { return insideInfo(); },
  insideSim(sec) { const n = Math.round((Number(sec) || 0) / 0.05); for (let k = 0; k < n; k++) insideLive(0.05, true); return insideInfo(); },   // 測試用：店裡的時間往前算
  insideFreeze(on) { const Q = inShop && inShop.queue; if (Q) Q.frozen = !!on; return !!(Q && Q.frozen); },   // 測試用：叫號燈不跟真的時間跳
  goInside(spot) { return insideGo(spot); },
  // [段 3] 小遊戲（保齡球、打擊練習）
  mini() { return miniInfo(); },
  miniStart(kind, lane, opt) { return startMini(String(kind), Number(lane) || 0, opt || {}); },
  miniAction() { miniAction(); return miniInfo(); },
  miniSpin() { miniSpin(); if (mini) miniHudUpdate(mini); return miniInfo(); },
  miniSpeed() { miniSpeed(); if (mini) miniHudUpdate(mini); return miniInfo(); },
  miniEnd() { return endMini(); },
  miniSim(sec) { return miniSim(Number(sec) || 0); },
  miniFreeze(on) { if (mini) mini.frozen = !!on; return !!(mini && mini.frozen); },
  miniSet(o) {
    if (!mini || !o) return miniInfo();
    if (mini.kind === 'billiards') {
      // 測試用：直接擺球（{ id, x, z, on }）、設定已經進洞的球
      if (Array.isArray(o.balls)) for (const q of o.balls) { const b = mini.g.balls.find(x => x.id === Number(q.id)); if (b) { if (q.x != null) b.x = Number(q.x); if (q.z != null) b.z = Number(q.z); if (q.on != null) b.on = !!q.on; b.vx = b.vz = 0; b.sx = b.sz = 0; } }
      if (Array.isArray(o.potted)) mini.g.potted = o.potted.map(Number);
      if (o.spin != null) mini.spin = Math.sign(Number(o.spin)) || 0;
      if (o.aim !== undefined) { mini.fixAim = o.aim == null ? null : Number(o.aim); if (mini.fixAim != null && (mini.ph === 'aim' || mini.ph === 'power')) mini.aim = mini.fixAim; }
      if (o.power !== undefined) { mini.fixPow = o.power == null ? null : clamp(Number(o.power), 0, 1); if (mini.fixPow != null && mini.ph === 'power') mini.power = mini.fixPow; }
    }
    if (mini.kind === 'batting') {
      // 測試用：揮的高低、下一球的高低（−1 低、0 中、1 高）；next 要在等球（wait）的時候設，下一輪等球開始時會重抽
      if (o.zone != null) mini.zone = clamp(Math.round(Number(o.zone)) || 0, -1, 1);
      if (o.next != null) mini.next = clamp(Math.round(Number(o.next)) || 0, -1, 1);
      if (o.speed != null) { mini.speed = clamp(Math.round(Number(o.speed)), -1, 2); if (!Number.isFinite(mini.speed)) mini.speed = -1; batSpeedPick = mini.speed; if (mini.hud) mini.hud.key = ''; }
    }
    if (mini.kind === 'bowling') {
      if (o.pos != null) mini.pos = clamp(Number(o.pos), -MG.POS_MAX, MG.POS_MAX);
      if (o.spin != null) mini.spin = Math.sign(Number(o.spin)) || 0;
      if (o.aim !== undefined) mini.fixAim = o.aim == null ? null : clamp(Number(o.aim), -0.3, 0.3);
      if (o.power !== undefined) mini.fixPow = o.power == null ? null : clamp(Number(o.power), 0, 1);
      if (mini.fixAim != null && (mini.ph === 'aim' || mini.ph === 'power')) mini.aim = mini.fixAim;
      if (mini.fixPow != null && mini.ph === 'power') mini.power = mini.fixPow;
    }
    miniSync(mini);
    return miniInfo();
  },
  goToCounter(id) { if (!inShop || inShop.id !== id) { if (inShop) leaveShop(true); placeAtDoor(id); if (!enterShop(id)) return false; } return insideGo('counter'); },
  enterShop(id) { if (inShop) leaveShop(true); placeAtDoor(id); return enterShop(id); },
  leaveShop() { return leaveShop(); },
  previewInside(spec) { if (inShop) leaveShop(true); const o = Object.assign({ id: 'preview', name: '看看擺設', size: 1, face: 'S' }, spec || {}); if (o.kind === 'stadium') o.span = 2; return enterShop(null, { preview: o }); },
  getCamera() { return { yaw: cam.yaw, pitch: cam.pitch, dist: cam.dist, view: viewMode(), fpYaw: fpv.yaw, fpPitch: fpv.pitch }; },
  teleport(c, r) { teleport(c, r); return hooks.getPlayer(); },
  teleportTo(x, z, yaw) { teleportTo(x, z, yaw); return hooks.getPlayer(); },
  goToDoor(id) { return placeAtDoor(id); },
  target() { const t = computeTarget(); return t ? { kind: t.kind, id: t.id, label: t.label, prompt: t.prompt } : null; },
  interact() { interact(); return curSheet ? curSheet.kind : null; },
  shopVisual(id) {
    const v = shopVis.get(id);
    if (!v) return null;
    const p = recProgress(v), b = v.colliderRect;
    return { size: v.size, height: v.height, scaleY: p, progress: p, floors: v.floors, blocks: recBlocks(v), blocksTotal: v.blocksTotal, signText: v.signText, signSize: v.signSize, face: v.face,
      collider: { x: r3((b.minx + b.maxx) / 2), z: r3((b.minz + b.maxz) / 2), w: r3(b.maxx - b.minx), d: r3(b.maxz - b.minz) }, features: v.features.slice() };
  },
  signTexts() { const out = []; if (scene) scene.traverse(o => { if (o.userData && o.userData.signText) out.push(o.userData.signText); }); return out; },
  officeLamps() { return lampState.slice(); },
  towerBricks() { return towerCount; },
  renderInfo() { return renderer ? Object.assign({}, lastInfo, { geometries: renderer.info.memory.geometries, textures: renderer.info.memory.textures, shadows: renderer.shadowMap.enabled, chunksVisible: chunksVisible() }) : null; },
  fps,
  mapCellRect,
  audioState() { return actx ? actx.state : 'none'; },
  // [12/11] 小遊戲音效（測試用）：聲音開關、現在的狀態、最近播出去的、把一個聲音畫進離線 AudioContext 量大小
  setSound(on) { setSound(!!on); return state.settings.sound; },
  sfxInfo() { return { sound: state.settings.sound, ctx: actx ? actx.state : 'none', roll: !!rollLoop, mute: sfxMute, count: sfxCount, log: sfxLog.slice(-80), names: Object.keys(SFX) }; },
  sfxSuspend() { if (actx && actx.state === 'running') actx.suspend(); return actx ? actx.state : 'none'; },   // 測試用：假裝被系統暫停
  miniSoundHints() { return Object.assign({}, MINI_SOUND_HINT); },
  // [12/11] 唱歌：第 k 首的音符（[時間, 第幾個音, 拉長]）和長度（測試看前三首有沒有變）
  ktvNotes(k) { const s = ktvSong(Number(k) || 0); return { name: s.name, len: s.len, beats: s.beats, bars: s.bars, lead: s.lead, bpm: s.bpm, notes: s.notes.map(n => [n.t, n.d, !!n.long]) }; },
  sfxRender(name, v, k) { return sfxRender(String(name), v == null ? 1 : Number(v), k); },
  reduceMotion,
  canSave() { return store.canSave(); },
  today,
  rules,
  act(name, ...args) { return doAction(name, ...args); },
  debugGrant,
  cameraInfo() { return camera ? { fov: camera.fov, aspect: camera.aspect, showcase: camFx.on, x: camera.position.x, y: camera.position.y, z: camera.position.z, view: viewMode(), near: camera.near, eyeY: viewMode() === 'first' ? camera.position.y : null } : null; },
  marker() {
    if (!W.marker) return null;
    const st = MARK_STYLE[markerKind];
    return { visible: W.marker.visible, kind: markerKind, i: markerCell, opacity: MAT.markerFrame.opacity, style: 'frame', color: st ? ncss(st.frame) : null, dashed: st ? st.dashed : false,
      posts: st && st.post && W.markerPosts.visible ? 4 : 0, y: markerY };
  },
  faded() { return viewMode() === 'first' ? [] : occluders.filter(o => o.faded).map(o => o.id); },
  debugShadows(on) { if (!renderer) return false; quality.done = true; setShadows(on); return renderer.shadowMap.enabled; },
  setView(v) { return setView(v); },
  heroInfo() {
    return { visible: !!(player.group && player.group.visible), height: HERO.height, headRatio: HERO.headRatio, colors: Object.assign({}, HERO.colors),
      armL: player.armL.rotation.x, armR: player.armR.rotation.x, legL: player.legL.rotation.x, legR: player.legR.rotation.x, handVisible: !!(player.handPivot && player.handPivot.visible) };
  },
  buildingInfo(id) {
    const v = findRec(id);
    if (!v) return null;
    const b = v.colliderRect;
    let meshes = 0, total = 0;
    // meshes：看得到的 mesh（淡化用的深度、切開後上半段那兩個輔助 mesh 不算）
    v.group.traverse(o => { if (o.isMesh && !o.userData.aux) { total++; let vis = true, p = o; while (p && p !== v.group.parent) { if (!p.visible) { vis = false; break; } p = p.parent; } if (vis) meshes++; } });
    const fm = v.fm;
    return { id: v.id, kind: v.kind, collider: { x: r3((b.minx + b.maxx) / 2), z: r3((b.minz + b.maxz) / 2), w: r3(b.maxx - b.minx), d: r3(b.maxz - b.minz) }, door: { x: r3(v.door[0]), z: r3(v.door[1]) },
      height: v.height, blocks: recBlocks(v), blocksTotal: v.blocksTotal, meshes, meshesTotal: total, ghost: !!v.faded, opacity: v.main.material.opacity, features: v.features.slice(), floors: v.floors,
      cut: v.faded && v.cut < 1e3 ? r3(v.cut) : null, depthPrepass: !!(v.faded && fm && fm.dm.visible && fm.depth.colorWrite === false && fm.depth.depthWrite), solidTop: !!(v.faded && fm && fm.tm.visible),
      ghostTransparent: !!(v.faded && v.main.material.transparent && v.main.material.depthWrite === false) };
  },
  towerInfo() { const layers = Math.ceil(towerSeq.length / 4); return { bricks: towerSeq.length, layers, top: 0.375 + layers * 0.25, colors: towerSeq.slice() }; },
  fx() { return { flying: FX.flying, lastGain: FX.lastGain ? Object.assign({}, FX.lastGain) : null, dust: FX.dust, overlay: FX.overlay }; },
  fxSamples() { return fxSamples(); },
  handInfo() {
    const h = player.hand;
    return h ? { visible: !!(player.handPivot && player.handPivot.visible), layer: h.layers.mask, depthTest: h.material.depthTest, depthWrite: h.material.depthWrite, pos: player.handPivot.position.toArray().map(r3), scale: r3(player.handPivot.scale.x) } : null;
  },
  towerFaded() { return towerRec.faded; },
  overlapNow() { return overlapsAny(player.x, player.z); },
  signInfo(id) {
    const v = findRec(id);
    return v ? v.signs.map(m => ({ role: m.userData.signRole, text: m.userData.signText, w: m.userData.signW, h: m.userData.signH, visible: !!m.visible, lodHidden: !!m.userData.lodHidden })) : null;
  },
  showcaseInfo() { return { on: camFx.on, w: r3(camFx.w), yaw: r3(camFx.yaw), blocked: !!camFx.blocked }; },
  cloudsInView() {
    if (!camera) return 0;
    camera.updateMatrixWorld();
    TMP.m4.multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse);
    const fr = new THREE.Frustum().setFromProjectionMatrix(TMP.m4);
    return W.clouds.filter(m => m.visible && fr.intersectsObject(m)).length;
  },
  introCam() { return { on: introCam.on, w: r3(introCam.w) }; },
  atlasInfo() {
    if (!ATLAS) return null;
    const F = THREE;
    const nm = f => (f === F.NearestFilter ? 'nearest' : f === F.NearestMipmapLinearFilter ? 'nearestMipmapLinear' : f === F.LinearFilter ? 'linear' : f === F.LinearMipmapLinearFilter ? 'linearMipmapLinear' : String(f));
    return { w: atlasCanvas.width, h: atlasCanvas.height, tiles: TILE_NAMES.length, names: TILE_NAMES.slice(), mag: nm(ATLAS.magFilter), min: nm(ATLAS.minFilter), mipmaps: !!ATLAS.generateMipmaps, anisotropy: ATLAS.anisotropy };
  },
  atlasTile(name) { return atlasTileData(name); },
  groundHeight(x, z) { return groundHeight(Number(x), Number(z)); },
  mounds() { return TERR.mounds.filter(m => m && state.land[m.i] === 'W').map(m => ({ i: m.i, x0: m.x0, z0: m.z0, x1: m.x1, z1: m.z1, h: m.h })); },
  cloudInfo() { return cloudData.map(c => ({ x: r3(c.mesh.position.x), y: r3(c.mesh.position.y), z: r3(c.mesh.position.z), blocks: c.blocks, layers: c.layers, w: c.w, d: c.d, h: c.h, visible: c.mesh.visible })); },
  meshKinds() {
    const kinds = {};
    let sprites = 0, points = 0, lines = 0, untagged = 0;
    if (scene) scene.traverse(o => {
      if (o.isSprite) sprites++;
      if (o.isPoints) points++;
      if (o.isLine) lines++;
      if (o.isMesh) { const k = o.userData.kind; if (k) kinds[k] = (kinds[k] || 0) + 1; else untagged++; }
    });
    return { kinds, sprites, points, lines, untagged };
  },
  signScreenRect(id) {
    const v = findRec(id);
    if (!v || !camera) return null;
    const m = v.signs.find(s => s.userData.signRole === 'front');
    if (!m || !m.visible) return null;
    m.updateMatrixWorld(true); camera.updateMatrixWorld();
    const w = m.userData.signW / 2, hh = m.userData.signH / 2, xs = [], ys = [];
    for (const [px, py] of [[-w, -hh], [w, -hh], [w, hh], [-w, hh]]) {
      TMP.v3.set(px, py, 0).applyMatrix4(m.matrixWorld).project(camera);
      if (TMP.v3.z > 1 || TMP.v3.z < -1) return null;
      xs.push((TMP.v3.x + 1) / 2 * window.innerWidth); ys.push((1 - TMP.v3.y) / 2 * window.innerHeight);
    }
    const left = Math.min(...xs), top = Math.min(...ys);
    return { left, top, width: Math.max(...xs) - left, height: Math.max(...ys) - top };
  },
  quality() { return renderer ? { pixelRatio: renderer.getPixelRatio(), shadows: renderer.shadowMap.enabled, antialias: !isTouch, cloudsHidden: qualityState.cloudsHidden, farHidden: qualityState.farHidden, locked: qualityState.locked, tier: qualityState.tier } : null; },
  debugCam(yaw, pitch, dist) { if (yaw != null) cam.yaw = Number(yaw); if (pitch != null) cam.pitch = Number(pitch); if (dist != null) cam.dist = Number(dist); clampCam(); if (camera) updateCamera(0, true); return hooks.getCamera(); },
  debugPauseAnims(on) { return pauseAnims(!!on); },
  // [12/9] 測試用：店裡的碰撞框、房間大小、櫃台前面、出口（test_reach 檢查走不走得到）
  debugInsideCols() { return inShop ? { cols: inShop.cols.map(c => Object.assign({}, c)), room: { w: inShop.room.w, d: inShop.room.d }, counter: inShop.counter ? inShop.counter.spot.slice() : null, exit: inShop.exit.slice(), r: PLAYER_R } : null; },
  // 測試用：在頁面裡直接拿 3D 場景（找重疊閃爍的面）
  debugScene() { return { scene, atlas: { AN, CS, AP }, names: TILE_NAMES.slice() }; },
  debugQuality(mode) {
    if (mode === 'keep') { qualityState.locked = true; quality.done = true; }
    else if (mode === 'low') { qualityState.locked = true; lowerMobile(2); }
    return hooks.quality();
  },
};
window.brickTown = hooks;

// =====================================================================
// boot
// =====================================================================
function showFallback(msg) {
  el.fallbackMsg.textContent = msg;
  el.fallback.hidden = false;
  el.brickTotal.hidden = true;
  el.hudTr.hidden = true;
  el.joystick.hidden = true;
  document.body.dataset.townReady = 'fallback';
}
function initThree() {
  // 頂點色與材質顏色都直接給線性值（lin()），跟方塊畫風樣品同一套光
  if (THREE.ColorManagement && 'legacyMode' in THREE.ColorManagement) THREE.ColorManagement.legacyMode = true;
  renderer = new THREE.WebGLRenderer({ canvas: el.canvas, antialias: !isTouch, powerPreference: 'high-performance' });
  renderer.outputEncoding = THREE.sRGBEncoding;
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, isTouch ? 1.5 : 2));
  renderer.setSize(window.innerWidth, window.innerHeight, false);
  renderer.shadowMap.enabled = !isTouch;
  renderer.shadowMap.type = THREE.PCFShadowMap;
  renderer.localClippingEnabled = true;   // 遮擋淡化：建築從擋到主角的高度切開
  renderer.info.autoReset = false;        // 一個畫面畫兩輪（第一人稱的手），一起算
  initTemps();
  MAT = makeMaterials();
  scene = new THREE.Scene();
  scene.background = new THREE.Color(0xBFE6FF);
  scene.fog = new THREE.Fog(0xDDF1FF, 50, 120);
  hemi = new THREE.HemisphereLight(0xFFF6E6, 0xB9C99A, 0.64);
  hemi.layers.enable(OVERLAY_LAYER);
  scene.add(hemi);
  sun = new THREE.DirectionalLight(0xFFF1D6, 0.5);
  sun.layers.enable(OVERLAY_LAYER);
  sun.position.set(-18, 30, 14);
  sun.target.position.set(0, 0, 0);
  sun.castShadow = !isTouch;
  sun.shadow.mapSize.set(2048, 2048);
  const sc = sun.shadow.camera;
  sc.left = -28; sc.right = 28; sc.top = 28; sc.bottom = -28; sc.near = 1; sc.far = 80;
  sun.shadow.bias = -0.0005; sun.shadow.normalBias = 0.02;
  scene.add(sun, sun.target);
  const aspect = window.innerWidth / Math.max(1, window.innerHeight);
  camera = new THREE.PerspectiveCamera(fovFor(aspect), aspect, 0.1, 200);
  scene.add(camera);
}
function boot() {
  bindDom();
  state = store.load();
  isTouch = !!((window.matchMedia && window.matchMedia('(pointer: coarse)').matches) || navigator.maxTouchPoints > 0);
  applyMotion();
  if (mqReduce.addEventListener) mqReduce.addEventListener('change', applyMotion);
  applyLayout();
  if (typeof THREE === 'undefined') { showFallback('3D 畫面暫時載入不了（連不到 three.js）。可以重新整理再試一次。'); return; }
  try { initThree(); } catch (e) { renderer = null; showFallback('這台裝置暫時顯示不了 3D 畫面。'); return; }
  try {
    buildWorld();
    buildPlayer();
    buildMarker();
  } catch (e) {
    console.info('磚頭小鎮：場景建不起來', e);
    renderer = null;
    showFallback('這台裝置暫時顯示不了 3D 畫面。');
    return;
  }
  player.x = state.player.x; player.z = state.player.z; player.yaw = state.player.yaw;
  Object.assign(cam, state.cam);
  fpv.yaw = player.yaw; fpv.pitch = FP_PITCH;
  clampCam();
  pushOut();
  // 舊存檔的位置可能卡在新版比較大的碰撞框裡：移到那棟的門口（還卡住就回出生點）；庫存、店、帳本都不動
  if (overlapsAny(player.x, player.z)) {
    const b = insideCollider(player.x, player.z, PLAYER_R);
    let ok = false;
    if (b && b.bid) { placeAtDoor(b.bid); ok = !overlapsAny(player.x, player.z); }
    if (!ok) { player.x = SPAWN.x; player.z = SPAWN.z; player.yaw = SPAWN.yaw; fpv.yaw = player.yaw; }
  }
  player.y = groundHeight(player.x, player.z);
  applyProjection();
  applyViewVisibility();
  syncPlayerMesh();
  updateCamera(0, true);
  el.brickTotal.hidden = false;
  el.hudTr.hidden = false;
  applyLayout();
  bindInput();
  bindHud();
  refreshHud();
  updateTarget();
  window.addEventListener('resize', onResize);
  window.addEventListener('pagehide', saveNow);
  document.addEventListener('visibilitychange', () => { if (document.hidden) { saveNow(); sfxStopLoops(); } });
  // 聲音開著才建立；每次碰畫面、按鍵都順便叫醒（iPhone 從背景回來、電腦睡醒會被暫停）
  window.addEventListener('pointerdown', wakeAudio, { passive: true });
  window.addEventListener('keydown', wakeAudio);
  if (document.fonts) {
    if (document.fonts.ready) document.fonts.ready.then(redrawSigns).catch(() => {});
    if (document.fonts.addEventListener) document.fonts.addEventListener('loadingdone', redrawSigns);
  }
  requestAnimationFrame(frame);
  if (!state.seenIntro) openIntro();
  else focusCanvas();
}
if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
else boot();
