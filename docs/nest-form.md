# Nest-check form (`/nests.html`)

Form for a round of nest checks along one river. Every check is saved in the nest's breeding attempt of
that year; if the nest has none yet, it is created. So no check and no nestling is left without an attempt.

## How it works

1. Open `/nests.html` and enter the team code (the same as for the ringing form; remembered on that device).
2. Pick the river (Obere Spöl, Untere Spöl, Rom, Ova dal Fuorn), the date and the observer.
   The nests are listed from the spring downstream, each with its last check and this year's attempts.
3. **Kontrolle** opens the form of a nest: state of the nest, activity, detail, eggs seen / collected,
   clutch, hatched (+ number of young), fledged (+ number), incubated, wet inside, remark.
4. **Brut**: brood 1 or 2. Preselected is the latest brood of that nest this year. Brood 2 = the pair's second
   clutch, also when it is in another nest. A new attempt copies male and female from the other brood of the
   same nest and year (same pair).
5. **Speichern** saves the check. The green box names the attempt it went to and whether it was created.
   A second check of the same nest on the same day asks first.
6. **+ Neues Nest**: code (river + year + position, e.g. `SP2648`), name, coordinates (GPS button), distance
   from the spring. The form lists the nearest known nests with their distances as a help.
   The transect is the nearest one within 300 m and must be on the chosen river; the distance from
   Punt dal Gall is derived from the river's existing nests.

## Database safeguards

| Rule | Where |
|---|---|
| Brood is 1 or 2; one attempt per nest, year and brood | `breeding_attempt` constraints |
| A nest check needs an attempt, and the attempt's year must be the year of the check | `trg_nest_observation_check_year`, `trg_breeding_attempt_check_year` |
| A nestling ringed at a nest gets `breeding_attempt_id_birth` filled from that nest's attempt in the ringing year (the attempt of the last check on or before the ringing date); without an attempt the bird is refused | `trg_individual_birth_attempt` |

These rules also hold for edits in the Supabase table editor and SQL editor.

## Parts

| Part | File |
|---|---|
| Page | `nests.html` |
| Server endpoint (lookups, nests of a river, save check, add nest) | `api/nests/index.js` |
| Database functions `log_nest_check`, `add_nest`, `nest_round` and the rules above | `supabase/migrations/20261207120000_nest_checks.sql` |

Uses the same Vercel environment variables as the ringing form (`SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`,
`RINGING_TEAM_CODE`).
