# Changelog

Every change to the app or the database, newest first. Schema changes link to their file in
`supabase/migrations/`; one-off data changes (imports, backfills, corrections) are described here,
because they are not migrations.

## 2026-12-07

- **Nest-check form** `nests.html` + `api/nests`: a round of nest checks along one river, nests in
  downstream order, new nests on the spot. Each check lands in the nest's attempt of that year (created
  when missing). See [docs/nest-form.md](docs/nest-form.md).
- **Schema:** one breeding attempt per nest, year and brood (brood 1 or 2); nest checks need an attempt of
  their own year; nestlings ringed at a nest get their birth attempt automatically (refused without one);
  functions `log_nest_check`, `add_nest`, `nest_round`; identity sequence of `breeding_attempt` moved past
  id 124. [migration](supabase/migrations/20261207120000_nest_checks.sql)
- **Ringing form:** new field "Beringt als" (nestling / adult / unknown), needed when the bird was ringed at
  a nest; nestlings need the nest.
- **Data:** `breeding_attempt` 121 (US2529, brood 2) display name "2026 - FelsbrockenEcke - 1" → "… - 2".
- **Ringing form:** sexing hint under the measurements: mean wing length and weight of full-grown males
  and females already in the database (recomputed on every load), and which sex an entered wing length
  lies closer to. Only a hint; the sexes overlap.
- **Schema:** `ref.sex_methods` (breeding_cues / biometrics / genetic / unknown) and
  `individual.sex_method_id`. [migration](supabase/migrations/20261207080000_sex_methods.sql)
- **Data:** bird measurements stored as 0 set to empty in `individual` (19 birds, 1001–1003, 1014–1017,
  1019–1020, 1023–1032); backup `backup_20261021.individual_measures_before_null_20261207`.
- **Data:** deleted nest SP2519put (`site` 2035) with its empty breeding attempts 70, 71 and nest check 68;
  backups `backup_20261021.*_2035_deleted_20261207`.

## 2026-10-22

- **Ringing form:** prominent green result after saving, "already saved" message instead of saving twice,
  and a "Neue Seite erfassen" button.
- **Schema:** the server (service_role) may read the lookup tables the ringing form needs
  (`ref.rings`, `persons`, `age_categories`, `sex_categories`, `sample_types`).
  [migration](supabase/migrations/20261022090359_grant_service_role_select_ringing_lookups.sql)
- **Ringing form:** the team code check ignores spaces or line breaks around the code.
- **Ringing form** `ringing.html` + `api/ringing` for entering newly ringed birds (up to three per page),
  protected by the shared team code `RINGING_TEAM_CODE`. See [docs/ringing-form.md](docs/ringing-form.md).
- **Schema:** `public.ring_bird(jsonb)` saves a bird plus its optional ringing observation and blood sample
  in one transaction; callable by the server only.
  [migration](supabase/migrations/20261022063059_ring_bird_function.sql)
- **Schema:** disabled the triggers `trg_individual_ringing_observation` and `trg_individual_blood_sample`;
  the form decides now. [migration](supabase/migrations/20261022062942_disable_individual_auto_triggers.sql)
- **Schema:** `individual.blood_sample` tick box and trigger creating the blood sample.
  [migration](supabase/migrations/20261022060716_individual_blood_sample_flag.sql)
- **Data:** ticked `individual.blood_sample` for the 61 birds that have a blood sample.
- **Docs:** exported all applied migrations to `supabase/migrations/`, added data dictionary,
  field-book conventions and this changelog.

## 2026-10-21

- **Data:** added one blood sample (`sample`, type 100, ids 26068–26128) for each of the 61 ringed birds,
  using the ringing date, place and ringer. Birds without coordinates use the transect midpoint
  (noted in `remark`); S228.040 has no collection date (placeholder ringing date 2000-01-01).
- **Schema:** `sample.type` → `ref.sample_types`, new `sample.individual_id` → `individual`.
  [migration](supabase/migrations/20261021214500_sample_type_fk_and_individual.sql)
- **Schema:** `ind_observation.ageclass_id`, `ind_observation.eyecolor_id`.
  [migration](supabase/migrations/20261021203348_ind_observation_ageclass_eyecolor.sql)
- **Data:** backfilled the ringing observation (action `ringing`) for 56 birds that had none on their
  ringing date (`ind_observation` ids 1748–1803).
- **Data (field book 17.10 / 20.10):** S228.069 sex set to M (uncertain, see remark);
  S228.070 age set to adult.
- **Schema:** trigger creating the ringing observation for new birds.
  [migration](supabase/migrations/20261021171732_individual_ringing_observation_trigger.sql)
- Earlier migrations of 2026-10-20/21 (RLS, location model, constraints, `ringed_as`): see `supabase/migrations/`.
