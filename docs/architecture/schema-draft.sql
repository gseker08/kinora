-- Kinora şema taslağı (Bölüm 2). Tasarım belgesidir; EF Core migration'ları
-- yazıldığında geçerli kaynak onlar olur. PostgreSQL 16 ve üzeri.
-- ASP.NET Core Identity ve OpenIddict tablolarını kütüphaneler oluşturur;
-- burada yalnızca users gösterilir. Kimlikler uygulamada UUIDv7 üretilir.

create table users (
  id uuid primary key,
  email text not null,
  normalized_email text not null unique,
  display_name text not null,
  country_code char(2),
  adult_confirmed_at timestamptz not null,       -- doğum tarihi saklanmaz
  status text not null default 'active' check (status in ('active','deleting')),
  created_at timestamptz not null default now()
);

create table user_settings (
  user_id uuid primary key references users on delete cascade,
  language text not null default 'en',
  theme text not null default 'system' check (theme in ('system','light','dark')),
  privacy jsonb not null default '{}'
);

-- AĞAÇLAR ------------------------------------------------------------------
create table family_trees (
  id uuid primary key,
  owner_id uuid not null references users on delete cascade,
  name text not null,
  self_person_id uuid,
  revision bigint not null default 0,            -- her değişiklikte artar
  created_at timestamptz not null default now()
);
create index on family_trees (owner_id);

create table places (
  id uuid primary key,
  tree_id uuid not null references family_trees on delete cascade,
  original_name text not null,
  normalized_name text not null,
  modern_name text,
  country_code char(2),
  unique (tree_id, id)
);

create table persons (
  id uuid primary key,
  tree_id uuid not null references family_trees on delete cascade,
  living_status text not null default 'unknown'
    check (living_status in ('living','deceased','unknown')),
  gender text,
  notes text,
  is_placeholder boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (tree_id, id)
);

alter table family_trees add constraint fk_self_person
  foreign key (id, self_person_id) references persons (tree_id, id)
  on delete set null (self_person_id) deferrable initially deferred;

create table person_names (
  id uuid primary key,
  person_id uuid not null references persons on delete cascade,
  kind text not null check (kind in ('primary','maiden','married','nickname','patronymic','alternative')),
  given text, middle text, surname text,         -- soyadı zorunlu değil
  normalized_given text, normalized_surname text,
  script text,
  check (num_nonnulls(given, surname) >= 1)
);
create unique index one_primary_name on person_names (person_id) where kind = 'primary';
create index on person_names (person_id);

create table person_events (
  id uuid primary key,
  tree_id uuid not null,
  person_id uuid not null,
  kind text not null check (kind in ('birth','death','burial','residence','migration','other')),
  date_precision text not null default 'unknown'
    check (date_precision in ('exact','month','year','approximate','before','after','range','unknown')),
  date_from date, date_to date,                  -- hesap için Gregoryen aralık
  date_original text,
  calendar text not null default 'gregorian'
    check (calendar in ('gregorian','julian','hijri','rumi')),
  place_id uuid,
  foreign key (tree_id, person_id) references persons (tree_id, id) on delete cascade,
  foreign key (tree_id, place_id) references places (tree_id, id) on delete set null (place_id),
  unique (tree_id, id),
  check (date_from is null or date_to is null or date_from <= date_to)
);
create index on person_events (person_id);

create table parent_child_links (
  id uuid primary key,
  tree_id uuid not null,
  parent_id uuid not null,
  child_id uuid not null,
  kind text not null check (kind in ('biological','adoptive','step','foster','unknown')),
  foreign key (tree_id, parent_id) references persons (tree_id, id) on delete cascade,
  foreign key (tree_id, child_id)  references persons (tree_id, id) on delete cascade,
  unique (tree_id, id),
  unique (parent_id, child_id, kind),
  check (parent_id <> child_id)
);
create index on parent_child_links (child_id);

create table partnerships (
  id uuid primary key,
  tree_id uuid not null,
  person_a_id uuid not null,
  person_b_id uuid not null,
  kind text not null check (kind in ('marriage','partnership','unknown')),
  start_year int, end_year int,
  foreign key (tree_id, person_a_id) references persons (tree_id, id) on delete cascade,
  foreign key (tree_id, person_b_id) references persons (tree_id, id) on delete cascade,
  unique (tree_id, id),
  check (person_a_id < person_b_id)              -- aynı çift iki yönde yazılamaz
);
create index on partnerships (person_a_id);
create index on partnerships (person_b_id);

-- KANIT --------------------------------------------------------------------
create table sources (
  id uuid primary key,
  tree_id uuid not null references family_trees on delete cascade,
  title text not null,
  kind text not null check (kind in ('primary_record','secondary','user_statement')),
  original_source_key text,                      -- aynı aslın kopyaları tek kaynak sayılır
  record_date text, repository text, url text, notes text,
  created_at timestamptz not null default now(),
  unique (tree_id, id)
);

create table citations (
  id uuid primary key,
  tree_id uuid not null,
  source_id uuid not null,
  person_id uuid, event_id uuid, parent_child_link_id uuid, partnership_id uuid,
  detail text,
  is_conflicting boolean not null default false,
  foreign key (tree_id, source_id) references sources (tree_id, id) on delete cascade,
  foreign key (tree_id, person_id) references persons (tree_id, id) on delete cascade,
  foreign key (tree_id, event_id) references person_events (tree_id, id) on delete cascade,
  foreign key (tree_id, parent_child_link_id) references parent_child_links (tree_id, id) on delete cascade,
  foreign key (tree_id, partnership_id) references partnerships (tree_id, id) on delete cascade,
  check (num_nonnulls(person_id, event_id, parent_child_link_id, partnership_id) = 1)
);
create index on citations (source_id);
create index on citations (parent_child_link_id);

create table documents (
  id uuid primary key,
  tree_id uuid not null,
  source_id uuid not null,
  storage_key text not null unique,
  content_type text not null check (content_type in ('image/jpeg','image/png','application/pdf')),
  size_bytes bigint not null check (size_bytes between 1 and 20971520),
  sha256 bytea not null,
  scan_status text not null default 'pending' check (scan_status in ('pending','clean','rejected')),
  created_at timestamptz not null default now(),
  foreign key (tree_id, source_id) references sources (tree_id, id) on delete cascade
);

-- BAĞLANTILAR VE RIZA -------------------------------------------------------
create table connections (
  id uuid primary key,
  status text not null default 'active' check (status in ('active','revoked')),
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  purge_after timestamptz,
  check ((status = 'revoked') = (revoked_at is not null and purge_after is not null))
);
create index on connections (purge_after) where status = 'revoked';

create table invitations (
  id uuid primary key,
  inviter_id uuid not null references users on delete cascade,
  token_hash bytea not null unique,              -- token'ın kendisi saklanmaz
  status text not null default 'pending'
    check (status in ('pending','accepted','declined','cancelled')),
  expires_at timestamptz not null,
  connection_id uuid unique references connections on delete set null,
  created_at timestamptz not null default now()
);

create table connection_participants (
  id uuid primary key,
  connection_id uuid not null references connections on delete cascade,
  slot smallint not null check (slot in (1, 2)),
  user_id uuid references users on delete set null,
  unique (connection_id, slot),
  unique (connection_id, user_id),
  unique (connection_id, id)
);
create index on connection_participants (user_id);

create table consent_records (
  id uuid primary key,
  participant_id uuid not null references connection_participants on delete cascade,
  tree_id uuid references family_trees on delete set null,
  text_version text not null,
  language text not null,
  scope jsonb not null,                          -- aile verisi içermez
  granted_at timestamptz not null default now(),
  revoked_at timestamptz
);
create unique index one_active_consent on consent_records (participant_id) where revoked_at is null;

create table consent_exclusions (
  consent_id uuid not null references consent_records on delete cascade,
  parent_child_link_id uuid not null references parent_child_links on delete cascade,
  primary key (consent_id, parent_child_link_id)
);

-- ANALİZ -------------------------------------------------------------------
create table analysis_jobs (
  id uuid primary key,
  connection_id uuid not null references connections on delete cascade,
  status text not null default 'queued'
    check (status in ('queued','running','awaiting_review','completed','failed','cancelled')),
  phase text not null default 'matching' check (phase in ('matching','finalizing')),
  attempts int not null default 0,
  lease_until timestamptz,
  review_expires_at timestamptz,
  engine_version text not null,
  config_version text not null,
  error_code text,
  created_at timestamptz not null default now(),
  finished_at timestamptz
);
create unique index one_open_job on analysis_jobs (connection_id)
  where status in ('queued','running','awaiting_review');
create index job_queue on analysis_jobs (created_at) where status in ('queued','running');

create table tree_snapshots (
  id uuid primary key,
  job_id uuid not null references analysis_jobs on delete cascade,
  participant_id uuid not null references connection_participants on delete cascade,
  consent_id uuid not null references consent_records on delete cascade,
  tree_revision bigint not null,
  content jsonb not null,
  content_hash bytea not null,
  unique (job_id, participant_id)
);

create table person_matches (
  id uuid primary key,
  job_id uuid not null references analysis_jobs on delete cascade,
  person_key_1 uuid not null,                    -- snapshot içindeki anahtar, FK değil
  person_key_2 uuid not null,
  similarity smallint not null check (similarity between 0 and 100),
  coverage smallint not null check (coverage between 0 and 100),
  signals jsonb not null,
  unique (job_id, person_key_1, person_key_2)
);

create table match_confirmations (
  match_id uuid not null references person_matches on delete cascade,
  participant_id uuid not null references connection_participants on delete cascade,
  decision text not null check (decision in ('confirmed','rejected')),
  decided_at timestamptz not null default now(),
  primary key (match_id, participant_id)
);

create table match_results (
  id uuid primary key,
  job_id uuid not null unique references analysis_jobs on delete cascade,
  outcome text not null
    check (outcome in ('connected','no_documented_connection','not_enough_information')),
  outdated_at timestamptz,
  created_at timestamptz not null default now()
);

create table match_paths (
  id uuid primary key,
  result_id uuid not null references match_results on delete cascade,
  rank int not null,
  generations_1 smallint not null check (generations_1 between 0 and 12),
  generations_2 smallint not null check (generations_2 between 0 and 12),
  ancestor_match_id uuid not null references person_matches on delete cascade,
  partner_match_id uuid references person_matches on delete cascade,
  fullness text not null check (fullness in ('full','half','unknown','not_applicable')),
  path_class text not null check (path_class in ('biological','adoptive','step','foster','includes_unknown')),
  evidence_level text not null check (evidence_level in ('strong','moderate','weak')),
  unique (result_id, rank)
);

create table match_path_links (
  path_id uuid not null references match_paths on delete cascade,
  slot smallint not null check (slot in (1, 2)),
  ordinal smallint not null,
  child_key uuid not null,
  parent_key uuid not null,
  kind text not null check (kind in ('biological','adoptive','step','foster','unknown')),
  evidence_level text not null check (evidence_level in ('strong','moderate','weak')),
  primary key (path_id, slot, ordinal)
);

-- SİSTEM -------------------------------------------------------------------
create table notifications (
  id uuid primary key,
  user_id uuid not null references users on delete cascade,
  kind text not null,
  resource_id uuid,                              -- metinde kişi adı saklanmaz
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index on notifications (user_id, created_at desc);

create table audit_logs (
  id uuid primary key,
  user_id uuid references users on delete set null,
  action text not null,
  resource_type text,
  resource_id uuid,
  created_at timestamptz not null default now()
);
create index on audit_logs (created_at);

create table export_jobs (
  id uuid primary key,
  user_id uuid not null references users on delete cascade,
  status text not null default 'queued' check (status in ('queued','running','completed','failed')),
  storage_key text,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);

create table deletion_requests (
  id uuid primary key,
  user_id uuid unique,                           -- FK değil: silme bittikten sonra da kalır
  requested_at timestamptz not null default now(),
  purge_after timestamptz not null,
  completed_at timestamptz
);

create table idempotency_keys (
  user_id uuid not null references users on delete cascade,
  key text not null,
  request_hash bytea not null,
  response_status int,
  response_body jsonb,
  expires_at timestamptz not null,
  primary key (user_id, key)
);

create table outbox_messages (
  id uuid primary key,
  kind text not null,
  payload jsonb not null,
  attempts int not null default 0,
  sent_at timestamptz,
  created_at timestamptz not null default now()
);
create index on outbox_messages (created_at) where sent_at is null;
