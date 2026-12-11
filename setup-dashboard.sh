#!/usr/bin/env bash
# Améliore le dashboard : alerte sonore + clignotement, graphiques FC/SpO2,
# étapes colorées par protocole, design. Depuis la racine du projet.
set -e
S=web-client/src
[ -f $S/App.jsx ] || { echo "Lancez ce script depuis la racine du projet."; exit 1; }

cat > $S/extras.jsx << 'EOF'
import { useState } from "react";

let ctx = null;
let enabled = false;

export function enableSound() {
  try {
    ctx = ctx || new (window.AudioContext || window.webkitAudioContext)();
    if (ctx.state === "suspended") ctx.resume();
    enabled = true;
    return true;
  } catch { return false; }
}

export function alarm(severite) {
  if (!enabled || !ctx) return;
  const n = severite === "CRITICAL" ? 3 : 1;
  for (let k = 0; k < n; k++) {
    const t0 = ctx.currentTime + k * 0.35;
    const o = ctx.createOscillator();
    const g = ctx.createGain();
    o.type = "square";
    o.frequency.value = k % 2 ? 660 : 880;
    g.gain.setValueAtTime(0.0001, t0);
    g.gain.exponentialRampToValueAtTime(0.2, t0 + 0.02);
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + 0.28);
    o.connect(g); g.connect(ctx.destination);
    o.start(t0); o.stop(t0 + 0.3);
  }
}

export function SoundToggle() {
  const [on, setOn] = useState(false);
  const click = () => {
    if (!on && enableSound()) { setOn(true); alarm("CRITICAL"); }
    else { enabled = false; setOn(false); }
  };
  return (
    <button className={`sound ${on ? "on" : ""}`} onClick={click}
      title="Les navigateurs exigent un clic avant de jouer un son">
      {on ? "Son activé" : "Activer le son"}
    </button>
  );
}

function Spark({ title, pts, limit, below, color }) {
  const W = 260, H = 100, P = 16;
  const vals = pts.map((p) => p.v).concat(limit);
  const min = Math.min(...vals) - 5, max = Math.max(...vals) + 5;
  const x = (i) => (pts.length > 1 ? P + (i * (W - 2 * P)) / (pts.length - 1) : W / 2);
  const y = (v) => H - P - ((v - min) / (max - min)) * (H - 2 * P);
  const line = pts.map((p, i) => `${x(i)},${y(p.v)}`).join(" ");
  return (
    <div className="spark">
      <div className="spark-t">{title}</div>
      <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={title}>
        <line x1={P} x2={W - P} y1={y(limit)} y2={y(limit)} className="lim" />
        <text x={W - P} y={y(limit) - 4} textAnchor="end" className="limt">seuil {limit}</text>
        <polyline points={line} fill="none" className="ln" style={{ stroke: color }} />
        {pts.map((p, i) => {
          const bad = below ? p.v < limit : p.v > limit;
          return (
            <g key={i}>
              <circle cx={x(i)} cy={y(p.v)} r={bad ? 5.5 : 3.5} className={bad ? "pt bad" : "pt"} />
              <text x={x(i)} y={y(p.v) - 9} textAnchor="middle" className="val">{p.v}</text>
            </g>
          );
        })}
      </svg>
      <div className="spark-x">{pts.map((p) => p.l).join("  ·  ")}</div>
    </div>
  );
}

export function VitalsChart({ constantes, fc, spo2 }) {
  if (fc == null || spo2 == null) return null;
  const hist = [...(constantes || [])]
    .sort((a, b) => String(a.timestamp).localeCompare(String(b.timestamp)))
    .map((c) => ({
      l: new Date(c.timestamp).toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" }),
      fc: c.frequenceCardiaque, spo2: c.spo2,
    }));
  const all = [...hist, { l: "Alerte", fc, spo2 }];
  return (
    <div className="sparks">
      <Spark title="Fréquence cardiaque (bpm)" pts={all.map((p) => ({ l: p.l, v: p.fc }))} limit={130} color="#c8401f" />
      <Spark title="SpO2 (%)" pts={all.map((p) => ({ l: p.l, v: p.spo2 }))} limit={90} below color="#1d7874" />
    </div>
  );
}
EOF

cat > $S/enhance.css << 'EOF'
/* Améliorations du dashboard (chargé après App.css) */
body { background: #f1f5f6; }
.top { background: linear-gradient(135deg, #0b3c49, #135a63); color: #fff; box-shadow: 0 2px 10px rgba(11,60,73,.25); }
.top h1 { color: #fff; letter-spacing: .3px; }
.tabs button { border-radius: 999px; transition: background .15s; }
.tabs button[aria-selected="true"] { background: #fff; color: #0b3c49; font-weight: 700; }
.live { color: #d7eef0; }
.sound { border: 1px solid rgba(255,255,255,.5); background: transparent; color: #fff; border-radius: 999px; padding: 6px 14px; cursor: pointer; font-weight: 600; }
.sound.on { background: #2a9d8f; border-color: #2a9d8f; }

.panel { background: #fff; border-radius: 14px; box-shadow: 0 1px 3px rgba(11,60,73,.08), 0 6px 18px rgba(11,60,73,.05); border: 0; }
.panel h2 { color: #0b3c49; }
.panel h3 { color: #135a63; margin-top: 18px; }

/* Bandeau d'alerte clignotant jusqu'au clic sur « Vu » */
.banner.blink { animation: blink 1s ease-in-out infinite; box-shadow: 0 0 0 0 rgba(200,64,31,.6); }
@keyframes blink {
  0%, 100% { background: #b3261e; box-shadow: 0 0 0 0 rgba(200,64,31,.55); }
  50% { background: #e8452a; box-shadow: 0 0 0 10px rgba(200,64,31,0); }
}
@media (prefers-reduced-motion: reduce) { .banner.blink { animation: none; } }

/* Liste d'alertes */
.alist li button { border-radius: 10px; transition: background .12s, transform .12s; }
.alist li button:hover { background: #e6f1f2; transform: translateX(2px); }
.alist li.crit button[aria-current="true"] { background: #fdecea; }

/* Constantes vitales */
.vitals { display: flex; gap: 14px; margin: 12px 0; }
.vitals > div { flex: 1; background: #fdecea; border-radius: 12px; padding: 10px 14px; display: flex; flex-direction: column; }
.vitals b { font-size: 2rem; color: #b3261e; line-height: 1.1; }
.vitals span { color: #6b7a80; font-size: .85rem; }
.sparks { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin: 6px 0 4px; }
.spark { background: #f6f9fa; border-radius: 12px; padding: 10px 12px; }
.spark-t { font-weight: 700; color: #0b3c49; font-size: .9rem; margin-bottom: 2px; }
.spark svg { width: 100%; height: auto; display: block; }
.spark .lim { stroke: #9aa8ad; stroke-dasharray: 4 3; stroke-width: 1; }
.spark .limt { fill: #6b7a80; font-size: 9px; }
.spark .ln { stroke-width: 2.5; stroke-linejoin: round; }
.spark .pt { fill: #fff; stroke: #135a63; stroke-width: 2; }
.spark .pt.bad { fill: #b3261e; stroke: #b3261e; }
.spark .val { font-size: 10px; font-weight: 700; fill: #1b2a30; }
.spark-x { color: #6b7a80; font-size: .75rem; text-align: center; }
@media (max-width: 700px) { .sparks { grid-template-columns: 1fr; } }

/* Étapes du workflow : timeline colorée par protocole */
.steps { list-style: none; padding: 0; margin: 8px 0; }
.steps li { display: flex; align-items: center; gap: 12px; padding: 9px 12px; margin-bottom: 8px; background: #f6f9fa; border-radius: 10px; }
.steps li > span:nth-child(2) { flex: 1; font-weight: 600; }
.steps .detail { display: block; font-weight: 400; color: #6b7a80; font-size: .85rem; }
.steps .proto { min-width: 70px; text-align: center; color: #fff; border-radius: 999px; padding: 3px 10px; font-size: .8rem; font-weight: 700; background: #3d5a66; }
.proto.p-SOAP { background: #6a4c93; }
.proto.p-REST { background: #1d7874; }
.proto.p-GraphQL { background: #ad1f6b; }
.proto.p-gRPC { background: #b85c00; }

/* Statistiques admin */
.stat { border-radius: 14px; box-shadow: 0 1px 3px rgba(11,60,73,.08); }
EOF

cat > patch-dashboard.cjs << 'EOF'
const fs = require("fs");
const f = "web-client/src/App.jsx";
let s = fs.readFileSync(f, "utf8");
if (s.includes("./extras")) { console.log("App.jsx déjà modifié, rien à faire."); process.exit(0); }
const edits = [
  ['import { BASE, del, get, gql, listenAlerts, post, put } from "./api";',
   'import { BASE, del, get, gql, listenAlerts, post, put } from "./api";\nimport { SoundToggle, VitalsChart, alarm } from "./extras";\nimport "./enhance.css";'],
  ['setFresh(novel[0].alerteId);', 'setFresh(novel[0].alerteId);\n        alarm(novel[0].severite);'],
  ['<h3>Déroulement du workflow</h3>',
   '<VitalsChart constantes={d?.constantes} fc={i.frequenceCardiaque} spo2={i.spo2} />\n\n      <h3>Déroulement du workflow</h3>'],
  ['<div className="banner" role="alert">', '<div className="banner blink" role="alert">'],
  ['<span className="proto">{e.protocole}</span>', "<span className={`proto p-${e.protocole}`}>{e.protocole}</span>"],
  ['<span className="live">', '<SoundToggle />\n        <span className="live">'],
];
for (const [a] of edits) if (s.split(a).length !== 2) { console.error("Ancre introuvable ou multiple : " + a); process.exit(1); }
fs.writeFileSync(f + ".bak", s);
for (const [a, b] of edits) s = s.replace(a, () => b);
fs.writeFileSync(f, s);
console.log("App.jsx modifié (sauvegarde : App.jsx.bak).");
EOF

node patch-dashboard.cjs
rm patch-dashboard.cjs
if [ -z "$SKIP_BUILD" ]; then
  echo "Compilation de vérification..."
  (cd web-client && npm run build) && echo "OK : dashboard compilé. Suite : docker compose up -d --build web-client"
fi
