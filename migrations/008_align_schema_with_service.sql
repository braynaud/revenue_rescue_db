-- Aligns the schema with what revenue_rescue_service reads and writes.
-- Written to be safe on a database that has already drifted (IF NOT EXISTS),
-- and all-or-nothing: any error rolls the whole migration back.
BEGIN;

-- clients: columns used by onboarding and AI template generation
ALTER TABLE clients ADD COLUMN IF NOT EXISTS name TEXT;
ALTER TABLE clients ADD COLUMN IF NOT EXISTS stripe_status TEXT DEFAULT 'not_connected';
ALTER TABLE clients ADD COLUMN IF NOT EXISTS onboarding_completed BOOLEAN DEFAULT false;

-- users_clients: maps a Supabase auth user to a client
CREATE TABLE IF NOT EXISTS users_clients (
  user_id UUID NOT NULL,
  client_id UUID NOT NULL REFERENCES clients(id),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  PRIMARY KEY (user_id, client_id)
);

-- templates: one per client (the service upserts ON CONFLICT (client_id))
ALTER TABLE templates ADD COLUMN IF NOT EXISTS ai_generated BOOLEAN DEFAULT false;
CREATE UNIQUE INDEX IF NOT EXISTS templates_client_id_unique_idx ON templates(client_id);

-- events: activity feed and dashboard. id is the Stripe event id, amount is in minor units
CREATE TABLE IF NOT EXISTS events (
  id TEXT PRIMARY KEY,
  client_id UUID REFERENCES clients(id),
  event_type TEXT,
  invoice_id TEXT,
  amount INTEGER,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Older databases named this column "type"
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema = current_schema() AND table_name = 'events' AND column_name = 'type')
     AND NOT EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema = current_schema() AND table_name = 'events' AND column_name = 'event_type')
  THEN
    ALTER TABLE events RENAME COLUMN type TO event_type;
  END IF;
END $$;

-- audit_logs: the service stores Stripe invoice ids ("in_..."), not UUIDs
ALTER TABLE audit_logs DROP CONSTRAINT IF EXISTS audit_logs_invoice_id_fkey;
ALTER TABLE audit_logs ALTER COLUMN invoice_id TYPE TEXT USING invoice_id::text;

-- webhook_events: keep the raw payload
ALTER TABLE webhook_events ADD COLUMN IF NOT EXISTS payload JSONB;
ALTER TABLE webhook_events ADD COLUMN IF NOT EXISTS received_at TIMESTAMPTZ DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_users_clients_client ON users_clients(client_id);
CREATE INDEX IF NOT EXISTS idx_events_client_created ON events(client_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_logs_client_created ON audit_logs(client_id, created_at DESC);

-- Supabase exposes the public schema to anyone holding the anon key.
-- Only the service (table owner) should read these tables, so deny by default.
ALTER TABLE clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE users_clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE recovery_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE events ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE webhook_events ENABLE ROW LEVEL SECURITY;

COMMIT;
