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
