-- Applied 2026-12-07 by Dorea in the SQL Editor (part of fix_20261207.sql), not via the migrations API.
-- How the sex of a bird was determined.
create table ref.sex_methods (
  id bigint primary key,
  code text not null unique,
  reliability text not null,
  remark text
);
insert into ref.sex_methods (id, code, reliability, remark) values
  (1, 'breeding_cues', 'probable',
      'Breeding season: female by brood patch; male = partner caught in the same territory as a brooding female'),
  (2, 'biometrics',    'uncertain',
      'Outside breeding season: by wing length and/or weight; overlap between the sexes, most error-prone'),
  (3, 'genetic',       'certain',
      'Molecular sexing from blood or feather (e.g. CHD gene PCR)'),
  (4, 'unknown',       'unknown',
      'Sex recorded but method not known');
alter table ref.sex_methods enable row level security;
grant select on ref.sex_methods to service_role;

alter table public.individual add column sex_method_id bigint references ref.sex_methods (id);
comment on column public.individual.sex_method_id is 'How sex_id was determined (ref.sex_methods)';
