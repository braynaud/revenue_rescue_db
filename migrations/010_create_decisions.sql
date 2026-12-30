-- DECISIONS (what the recovery agent suggests for a failed payment, and what was approved)
BEGIN;

CREATE TABLE IF NOT EXISTS decisions (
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

CREATE INDEX IF NOT EXISTS idx_decisions_client_created ON decisions(client_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_decisions_invoice ON decisions(invoice_id);

-- Only the service reads and writes this table (see 008).
ALTER TABLE decisions ENABLE ROW LEVEL SECURITY;

COMMIT;
