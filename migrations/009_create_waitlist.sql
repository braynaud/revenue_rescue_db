-- WAITLIST (people who asked for access on the website)
CREATE TABLE IF NOT EXISTS waitlist (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT NOT NULL UNIQUE, -- stored in lower case
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Only the service reads and writes this table (see 008).
ALTER TABLE waitlist ENABLE ROW LEVEL SECURITY;
