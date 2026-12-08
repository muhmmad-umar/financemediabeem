-- Client onboarding: answers new clients submit from the public /onboarding page.
-- One column per answer; status moves new → reviewed → onboarded from the admin panel.

CREATE TABLE IF NOT EXISTS client_onboarding (
  id                TEXT PRIMARY KEY,
  brand_name        TEXT NOT NULL,          -- Q1
  contact_name      TEXT NOT NULL,          -- Q1
  contact_phone     TEXT NOT NULL,          -- Q1
  instagram         TEXT,                   -- Q2
  website           TEXT,                   -- Q2
  offering          TEXT,                   -- Q3 what they sell + what makes them different
  best_sellers      TEXT,                   -- Q4 best sellers, price range, AOV
  ideal_customer    TEXT,                   -- Q5
  revenue_orders    TEXT NOT NULL,          -- Q6 monthly revenue + orders
  ads_experience    TEXT,                   -- Q7
  sales_goal        TEXT NOT NULL,          -- Q8 3-month goal
  competitors       TEXT,                   -- Q9
  upcoming_events   TEXT,                   -- Q10
  drive_link        TEXT,                   -- Q11
  founder_on_camera TEXT NOT NULL CHECK (founder_on_camera IN ('Yes','No','Maybe')),   -- Q12
  submitted_at      TEXT NOT NULL DEFAULT (datetime('now')),
  status            TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new','reviewed','onboarded')),
  client_id         TEXT,                   -- set when converted into a client
  updated_at        TEXT
);
CREATE INDEX IF NOT EXISTS idx_client_onb_status ON client_onboarding(status);
CREATE INDEX IF NOT EXISTS idx_client_onb_submitted ON client_onboarding(submitted_at);
