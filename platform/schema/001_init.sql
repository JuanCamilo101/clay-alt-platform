-- ─────────────────────────────────────────────────────────────
-- Clay Alt Platform — schema v1
-- Apply via: Supabase Dashboard → SQL Editor → paste + Run
-- Idempotent: safe to re-run. Clean-slates the old energy schema.
-- ─────────────────────────────────────────────────────────────

-- Clean slate from the previous energy-connector schema.
-- (Comment these out if preserving prior data.)
DROP TABLE IF EXISTS agreements CASCADE;
DROP TABLE IF EXISTS matches    CASCADE;
DROP TABLE IF EXISTS signals    CASCADE;
DROP TABLE IF EXISTS leads      CASCADE;
DROP TABLE IF EXISTS campaigns  CASCADE;

DROP TYPE IF EXISTS fee_model       CASCADE;
DROP TYPE IF EXISTS match_status    CASCADE;
DROP TYPE IF EXISTS signal_type     CASCADE;
DROP TYPE IF EXISTS pipeline_stage  CASCADE;
DROP TYPE IF EXISTS product_type    CASCADE;
DROP TYPE IF EXISTS lead_side       CASCADE;
DROP TYPE IF EXISTS lead_status     CASCADE;

-- ENUMS ────────────────────────────────────────────────────────

CREATE TYPE lead_status AS ENUM (
  'scraped',
  'enriched',
  'copy_ready',
  'queued',
  'sent',
  'replied',
  'dead'
);

-- TABLES ───────────────────────────────────────────────────────

CREATE TABLE campaigns (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name        text NOT NULL UNIQUE,
  config      jsonb NOT NULL,
  active      boolean NOT NULL DEFAULT true,
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE leads (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_id     uuid NOT NULL REFERENCES campaigns(id) ON DELETE CASCADE,
  domain          text NOT NULL,
  company         text,
  first_name      text,
  last_name       text,
  title           text,
  email           text,
  email_verified  boolean NOT NULL DEFAULT false,
  linkedin_url    text,
  status          lead_status NOT NULL DEFAULT 'scraped',
  enrichment      jsonb NOT NULL DEFAULT '{}'::jsonb,
  provider_raw    jsonb NOT NULL DEFAULT '{}'::jsonb,
  copy_body       text,
  copy_subject    text,
  instantly_id    text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (campaign_id, domain, email)
);

CREATE INDEX idx_leads_status ON leads (campaign_id, status);
CREATE INDEX idx_leads_domain ON leads (domain);

-- AUTO-UPDATE updated_at ───────────────────────────────────────

CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_leads_updated_at
  BEFORE UPDATE ON leads
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ROW-LEVEL SECURITY ───────────────────────────────────────────
-- Deny-all by default. All access via the secret key bypasses RLS.
-- Add explicit policies when a browser UI is introduced.

ALTER TABLE campaigns ENABLE ROW LEVEL SECURITY;
ALTER TABLE leads     ENABLE ROW LEVEL SECURITY;
