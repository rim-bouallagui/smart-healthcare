import { useCallback, useEffect, useRef, useState } from "react";
import { BASE, del, get, gql, listenAlerts, post, put } from "./api";
import { SoundToggle, VitalsChart, alarm } from "./extras";
import "./enhance.css";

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

      <VitalsChart constantes={d?.constantes} fc={i.frequenceCardiaque} spo2={i.spo2} />

      <h3>Déroulement du workflow</h3>
      <ol className="steps">
        {(i.etapes || []).map((e, k) => (
          <li key={k}>
            <span className={`proto p-${e.protocole}`}>{e.protocole}</span>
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
        alarm(novel[0].severite);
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
        <div className="banner blink" role="alert">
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
        <SoundToggle />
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
