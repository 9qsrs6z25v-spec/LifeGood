// 找「重疊閃爍」（z-fighting）：兩個面在同一個平面上、朝同一個方向、面積有重疊 → 手機分不出誰在前面，會閃出鋸齒。
// zscan 整個丟進頁面裡跑（page.evaluate），只回傳找到的問題。opt.kinds：要掃哪些 mesh（userData.kind）。
// 每個 mesh 是 Geo 做的：每 4 個頂點一個四邊形。同一個方塊切成的小格只在邊上相接（重疊面積 0），不會算進來。
function zscan(opt) {
  const T = window.THREE, dbg = brickTown.debugScene(), AT = dbg.atlas, names = dbg.names;
  const kinds = new Set(opt.kinds), minArea = opt.minArea || 1e-4, tolD = opt.tolD || 1e-3;
  const quads = [];
  const nm = new T.Matrix3();
  dbg.scene.traverse(m => {
    if (!m.isMesh || !kinds.has(m.userData.kind) || m.userData.aux) return;   // aux：淡化用的影子副本（故意跟本體重疊）
    if (m.material && m.material.depthWrite === false) return;   // 不寫深度的半透明（地上的影子）：重疊只是混色，不會閃
    const g = m.geometry, pos = g && g.attributes.position, nor = g && g.attributes.normal, col = g && g.attributes.color, uv = g && g.attributes.uv;
    if (!pos || !nor || pos.count % 4) return;
    m.updateMatrixWorld(true);
    const e = m.matrixWorld.elements;
    nm.getNormalMatrix(m.matrixWorld);
    const ne = nm.elements;
    for (let q = 0; q < pos.count; q += 4) {
      const P = [];
      for (let k = 0; k < 4; k++) {
        const x = pos.getX(q + k), y = pos.getY(q + k), z = pos.getZ(q + k);
        P.push([e[0] * x + e[4] * y + e[8] * z + e[12], e[1] * x + e[5] * y + e[9] * z + e[13], e[2] * x + e[6] * y + e[10] * z + e[14]]);
      }
      const ax = nor.getX(q), ay = nor.getY(q), az = nor.getZ(q);
      let nx = ne[0] * ax + ne[3] * ay + ne[6] * az, ny = ne[1] * ax + ne[4] * ay + ne[7] * az, nz = ne[2] * ax + ne[5] * ay + ne[8] * az;
      const L = Math.hypot(nx, ny, nz) || 1; nx /= L; ny /= L; nz /= L;
      const d = nx * P[0][0] + ny * P[0][1] + nz * P[0][2];
      if (ny < -0.999 && P.every(p => p[1] < 1.44)) continue;   // 朝下的面只有從下面看得到；鏡頭最低是第一人稱的眼睛 1.45 m → 比這低的朝下面永遠看不到
      let tile = -1;
      if (uv) { const uc = (uv.getX(q) + uv.getX(q + 2)) / 2, vc = (uv.getY(q) + uv.getY(q + 2)) / 2; tile = Math.floor(uc * AT.AP / AT.CS) + Math.floor((1 - vc) * AT.AP / AT.CS) * AT.AN; }
      const c = col ? [col.getX(q), col.getY(q), col.getZ(q)] : [1, 1, 1];
      const lo = [0, 1, 2].map(t => Math.min(pos.getX(q) * (t === 0) + pos.getY(q) * (t === 1) + pos.getZ(q) * (t === 2), ...[1, 2, 3].map(k => [pos.getX(q + k), pos.getY(q + k), pos.getZ(q + k)][t])));
      const hi = [0, 1, 2].map(t => Math.max(pos.getX(q) * (t === 0) + pos.getY(q) * (t === 1) + pos.getZ(q) * (t === 2), ...[1, 2, 3].map(k => [pos.getX(q + k), pos.getY(q + k), pos.getZ(q + k)][t])));
      quads.push({ m, P, n: [nx, ny, nz], d, tile, c, mat: m.material && m.material.uuid, loc: lo.concat(hi).map(v => Math.round(v * 1000) / 1000), ln: [ax, ay, az].map(v => Math.round(v)) });
    }
  });
  // 同一個平面（法線一樣、距離差 < tolD）分組；距離用 tolD 的格子，鄰格也要比
  const groups = new Map(), nkey = n => n.map(v => Math.round(v * 1000)).join(',');
  for (const Q of quads) {
    const k = nkey(Q.n) + '|' + Math.round(Q.d / tolD);
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(Q);
  }
  // 投影到平面：丟掉法線最大的那一軸
  const proj = Q => { const a = Q.n.map(Math.abs), i = a[0] >= a[1] && a[0] >= a[2] ? 0 : a[1] >= a[2] ? 1 : 2, u = (i + 1) % 3, v = (i + 2) % 3; return Q.P.map(p => [p[u], p[v]]); };
  const area = poly => { let s = 0; for (let i = 0; i < poly.length; i++) { const a = poly[i], b = poly[(i + 1) % poly.length]; s += a[0] * b[1] - a[1] * b[0]; } return s / 2; };
  const ccw = poly => (area(poly) < 0 ? poly.slice().reverse() : poly);
  function clip(subj, clipP) {
    let out = subj;
    for (let i = 0; i < clipP.length && out.length; i++) {
      const A = clipP[i], B = clipP[(i + 1) % clipP.length], inp = out; out = [];
      const side = p => (B[0] - A[0]) * (p[1] - A[1]) - (B[1] - A[1]) * (p[0] - A[0]);
      for (let j = 0; j < inp.length; j++) {
        const P = inp[j], Qp = inp[(j + 1) % inp.length], sp = side(P), sq = side(Qp);
        if (sp >= 0) out.push(P);
        if ((sp >= 0) !== (sq >= 0)) { const t = sp / (sp - sq); out.push([P[0] + (Qp[0] - P[0]) * t, P[1] + (Qp[1] - P[1]) * t]); }
      }
    }
    return out;
  }
  const bb = poly => { let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity; for (const [x, y] of poly) { x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y); } return [x0, y0, x1, y1]; };
  for (const Q of quads) { Q.p2 = ccw(proj(Q)); Q.bb = bb(Q.p2); }
  const found = [], seen = new Set();
  for (const [k, list] of groups) {
    const [nk, dk] = k.split('|');
    const cand = list.concat(groups.get(nk + '|' + (Number(dk) + 1)) || []);
    for (let i = 0; i < list.length; i++) for (let j = 0; j < cand.length; j++) {
      const A = list[i], B = cand[j];
      if (A === B || (j < list.length && j <= i)) continue;
      if (Math.abs(A.d - B.d) > tolD) continue;
      if (A.bb[2] <= B.bb[0] || B.bb[2] <= A.bb[0] || A.bb[3] <= B.bb[1] || B.bb[3] <= A.bb[1]) continue;
      const I = clip(A.p2, B.p2);
      if (I.length < 3) continue;
      const ar = Math.abs(area(I));
      if (ar < minArea) continue;
      const same = A.tile === B.tile && A.mat === B.mat && A.c.every((v, t) => Math.abs(v - B.c[t]) < 2e-3);
      const cx = I.reduce((s, p) => s + p[0], 0) / I.length, cy = I.reduce((s, p) => s + p[1], 0) / I.length;
      const P0 = A.P.reduce((s, p) => s.map((v, t) => v + p[t] / 4), [0, 0, 0]);
      const rec = { kinds: [A.m.userData.kind, B.m.userData.kind], n: A.n.map(v => Math.round(v * 100) / 100), d: Math.round(A.d * 1000) / 1000, dd: Math.round(Math.abs(A.d - B.d) * 1e4) / 1e4,
        area: Math.round(ar * 1e4) / 1e4, at: P0.map(v => Math.round(v * 100) / 100), uv2: [Math.round(cx * 100) / 100, Math.round(cy * 100) / 100],
        tiles: [names[A.tile] || A.tile, names[B.tile] || B.tile], colors: [A.c, B.c].map(c => c.map(v => Math.round(v * 100) / 100).join('/')), same, locA: A.loc, locB: B.loc, ln: A.ln, sameMesh: A.m === B.m };
      const sk = JSON.stringify([rec.n, rec.d, rec.uv2, rec.tiles, rec.colors]);
      if (seen.has(sk)) continue;
      seen.add(sk);
      found.push(rec);
    }
  }
  return { quads: quads.length, found };
}
module.exports = { zscan };
