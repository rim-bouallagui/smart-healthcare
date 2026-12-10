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
