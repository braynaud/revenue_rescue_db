-- ============================================================
-- revenue_rescue_db — full schema
-- Run migrations in order, or apply this file directly.
-- ============================================================

-- CLIENTS (who uses your SaaS)
CREATE TABLE clients (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT,
  stripe_account_id TEXT,
  created_at TIMESTAMP DEFAULT NOW(),
  name TEXT,
  stripe_status TEXT DEFAULT 'not_connected',
  onboarding_completed BOOLEAN DEFAULT false
);

-- USERS <-> CLIENTS (Supabase auth user to client)
CREATE TABLE users_clients (
  user_id UUID NOT NULL,
  client_id UUID NOT NULL REFERENCES clients(id),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  PRIMARY KEY (user_id, client_id)
);

-- EMAIL TEMPLATES
CREATE TABLE templates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id UUID REFERENCES clients(id),
  subject TEXT,
  body TEXT,
  created_at TIMESTAMP DEFAULT NOW(),
  ai_generated BOOLEAN DEFAULT false
);

-- INVOICES (from Stripe)
CREATE TABLE invoices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  stripe_invoice_id TEXT UNIQUE,
  client_id UUID REFERENCES clients(id),

  customer_email TEXT,
  amount_due INTEGER,

  status TEXT, -- pending / paid / failed
  attempt_count INTEGER DEFAULT 0,

  created_at TIMESTAMP DEFAULT NOW()
);

-- RECOVERY EVENTS (analytics core)
CREATE TABLE recovery_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

  invoice_id UUID REFERENCES invoices(id),
  stripe_invoice_id TEXT,
  client_id UUID REFERENCES clients(id),

  attempt_number INTEGER,
  probability FLOAT,

  status TEXT, -- success / failed
  amount INTEGER,

  created_at TIMESTAMP DEFAULT NOW()
);

-- EVENTS (activity feed + dashboard; id = Stripe event id, amount in minor units)
CREATE TABLE events (
  id TEXT PRIMARY KEY,
  client_id UUID REFERENCES clients(id),
  event_type TEXT,
  invoice_id TEXT,
  amount INTEGER,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- AUDIT LOGS (debugging + timeline)
CREATE TABLE audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

  client_id UUID REFERENCES clients(id),
  invoice_id TEXT, -- Stripe invoice id

  event_type TEXT,
  data JSONB,

  created_at TIMESTAMP DEFAULT NOW()
);

-- WEBHOOK EVENTS (idempotency)
CREATE TABLE webhook_events (
  id TEXT PRIMARY KEY,
  created_at TIMESTAMP DEFAULT NOW(),
  payload JSONB,
  received_at TIMESTAMPTZ DEFAULT NOW()
);

-- WAITLIST (people who asked for access on the website)
CREATE TABLE waitlist (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT NOT NULL UNIQUE, -- stored in lower case
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- DECISIONS (what the recovery agent suggests for a failed payment, and what was approved)
CREATE TABLE decisions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id UUID NOT NULL REFERENCES clients(id),
  event_id TEXT NOT NULL UNIQUE, -- the Stripe event that reported the failure
  invoice_id TEXT NOT NULL, -- Stripe invoice id
  stripe_account TEXT, -- set when the invoice belongs to a connected account

  customer_email TEXT NOT NULL,
  customer_name TEXT,
  invoice_number TEXT,
  amount BIGINT NOT NULL, -- minor units
  currency TEXT NOT NULL,

  failure_code TEXT,
  history JSONB NOT NULL DEFAULT '{}',

  action TEXT NOT NULL CHECK (action IN ('retry', 'email', 'escalate')), -- suggested
  reason TEXT NOT NULL,
  retry_at TIMESTAMPTZ, -- only for 'retry'
  subject TEXT NOT NULL,
  message TEXT NOT NULL, -- plain text
  source TEXT NOT NULL CHECK (source IN ('ai', 'rules')),

  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
    'pending',    -- waiting for a person
    'approved',   -- queued, or a retry waiting for retry_at
    'done',       -- email sent or card charged
    'failed',     -- could not be carried out, can be approved again
    'dismissed',  -- a person decided to do nothing, or handled it themselves
    'superseded', -- the payment failed again, see the newer decision
    'resolved'    -- the invoice was paid or closed
  )),
  approved_action TEXT CHECK (approved_action IN ('retry', 'email')),
  decided_by UUID, -- Supabase user
  decided_at TIMESTAMPTZ,
  error TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- indexes
CREATE INDEX idx_invoices_client ON invoices(client_id);
CREATE INDEX idx_recovery_events_client ON recovery_events(client_id);
CREATE INDEX idx_audit_logs_invoice ON audit_logs(invoice_id);
CREATE UNIQUE INDEX templates_client_id_unique_idx ON templates(client_id);
CREATE INDEX idx_users_clients_client ON users_clients(client_id);
CREATE INDEX idx_events_client_created ON events(client_id, created_at DESC);
CREATE INDEX idx_audit_logs_client_created ON audit_logs(client_id, created_at DESC);
CREATE INDEX idx_decisions_client_created ON decisions(client_id, created_at DESC);
CREATE INDEX idx_decisions_invoice ON decisions(invoice_id);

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
ALTER TABLE waitlist ENABLE ROW LEVEL SECURITY;
ALTER TABLE decisions ENABLE ROW LEVEL SECURITY;
