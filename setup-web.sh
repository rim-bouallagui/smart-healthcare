#!/bin/bash
# À lancer depuis la racine du projet : /c/dev/smart-healthcare
set -e
[ -d web-client ] || { echo "Lancez ce script depuis la racine (dossier contenant web-client)"; exit 1; }
S=web-client/src
mkdir -p $S

# ---------------------------------------------------------------- api.js
cat > $S/api.js << 'EOF'
// En dev (npm run dev) on appelle la gateway directement ; en production (nginx) on passe par le même domaine.
export const BASE = import.meta.env.DEV ? "http://localhost:8080" : "";

async function req(path, opts = {}) {
  const r = await fetch(BASE + path, { headers: { "Content-Type": "application/json" }, ...opts });
  if (!r.ok) {
    let m = r.statusText || "Erreur " + r.status;
    try { const j = await r.json(); m = j.message || j.detail || j.error || m; } catch { /* corps vide */ }
    throw new Error(m);
  }
  if (r.status === 204) return null;
  const t = await r.text();
  return t ? JSON.parse(t) : null;
}

export const get = (p) => req(p);
export const post = (p, b) => req(p, { method: "POST", body: b === undefined ? undefined : JSON.stringify(b) });
export const put = (p, b) => req(p, { method: "PUT", body: JSON.stringify(b) });
export const del = (p) => req(p, { method: "DELETE" });

export async function gql(query) {
  const r = await post("/graphql", { query });
  if (r.errors) throw new Error(r.errors[0].message);
  return r.data;
}

// Lecture du flux SSE (fetch + reader : fonctionne quel que soit le nom des événements).
export function listenAlerts(onEvent, onState) {
  let stop = false;
  let ctrl = null;
  (async function loop() {
    while (!stop) {
      ctrl = new AbortController();
      try {
        const r = await fetch(BASE + "/orchestrator/alerts/stream", {
          headers: { Accept: "text/event-stream" }, signal: ctrl.signal,
        });
        onState(true);
        const reader = r.body.getReader();
        const dec = new TextDecoder();
        let buf = "";
        for (;;) {
          const { value, done } = await reader.read();
          if (done) break;
          buf += dec.decode(value, { stream: true }).replace(/\r\n/g, "\n");
          let i;
          while ((i = buf.indexOf("\n\n")) >= 0) {
            const block = buf.slice(0, i);
            buf = buf.slice(i + 2);
            let name = "message", data = "";
            for (const line of block.split("\n")) {
              if (line.startsWith("event:")) name = line.slice(6).trim();
              else if (line.startsWith("data:")) data += line.slice(5).trim();
            }
            if (data || name !== "message") onEvent(name, data);
          }
        }
      } catch { if (stop) return; }
      onState(false);
      await new Promise((res) => setTimeout(res, 3000));
    }
  })();
  return () => { stop = true; if (ctrl) ctrl.abort(); };
}
EOF

# ---------------------------------------------------------------- main.jsx
cat > $S/main.jsx << 'EOF'
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "./index.css";
import "./App.css";
import App from "./App.jsx";

createRoot(document.getElementById("root")).render(
  <StrictMode>
    <App />
  </StrictMode>
);
EOF

# ---------------------------------------------------------------- index.css
cat > $S/index.css << 'EOF'
*, *::before, *::after { box-sizing: border-box; }
html, body, #root { margin: 0; min-height: 100%; }
body {
  font-family: "Segoe UI", system-ui, -apple-system, Roboto, sans-serif;
  background: #f2f5f4;
  color: #14282b;
  line-height: 1.5;
}
EOF

# ---------------------------------------------------------------- App.css
cat > $S/App.css << 'EOF'
:root {
  --paper: #f2f5f4; --card: #ffffff; --ink: #14282b; --muted: #5d7275;
  --line: #d5dedc; --teal: #1f6f6b; --teal-soft: #e0eeed;
  --bad: #b8322a; --bad-soft: #fbe9e7; --warn: #a9701a; --warn-soft: #fbf1dc;
  --ok: #2b7a4b; --ok-soft: #e2f1e8;
}
a, button, select, input { font: inherit; }
button, select, input { color: inherit; }
:focus-visible { outline: 3px solid var(--teal); outline-offset: 2px; }

.top { background: var(--ink); color: #fff; display: flex; flex-wrap: wrap; align-items: center; gap: 12px 28px; padding: 12px 24px; }
.top h1 { font-size: 1.15rem; margin: 0; font-weight: 600; letter-spacing: .01em; }
.tabs { display: flex; gap: 4px; }
.tabs button { background: transparent; border: 0; color: #b9cbcc; padding: 8px 14px; border-radius: 6px; cursor: pointer; }
.tabs button[aria-selected="true"] { background: #fff; color: var(--ink); font-weight: 600; }
.live { margin-left: auto; font-size: .85rem; color: #b9cbcc; display: flex; align-items: center; gap: 8px; }
.dot { width: 10px; height: 10px; border-radius: 50%; background: #7d8e90; }
.dot.on { background: #4ed08a; }

main { max-width: 1280px; margin: 0 auto; padding: 20px 24px 48px; }
h2 { font-size: 1.05rem; margin: 0 0 10px; }
h3 { font-size: .95rem; margin: 16px 0 6px; }
.panel { background: var(--card); border: 1px solid var(--line); border-radius: 8px; padding: 16px; margin-bottom: 16px; }
.grid2 { display: grid; grid-template-columns: minmax(280px, 380px) 1fr; gap: 16px; align-items: start; }
.grid2b { display: grid; grid-template-columns: 1fr 1fr; gap: 16px; align-items: start; }
@media (max-width: 900px) { .grid2, .grid2b { grid-template-columns: 1fr; } }

.row { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
label.f { display: flex; flex-direction: column; gap: 3px; font-size: .85rem; color: var(--muted); }
input, select { border: 1px solid var(--line); border-radius: 6px; padding: 7px 10px; background: #fff; min-width: 0; }
.btn { background: var(--teal); color: #fff; border: 0; border-radius: 6px; padding: 8px 14px; cursor: pointer; font-weight: 600; }
.btn:disabled { opacity: .5; cursor: default; }
.btn.alt { background: transparent; color: var(--teal); border: 1px solid var(--teal); }
.btn.danger { background: transparent; color: var(--bad); border: 1px solid var(--bad); }
.btn.small { padding: 4px 10px; font-size: .85rem; }

.badge { display: inline-block; padding: 1px 9px; border-radius: 99px; font-size: .8rem; font-weight: 600; }
.badge.ok { background: var(--ok-soft); color: var(--ok); }
.badge.warn { background: var(--warn-soft); color: var(--warn); }
.badge.bad { background: var(--bad-soft); color: var(--bad); }
.badge.info { background: var(--teal-soft); color: var(--teal); }
.muted { color: var(--muted); }
.empty { color: var(--muted); padding: 12px 0; }
.err { background: var(--bad-soft); color: var(--bad); padding: 8px 12px; border-radius: 6px; margin-bottom: 12px; }

.banner { background: var(--bad); color: #fff; border-radius: 8px; padding: 12px 16px; margin-bottom: 16px; display: flex; gap: 12px; align-items: center; justify-content: space-between; animation: pulse 1.6s ease-out 1; }
.banner button { background: #fff; color: var(--bad); border: 0; border-radius: 6px; padding: 4px 12px; cursor: pointer; font-weight: 600; }
@keyframes pulse { 0% { box-shadow: 0 0 0 0 rgba(184, 50, 42, .6); } 100% { box-shadow: 0 0 0 18px rgba(184, 50, 42, 0); } }
@media (prefers-reduced-motion: reduce) { .banner { animation: none; } }

.alist { list-style: none; margin: 0; padding: 0; }
.alist li button { width: 100%; text-align: left; background: none; border: 0; border-left: 4px solid var(--line); padding: 10px 12px; cursor: pointer; border-bottom: 1px solid var(--line); }
.alist li button[aria-current="true"] { background: var(--teal-soft); }
.alist li.crit button { border-left-color: var(--bad); }
.alist .l1 { display: flex; justify-content: space-between; gap: 8px; font-weight: 600; }
.alist .l2 { font-size: .85rem; color: var(--muted); }

.vitals { display: flex; gap: 28px; margin: 6px 0 4px; }
.vitals b { font-size: 1.9rem; display: block; line-height: 1.1; }
.vitals span { font-size: .85rem; color: var(--muted); }

.steps { list-style: none; margin: 0; padding: 0; }
.steps li { display: grid; grid-template-columns: 78px 1fr auto; gap: 10px; align-items: baseline; padding: 7px 0; border-bottom: 1px solid var(--line); }
.steps .proto { font-size: .8rem; font-weight: 600; background: var(--teal-soft); color: var(--teal); border-radius: 4px; padding: 1px 6px; text-align: center; }
.steps .detail { font-size: .85rem; color: var(--muted); display: block; }

table { width: 100%; border-collapse: collapse; font-size: .92rem; }
th, td { text-align: left; padding: 7px 8px; border-bottom: 1px solid var(--line); vertical-align: top; }
th { font-weight: 600; color: var(--muted); font-size: .85rem; }
.scroll { overflow-x: auto; }
pre.q { background: #eef3f2; border-radius: 6px; padding: 8px 10px; font-size: .8rem; overflow-x: auto; margin: 8px 0 0; }
.kv { display: grid; grid-template-columns: 130px 1fr; gap: 3px 10px; font-size: .92rem; }
.kv dt { color: var(--muted); } .kv dd { margin: 0; }
.stats { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 12px; margin-bottom: 16px; }
.stat { background: var(--card); border: 1px solid var(--line); border-radius: 8px; padding: 12px 16px; }
.stat b { font-size: 1.6rem; display: block; line-height: 1.2; }
.bar { height: 8px; background: var(--teal); border-radius: 4px; }
EOF

# ---------------------------------------------------------------- App.jsx
cat > $S/App.jsx << 'EOF'
import { useCallback, useEffect, useRef, useState } from "react";
import { BASE, del, get, gql, listenAlerts, post, put } from "./api";

const fmt = (s) => (s ? new Date(s).toLocaleString("fr-FR", { dateStyle: "short", timeStyle: "short" }) : "");
const cls = (s) => (s === "OK" || s === "PRISE_EN_CHARGE" || s === "CONFIRME" ? "ok" : s === "ERREUR" ? "bad" : "warn");
const risqueCls = (r) => (r === "ELEVE" ? "bad" : r === "MOYEN" ? "warn" : "ok");
const nom = (d) => (d ? `${d.prenom} ${d.nom}` : "");

/* ============================================================ Fiche d'intervention */
function Fiche({ i }) {
  if (!i) return <div className="panel empty">Aucune intervention sélectionnée.</div>;
  const d = i.dossier;
  return (
    <div className="panel">
      <div className="row" style={{ justifyContent: "space-between" }}>
        <h2 style={{ margin: 0 }}>{i.type}{d ? ` : ${nom(d)}` : ` : patient ${i.patientId}`}</h2>
        <span className={`badge ${cls(i.statut)}`}>{i.statut?.replaceAll("_", " ").toLowerCase()}</span>
      </div>
      <p className="muted" style={{ margin: "2px 0" }}>Reçue le {fmt(i.recueLe)}, traitée en {i.dureeMs} ms</p>
      <div className="vitals">
        <div><b>{i.frequenceCardiaque}</b><span>battements/min</span></div>
        <div><b>{i.spo2} %</b><span>SpO2</span></div>
      </div>

      <h3>Déroulement du workflow</h3>
      <ol className="steps">
        {(i.etapes || []).map((e, k) => (
          <li key={k}>
            <span className="proto">{e.protocole}</span>
            <span>{e.etape}<span className="detail">{e.detail}</span></span>
            <span className={`badge ${cls(e.statut)}`}>{e.statut}</span>
          </li>
        ))}
      </ol>

      <div className="grid2b">
        <div>
          <h3>Couverture CNAM</h3>
          {i.couverture ? (
            <dl className="kv">
              <dt>N° CNAM</dt><dd>{i.couverture.numCnam}</dd>
              <dt>Droits</dt><dd><span className={`badge ${i.couverture.droitsOuverts ? "ok" : "bad"}`}>{i.couverture.droitsOuverts ? "ouverts" : "expirés"}</span></dd>
              <dt>Remboursement</dt><dd>{i.couverture.tauxRemboursement} %</dd>
              <dt>Feuille de soins</dt><dd>{i.feuilleDeSoins ? `${i.feuilleDeSoins.numero} (${i.feuilleDeSoins.montantRembourse} DT)` : "non émise"}</dd>
            </dl>
          ) : <p className="empty">Pas de données.</p>}
        </div>
        <div>
          <h3>Rendez-vous d'urgence</h3>
          {i.rendezVous ? (
            <dl className="kv">
              <dt>N°</dt><dd>{i.rendezVous.id}</dd>
              <dt>Créneau</dt><dd>{i.rendezVous.creneauId}</dd>
              <dt>Statut</dt><dd><span className={`badge ${cls(i.rendezVous.statut)}`}>{i.rendezVous.statut}</span></dd>
            </dl>
          ) : <p className="empty">Aucun rendez-vous.</p>}
        </div>
      </div>

      {d && (
        <>
          <h3>Dossier médical</h3>
          <dl className="kv">
            <dt>Patient</dt><dd>{nom(d)}, {d.age} ans</dd>
            <dt>Service</dt><dd>{d.service}, {d.pathologie}</dd>
            <dt>Risque</dt><dd><span className={`badge ${risqueCls(d.risque)}`}>{d.risque}</span></dd>
            <dt>Traitement</dt><dd>{(d.traitement || []).join(", ")}</dd>
          </dl>
          <div className="grid2b">
            <div>
              <h3>Dernières constantes</h3>
              <table><thead><tr><th>Date</th><th>FC</th><th>SpO2</th><th>Temp.</th></tr></thead>
                <tbody>{(d.constantes || []).map((c, k) => (
                  <tr key={k}><td>{fmt(c.timestamp)}</td><td>{c.frequenceCardiaque}</td><td>{c.spo2}</td><td>{c.temperature}</td></tr>
                ))}</tbody></table>
            </div>
            <div>
              <h3>Alertes récentes</h3>
              <table><thead><tr><th>Date</th><th>Type</th><th>Gravité</th></tr></thead>
                <tbody>{(d.alertes || []).map((a) => (
                  <tr key={a.id}><td>{fmt(a.timestamp)}</td><td>{a.type}</td><td>{a.severite}</td></tr>
                ))}</tbody></table>
            </div>
          </div>
          <h3>Historique de soins</h3>
          <table><thead><tr><th>Date</th><th>Acte</th><th>Médecin</th></tr></thead>
            <tbody>{(d.historiqueSoins || []).map((h, k) => (
              <tr key={k}><td>{h.date}</td><td>{h.acte}</td><td>{h.medecin}</td></tr>
            ))}</tbody></table>
        </>
      )}
    </div>
  );
}

/* ============================================================ Patients (GraphQL) */
function PatientsPanel() {
  const [service, setService] = useState("");
  const [risque, setRisque] = useState("");
  const [services, setServices] = useState([]);
  const [rows, setRows] = useState([]);
  const [query, setQuery] = useState("");
  const [err, setErr] = useState("");

  useEffect(() => {
    gql("{ patients { service } }")
      .then((d) => setServices([...new Set(d.patients.map((p) => p.service))]))
      .catch(() => {});
  }, []);

  useEffect(() => {
    const args = [service && `service: ${JSON.stringify(service)}`, risque && `risque: ${risque}`].filter(Boolean).join(", ");
    const q = `{ patients${args ? `(${args})` : ""} { id nom prenom age service pathologie risque } }`;
    setQuery(q);
    gql(q).then((d) => { setRows(d.patients); setErr(""); }).catch((e) => setErr(e.message));
  }, [service, risque]);

  return (
    <div className="panel">
      <h2>Patients suivis</h2>
      <div className="row">
        <label className="f">Service
          <select value={service} onChange={(e) => setService(e.target.value)}>
            <option value="">Tous</option>
            {services.map((s) => <option key={s}>{s}</option>)}
          </select>
        </label>
        <label className="f">Niveau de risque
          <select value={risque} onChange={(e) => setRisque(e.target.value)}>
            <option value="">Tous</option>
            <option value="ELEVE">Élevé</option><option value="MOYEN">Moyen</option><option value="FAIBLE">Faible</option>
          </select>
        </label>
      </div>
      {err && <div className="err" style={{ marginTop: 10 }}>{err}</div>}
      <div className="scroll">
        <table style={{ marginTop: 10 }}>
          <thead><tr><th>Patient</th><th>Âge</th><th>Service</th><th>Pathologie</th><th>Risque</th></tr></thead>
          <tbody>
            {rows.map((p) => (
              <tr key={p.id}><td>{nom(p)}</td><td>{p.age}</td><td>{p.service}</td><td>{p.pathologie}</td>
                <td><span className={`badge ${risqueCls(p.risque)}`}>{p.risque}</span></td></tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 && !err && <p className="empty">Aucun patient pour ces filtres.</p>}
      </div>
      <pre className="q">{query}</pre>
    </div>
  );
}

/* ============================================================ Dashboard médecin */
function Doctor({ onLive }) {
  const [list, setList] = useState([]);
  const [selId, setSelId] = useState(null);
  const [fresh, setFresh] = useState(null);
  const [pats, setPats] = useState([]);
  const [sim, setSim] = useState({ patient: "1", type: "TACHYCARDIE" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const known = useRef(new Set());
  const initial = useRef(true);

  const refresh = useCallback(async () => {
    try {
      const data = await get("/orchestrator/interventions");
      const sorted = [...data].sort((a, b) => String(b.recueLe).localeCompare(String(a.recueLe)));
      const novel = sorted.filter((x) => !known.current.has(x.alerteId));
      sorted.forEach((x) => known.current.add(x.alerteId));
      setList(sorted);
      if (initial.current) {
        initial.current = false;
        setSelId((s) => s ?? sorted[0]?.alerteId ?? null);
      } else if (novel.length) {
        setFresh(novel[0].alerteId);
        setSelId(novel[0].alerteId);
      }
      setError("");
    } catch (e) {
      setError("Orchestrateur injoignable : " + e.message);
    }
  }, []);

  useEffect(() => {
    get("/rest/patients").then(setPats).catch(() => {});
    refresh();
    return listenAlerts((name) => {
      if (name === "hello") return;
      refresh();
      setTimeout(refresh, 1500); // au cas où l'événement précède la fin du traitement
    }, onLive);
  }, [refresh, onLive]);

  const trigger = async () => {
    setBusy(true);
    try { await post(`/orchestrator/simulate/${sim.patient}?type=${sim.type}`); await refresh(); }
    catch (e) { setError(e.message); }
    setBusy(false);
  };

  const sel = list.find((x) => x.alerteId === selId);
  const freshItem = list.find((x) => x.alerteId === fresh);

  return (
    <>
      {error && <div className="err">{error}</div>}
      {freshItem && (
        <div className="banner" role="alert">
          <span>Nouvelle alerte {freshItem.type} : {nom(freshItem.dossier) || `patient ${freshItem.patientId}`}, FC {freshItem.frequenceCardiaque}, SpO2 {freshItem.spo2} %</span>
          <button onClick={() => setFresh(null)}>Vu</button>
        </div>
      )}
      <div className="grid2">
        <div>
          <div className="panel">
            <h2>Alertes en direct</h2>
            {list.length === 0 && <p className="empty">Aucune alerte. Lancez le capteur ou simulez une alerte ci-dessous.</p>}
            <ul className="alist">
              {list.map((x) => (
                <li key={x.alerteId} className={x.severite === "CRITICAL" ? "crit" : ""}>
                  <button aria-current={x.alerteId === selId} onClick={() => setSelId(x.alerteId)}>
                    <span className="l1"><span>{x.type}</span><span className={`badge ${cls(x.statut)}`}>{x.statut?.replaceAll("_", " ").toLowerCase()}</span></span>
                    <span className="l2">{nom(x.dossier) || `Patient ${x.patientId}`} · {fmt(x.recueLe)}</span>
                  </button>
                </li>
              ))}
            </ul>
          </div>
          <div className="panel">
            <h2>Simuler une alerte</h2>
            <div className="row">
              <label className="f">Patient
                <select value={sim.patient} onChange={(e) => setSim({ ...sim, patient: e.target.value })}>
                  {pats.map((p) => <option key={p.id} value={p.id}>{p.prenom} {p.nom}</option>)}
                </select>
              </label>
              <label className="f">Type
                <select value={sim.type} onChange={(e) => setSim({ ...sim, type: e.target.value })}>
                  <option>TACHYCARDIE</option><option>HYPOXIE</option><option>CHUTE</option>
                </select>
              </label>
              <button className="btn" onClick={trigger} disabled={busy} style={{ alignSelf: "flex-end" }}>{busy ? "Traitement..." : "Déclencher"}</button>
            </div>
          </div>
        </div>
        <Fiche i={sel} />
      </div>
      <PatientsPanel />
    </>
  );
}

/* ============================================================ Portail patient */
function PatientPortal() {
  const [pats, setPats] = useState([]);
  const [pid, setPid] = useState("1");
  const [profil, setProfil] = useState(null);
  const [creneaux, setCreneaux] = useState([]);
  const [rdvs, setRdvs] = useState([]);
  const [ordos, setOrdos] = useState([]);
  const [motif, setMotif] = useState("");
  const [msg, setMsg] = useState(null);

  const flash = (text, bad) => { setMsg({ text, bad }); setTimeout(() => setMsg(null), 4000); };

  const load = useCallback(async () => {
    try {
      const [p, c, r, o] = await Promise.all([
        get(`/rest/patients/${pid}`),
        get("/rest/creneaux?disponible=true"),
        get(`/rest/rendezvous?patientId=${pid}`),
        get(`/rest/ordonnances?patientId=${pid}`),
      ]);
      setProfil(p); setCreneaux(c); setRdvs(r); setOrdos(o);
    } catch (e) { flash(e.message, true); }
  }, [pid]);

  useEffect(() => { get("/rest/patients").then(setPats).catch(() => {}); }, []);
  useEffect(() => { load(); }, [load]);

  const book = async (c) => {
    try { await post("/rest/rendezvous", { patientId: Number(pid), creneauId: c.id, motif: motif || "Consultation" }); flash("Rendez-vous confirmé."); setMotif(""); load(); }
    catch (e) { flash(e.message, true); }
  };
  const cancel = async (r) => {
    try { await del(`/rest/rendezvous/${r.id}`); flash("Rendez-vous annulé."); load(); }
    catch (e) { flash(e.message, true); }
  };
  const save = async (e) => {
    e.preventDefault();
    try { setProfil(await put(`/rest/patients/${pid}`, profil)); flash("Profil enregistré."); }
    catch (er) { flash(er.message, true); }
  };
  const field = (k, label) => (
    <label className="f">{label}
      <input value={profil?.[k] ?? ""} onChange={(e) => setProfil({ ...profil, [k]: e.target.value })} />
    </label>
  );
  const cren = (id) => creneaux.find((c) => c.id === id);

  return (
    <>
      <div className="panel row">
        <label className="f">Patient connecté
          <select value={pid} onChange={(e) => setPid(e.target.value)}>
            {pats.map((p) => <option key={p.id} value={p.id}>{p.prenom} {p.nom}</option>)}
          </select>
        </label>
        {msg && <span className={`badge ${msg.bad ? "bad" : "ok"}`} role="status">{msg.text}</span>}
      </div>
      <div className="grid2b">
        <div>
          <div className="panel">
            <h2>Prendre rendez-vous</h2>
            <label className="f">Motif de la consultation
              <input value={motif} onChange={(e) => setMotif(e.target.value)} placeholder="Contrôle, douleur, renouvellement..." />
            </label>
            {creneaux.length === 0 && <p className="empty">Aucun créneau disponible.</p>}
            <table style={{ marginTop: 10 }}><tbody>
              {creneaux.map((c) => (
                <tr key={c.id}>
                  <td>{fmt(c.debut)}</td><td>{c.medecin}<br /><span className="muted">{c.specialite}</span></td>
                  <td><button className="btn small" onClick={() => book(c)}>Réserver</button></td>
                </tr>
              ))}
            </tbody></table>
          </div>
          <div className="panel">
            <h2>Mes rendez-vous</h2>
            {rdvs.length === 0 && <p className="empty">Aucun rendez-vous pour ce patient.</p>}
            <table><tbody>
              {rdvs.map((r) => (
                <tr key={r.id}>
                  <td>n°{r.id}</td><td>{r.motif}{r.urgence && <> <span className="badge bad">urgence</span></>}</td>
                  <td><span className={`badge ${cls(r.statut)}`}>{r.statut}</span></td>
                  <td><button className="btn danger small" onClick={() => cancel(r)}>Annuler</button></td>
                </tr>
              ))}
            </tbody></table>
          </div>
        </div>
        <div>
          <div className="panel">
            <h2>Mon profil</h2>
            {profil && (
              <form onSubmit={save} style={{ display: "grid", gap: 10 }}>
                {field("prenom", "Prénom")}{field("nom", "Nom")}{field("email", "E-mail")}
                {field("telephone", "Téléphone")}{field("adresse", "Adresse")}
                <p className="muted" style={{ margin: 0 }}>N° CNAM : {profil.numCnam} (non modifiable)</p>
                <button className="btn" type="submit" style={{ justifySelf: "start" }}>Enregistrer</button>
              </form>
            )}
          </div>
          <div className="panel">
            <h2>Mes ordonnances</h2>
            {ordos.length === 0 && <p className="empty">Aucune ordonnance.</p>}
            {ordos.map((o) => (
              <div key={o.id} style={{ marginBottom: 10 }}>
                <b>{o.date}</b> · {o.medecin}
                <ul style={{ margin: "4px 0 0", paddingLeft: 20 }}>{o.medicaments.map((m) => <li key={m}>{m}</li>)}</ul>
              </div>
            ))}
          </div>
        </div>
      </div>
    </>
  );
}

/* ============================================================ Vue admin */
const CHECKS = [
  { name: "Service REST", protocole: "REST", path: "/rest/creneaux" },
  { name: "Service SOAP (CNAM)", protocole: "SOAP", path: "/soap/cnam.wsdl" },
  { name: "Service GraphQL", protocole: "GraphQL", path: "/graphql", body: { query: "{ __typename }" } },
  { name: "Orchestrateur (relais gRPC)", protocole: "REST", path: "/orchestrator/interventions" },
];

function Admin() {
  const [health, setHealth] = useState({});
  const [list, setList] = useState([]);

  const probe = useCallback(async () => {
    const out = {};
    await Promise.all(CHECKS.map(async (c) => {
      const t = performance.now();
      try {
        const r = await fetch(BASE + c.path, c.body
          ? { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(c.body) }
          : undefined);
        out[c.name] = { up: r.ok, ms: Math.round(performance.now() - t) };
      } catch { out[c.name] = { up: false, ms: 0 }; }
    }));
    setHealth(out);
    try { setList(await get("/orchestrator/interventions")); } catch { /* ignoré */ }
  }, []);

  useEffect(() => { probe(); const t = setInterval(probe, 10000); return () => clearInterval(t); }, [probe]);

  const total = list.length;
  const avg = total ? Math.round(list.reduce((s, x) => s + (x.dureeMs || 0), 0) / total) : 0;
  const regul = list.filter((x) => x.statut !== "PRISE_EN_CHARGE").length;
  const steps = {};
  list.forEach((x) => (x.etapes || []).forEach((e) => { steps[e.protocole] = (steps[e.protocole] || 0) + 1; }));
  const max = Math.max(1, ...Object.values(steps));

  return (
    <>
      <div className="stats">
        <div className="stat"><b>{total}</b>interventions</div>
        <div className="stat"><b>{avg} ms</b>durée moyenne</div>
        <div className="stat"><b>{regul}</b>à régulariser (droits)</div>
      </div>
      <div className="grid2b">
        <div className="panel">
          <h2>État des services (via la gateway)</h2>
          <table><tbody>
            {CHECKS.map((c) => {
              const h = health[c.name];
              return (
                <tr key={c.name}>
                  <td>{c.name}</td><td><span className="badge info">{c.protocole}</span></td>
                  <td>{h ? <span className={`badge ${h.up ? "ok" : "bad"}`}>{h.up ? `actif, ${h.ms} ms` : "hors service"}</span> : "..."}</td>
                </tr>
              );
            })}
            <tr><td>Télémétrie gRPC</td><td><span className="badge info">gRPC</span></td><td className="muted">interne, non exposé</td></tr>
          </tbody></table>
        </div>
        <div className="panel">
          <h2>Appels par protocole dans les workflows</h2>
          {Object.keys(steps).length === 0 && <p className="empty">Aucune donnée.</p>}
          {Object.entries(steps).map(([p, n]) => (
            <div key={p} style={{ marginBottom: 8 }}>
              <div className="row" style={{ justifyContent: "space-between" }}><span>{p}</span><span className="muted">{n}</span></div>
              <div className="bar" style={{ width: `${(n / max) * 100}%` }} />
            </div>
          ))}
        </div>
      </div>
      <div className="panel">
        <h2>Historique des interventions</h2>
        <div className="scroll">
          <table>
            <thead><tr><th>Date</th><th>Patient</th><th>Alerte</th><th>Statut</th><th>Étapes</th><th>Durée</th></tr></thead>
            <tbody>
              {[...list].sort((a, b) => String(b.recueLe).localeCompare(String(a.recueLe))).map((x) => (
                <tr key={x.alerteId}>
                  <td>{fmt(x.recueLe)}</td><td>{nom(x.dossier) || x.patientId}</td><td>{x.type}</td>
                  <td><span className={`badge ${cls(x.statut)}`}>{x.statut?.replaceAll("_", " ").toLowerCase()}</span></td>
                  <td>{(x.etapes || []).filter((e) => e.statut === "OK").length}/{(x.etapes || []).length} OK</td>
                  <td>{x.dureeMs} ms</td>
                </tr>
              ))}
            </tbody>
          </table>
          {total === 0 && <p className="empty">Aucune intervention enregistrée.</p>}
        </div>
      </div>
    </>
  );
}

/* ============================================================ Application */
const TABS = [["doctor", "Dashboard médecin"], ["patient", "Portail patient"], ["admin", "Administration"]];

export default function App() {
  const [tab, setTab] = useState("doctor");
  const [live, setLive] = useState(false);
  const onLive = useCallback((v) => setLive(v), []);
  return (
    <>
      <header className="top">
        <h1>Smart Healthcare</h1>
        <nav className="tabs" role="tablist">
          {TABS.map(([k, l]) => (
            <button key={k} role="tab" aria-selected={tab === k} onClick={() => setTab(k)}>{l}</button>
          ))}
        </nav>
        <span className="live"><span className={`dot ${live ? "on" : ""}`} />{live ? "Flux d'alertes connecté" : "Flux d'alertes déconnecté"}</span>
      </header>
      <main>
        {tab === "doctor" && <Doctor onLive={onLive} />}
        {tab === "patient" && <PatientPortal />}
        {tab === "admin" && <Admin />}
      </main>
    </>
  );
}
EOF

# ---------------------------------------------------------------- Docker
cat > web-client/nginx.conf << 'EOF'
server {
  listen 80;
  root /usr/share/nginx/html;
  index index.html;

  location / { try_files $uri /index.html; }

  # Tout le reste passe par l'API Gateway (le flux SSE n'est pas mis en tampon)
  location ~ ^/(rest|soap|graphql|graphiql|orchestrator)(/|$) {
    proxy_pass http://api-gateway:8080;
    proxy_http_version 1.1;
    proxy_set_header Connection "";
    proxy_set_header Host $host;
    proxy_buffering off;
    proxy_read_timeout 3600s;
  }
}
EOF

cat > web-client/Dockerfile << 'EOF'
FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM nginx:alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 80
EOF

printf "node_modules\ndist\n" > web-client/.dockerignore

echo ""
echo "Fichiers créés. Compilation de vérification (npm run build)..."
(cd web-client && npm run build)
echo ""
echo "OK : client web compilé."
echo "Lancer en développement : cd web-client && npm run dev   puis http://localhost:5173"
