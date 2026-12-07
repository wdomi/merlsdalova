import { createClient } from "@supabase/supabase-js";
import { hasValidCode } from "../_team-code.js";

const supabase = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_ROLE_KEY
);

// Rivers offered on the nest-check page, in this order
const RIVERS = ["SP", "US", "RO", "OF"];

// Fields of a nest check, by type. Everything else in the request is ignored.
const CHECK_FIELDS = {
  number: ["nest_id", "brood", "observer", "architecture", "activity", "detail", "nr_observed_eggs",
           "eggs_collected", "clutch", "hatched", "hatched_nr", "fledged", "fledged_nr"],
  boolean: ["eggs_incubated", "wet_inside_bool", "allow_same_day"],
  text: ["date", "observers_additional", "remark"]
};
const NEST_FIELDS = {
  number: ["latitude", "longitude", "distance_from_spring_m"],
  boolean: [],
  text: ["river", "site_code", "name", "date_first", "remark"]
};

// Empty -> null; numbers accept a decimal comma; booleans accept true/false or "true"/"false".
// A value that is given but not readable is an error, never silently dropped.
function clean(body, fields) {
  const out = {}, errors = [];
  const empty = v => v === undefined || v === null || String(v).trim() === "";
  for (const f of fields.text) out[f] = empty(body[f]) ? null : String(body[f]).trim();
  for (const f of fields.number) {
    if (empty(body[f])) { out[f] = null; continue; }
    const n = Number(String(body[f]).replace(",", "."));
    if (Number.isFinite(n)) out[f] = n; else errors.push(`${f}: "${body[f]}" ist keine Zahl.`);
  }
  for (const f of fields.boolean) {
    const v = body[f];
    if (empty(v)) out[f] = null;
    else if (v === true || v === "true") out[f] = true;
    else if (v === false || v === "false") out[f] = false;
    else errors.push(`${f}: "${v}" ist nicht ja/nein.`);
  }
  return { value: out, errors };
}

async function loadLookups() {
  const ref = supabase.schema("ref");
  const queries = {
    rivers: ref.from("rivers").select("id, code, name").in("code", RIVERS),
    activities: ref.from("nest_activities").select("id, code, remark").order("id"),
    architectures: ref.from("nest_architectures").select("id, code, remark").order("id"),
    details: ref.from("nest_details").select("id, code, remark").order("id"),
    outcomes: ref.from("outcomes").select("id, code, remark").order("id"),
    persons: ref.from("persons").select("id, name, surname").order("name")
  };
  const out = {};
  for (const [key, q] of Object.entries(queries)) {
    const { data, error } = await q;
    if (error) throw new Error(`${key}: ${error.message}`);
    out[key] = data;
  }
  out.rivers.sort((a, b) => RIVERS.indexOf(a.code) - RIVERS.indexOf(b.code));
  return out;
}

async function rpc(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw Object.assign(new Error(error.message), { status: 400 });
  return data;
}

export default async function handler(req, res) {
  if (!hasValidCode(req)) {
    return res.status(401).json({ error: "Teamcode fehlt oder ist falsch." });
  }

  try {
    if (req.method === "GET") {
      // ?river=SP&year=2026 -> nests of that river; no river -> lookups
      const { river, year } = req.query || {};
      if (!river) return res.status(200).json(await loadLookups());
      if (!RIVERS.includes(river)) return res.status(400).json({ error: `Unbekannter Fluss: ${river}` });
      const y = Number(year);
      if (!Number.isInteger(y)) return res.status(400).json({ error: "Jahr fehlt." });
      return res.status(200).json({ nests: await rpc("nest_round", { p_river: river, p_year: y }) });
    }

    if (req.method !== "POST") return res.status(405).json({ error: "Method not allowed" });

    const body = req.body || {};
    if (body.mode === "save_check") {
      const { value, errors } = clean(body.check || {}, CHECK_FIELDS);
      if (!value.nest_id) errors.push("Nest fehlt.");
      if (!value.date) errors.push("Datum fehlt.");
      if (errors.length) return res.status(400).json({ error: errors.join(" ") });
      return res.status(200).json(await rpc("log_nest_check", { p: value }));
    }

    if (body.mode === "add_nest") {
      const { value, errors } = clean(body.nest || {}, NEST_FIELDS);
      if (!RIVERS.includes(value.river)) errors.push("Fluss fehlt.");
      if (!value.site_code) errors.push("Nest-Code fehlt.");
      if (value.latitude === null || value.longitude === null) errors.push("Koordinaten fehlen.");
      if (value.distance_from_spring_m === null) errors.push("Distanz ab Quelle fehlt.");
      if (errors.length) return res.status(400).json({ error: errors.join(" ") });
      return res.status(200).json(await rpc("add_nest", { p: value }));
    }

    return res.status(400).json({ error: `Unknown mode: ${body.mode}` });
  } catch (err) {
    if (err.status === 400) return res.status(400).json({ error: err.message });
    console.error("nests API failed:", err);
    return res.status(500).json({ error: err.message || String(err) });
  }
}
