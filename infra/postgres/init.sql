-- ─────────────────────────────────────────────
--  Sira — Postgres Initialisation
--  Runs once on first container start (dev)
--  In production, run migrations instead
-- ─────────────────────────────────────────────

-- Extensions
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;    -- fuzzy text search on names/emails

-- ── Organisations ─────────────────────────────
CREATE TABLE IF NOT EXISTS orgs (
  id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  name        TEXT        NOT NULL,
  slug        TEXT        UNIQUE NOT NULL,
  plan        TEXT        NOT NULL DEFAULT 'starter',   -- starter | growth | scale
  settings    JSONB       NOT NULL DEFAULT '{}',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── Contacts ──────────────────────────────────
CREATE TABLE IF NOT EXISTS contacts (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id       UUID        NOT NULL REFERENCES orgs(id) ON DELETE CASCADE,
  phone        TEXT,
  email        TEXT,
  name         TEXT,
  channel      TEXT        NOT NULL DEFAULT 'whatsapp',  -- whatsapp | instagram | email
  stage        TEXT        NOT NULL DEFAULT 'lead',       -- lead | engaged | qualified | negotiation | closed | retention
  objective    TEXT        NOT NULL DEFAULT 'educate',    -- make_sale | close_deal | schedule_meeting | educate
  preferences  JSONB       NOT NULL DEFAULT '{}',         -- budget, location, property_type, etc.
  metadata     JSONB       NOT NULL DEFAULT '{}',         -- channel-specific ids
  last_seen_at TIMESTAMPTZ,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (org_id, phone),
  UNIQUE (org_id, email),
  CONSTRAINT stage_values CHECK (
    stage IN ('lead','engaged','qualified','negotiation','closed','retention')
  )
);

-- ── Messages ──────────────────────────────────
CREATE TABLE IF NOT EXISTS messages (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  contact_id   UUID        NOT NULL REFERENCES contacts(id) ON DELETE CASCADE,
  org_id       UUID        NOT NULL REFERENCES orgs(id) ON DELETE CASCADE,
  role         TEXT        NOT NULL,   -- user | assistant
  content      TEXT        NOT NULL,
  channel      TEXT,
  media_url    TEXT,
  media_type   TEXT,                   -- audio | image | document
  metadata     JSONB       NOT NULL DEFAULT '{}',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT role_values CHECK (role IN ('user','assistant','system'))
);

-- ── Deals ─────────────────────────────────────
CREATE TABLE IF NOT EXISTS deals (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  contact_id   UUID        NOT NULL REFERENCES contacts(id),
  org_id       UUID        NOT NULL REFERENCES orgs(id) ON DELETE CASCADE,
  title        TEXT,
  value        NUMERIC(14,2),
  currency     TEXT        NOT NULL DEFAULT 'NGN',
  status       TEXT        NOT NULL DEFAULT 'open',   -- open | won | lost
  listing_id   TEXT,
  notes        TEXT,
  closed_at    TIMESTAMPTZ,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT status_values CHECK (status IN ('open','won','lost'))
);

-- ── Broadcast campaigns ───────────────────────
CREATE TABLE IF NOT EXISTS campaigns (
  id             UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id         UUID        NOT NULL REFERENCES orgs(id) ON DELETE CASCADE,
  name           TEXT        NOT NULL,
  segment_rules  JSONB       NOT NULL DEFAULT '{}',  -- filters to select contacts
  message_tpl    TEXT        NOT NULL,               -- handlebars template
  channel        TEXT        NOT NULL DEFAULT 'whatsapp',
  status         TEXT        NOT NULL DEFAULT 'draft',  -- draft | scheduled | running | done
  scheduled_at   TIMESTAMPTZ,
  sent_count     INT         NOT NULL DEFAULT 0,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── NPS / feedback ────────────────────────────
CREATE TABLE IF NOT EXISTS feedback (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  contact_id   UUID        NOT NULL REFERENCES contacts(id),
  org_id       UUID        NOT NULL REFERENCES orgs(id) ON DELETE CASCADE,
  deal_id      UUID        REFERENCES deals(id),
  score        SMALLINT    CHECK (score BETWEEN 0 AND 10),
  comment      TEXT,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── Knowledge embeddings ──────────────────────
CREATE TABLE IF NOT EXISTS embeddings (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id       UUID        NOT NULL REFERENCES orgs(id) ON DELETE CASCADE,
  doc_type     TEXT        NOT NULL,   -- listing | faq | product | policy
  doc_id       TEXT,
  content      TEXT        NOT NULL,
  embedding    vector(3072),           -- OpenAI text-embedding-3-large
  metadata     JSONB       NOT NULL DEFAULT '{}',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── Human handoff queue ───────────────────────
CREATE TABLE IF NOT EXISTS handoffs (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  contact_id   UUID        NOT NULL REFERENCES contacts(id),
  org_id       UUID        NOT NULL REFERENCES orgs(id) ON DELETE CASCADE,
  reason       TEXT,
  context      JSONB       NOT NULL DEFAULT '{}',   -- last N messages + summary
  status       TEXT        NOT NULL DEFAULT 'pending',  -- pending | claimed | resolved
  claimed_by   TEXT,
  resolved_at  TIMESTAMPTZ,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ─────────────────────────────────────────────
--  Indexes
-- ─────────────────────────────────────────────

-- Contacts
CREATE INDEX IF NOT EXISTS idx_contacts_org        ON contacts(org_id);
CREATE INDEX IF NOT EXISTS idx_contacts_stage      ON contacts(stage);
CREATE INDEX IF NOT EXISTS idx_contacts_channel    ON contacts(channel);
CREATE INDEX IF NOT EXISTS idx_contacts_last_seen  ON contacts(last_seen_at);
CREATE INDEX IF NOT EXISTS idx_contacts_phone_trgm ON contacts USING gin(phone gin_trgm_ops);
CREATE INDEX IF NOT EXISTS idx_contacts_name_trgm  ON contacts USING gin(name  gin_trgm_ops);

-- Messages
CREATE INDEX IF NOT EXISTS idx_messages_contact    ON messages(contact_id);
CREATE INDEX IF NOT EXISTS idx_messages_org        ON messages(org_id);
CREATE INDEX IF NOT EXISTS idx_messages_created    ON messages(created_at DESC);

-- Deals
CREATE INDEX IF NOT EXISTS idx_deals_org           ON deals(org_id);
CREATE INDEX IF NOT EXISTS idx_deals_contact       ON deals(contact_id);
CREATE INDEX IF NOT EXISTS idx_deals_status        ON deals(status);

-- Embeddings — HNSW for fast cosine similarity search
CREATE INDEX IF NOT EXISTS idx_embeddings_org      ON embeddings(org_id);
CREATE INDEX IF NOT EXISTS idx_embeddings_hnsw     ON embeddings
  USING hnsw (embedding vector_cosine_ops)
  WITH (m = 16, ef_construction = 64);

-- Handoffs
CREATE INDEX IF NOT EXISTS idx_handoffs_org        ON handoffs(org_id);
CREATE INDEX IF NOT EXISTS idx_handoffs_status     ON handoffs(status);

-- Campaigns
CREATE INDEX IF NOT EXISTS idx_campaigns_org       ON campaigns(org_id);
CREATE INDEX IF NOT EXISTS idx_campaigns_status    ON campaigns(status);

-- ─────────────────────────────────────────────
--  updated_at trigger
-- ─────────────────────────────────────────────
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_orgs_updated_at
  BEFORE UPDATE ON orgs
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_contacts_updated_at
  BEFORE UPDATE ON contacts
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_deals_updated_at
  BEFORE UPDATE ON deals
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ─────────────────────────────────────────────
--  Seed: dev org for local testing
-- ─────────────────────────────────────────────
INSERT INTO orgs (name, slug, plan) VALUES
  ('Acme Realty Lagos', 'acme-realty-lagos', 'growth')
ON CONFLICT (slug) DO NOTHING;