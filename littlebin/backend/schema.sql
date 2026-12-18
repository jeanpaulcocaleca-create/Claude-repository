-- Little Bin ATL database (Cloudflare D1). Run once: npm run db:setup
CREATE TABLE IF NOT EXISTS bookings (
  id TEXT PRIMARY KEY,              -- booking number, e.g. LB-7KQ2MX
  token TEXT NOT NULL,              -- private key for the customer's booking link
  status TEXT NOT NULL,             -- pending | paid | delivered | picked_up | expired | failed | cancelled
  hold_expires INTEGER,             -- unpaid bookings stop holding a bin after this time
  size_id TEXT NOT NULL,
  bin_id TEXT,                      -- which physical bin (assigned at dispatch, next stage)
  start_date TEXT NOT NULL,         -- delivery day
  end_date TEXT NOT NULL,           -- last day the bin is tied up (pickup day + turnaround)
  days INTEGER NOT NULL,
  extra_days INTEGER NOT NULL DEFAULT 0,
  window TEXT,
  address TEXT NOT NULL,
  address_confirmed TEXT,           -- full | street | none
  lat REAL, lon REAL, spot_lat REAL, spot_lon REAL,
  placement TEXT, notes TEXT, has_photo INTEGER DEFAULT 0,
  name TEXT, phone TEXT, email TEXT, tossing TEXT,
  sms_consent INTEGER DEFAULT 0,
  ref TEXT,                         -- referral: the booking number that referred this customer
  total REAL NOT NULL,
  stripe_session TEXT, stripe_customer TEXT, stripe_payment_intent TEXT,
  created_at INTEGER, paid_at INTEGER
);
CREATE INDEX IF NOT EXISTS idx_bookings_size_dates ON bookings (size_id, start_date, end_date);

CREATE TABLE IF NOT EXISTS leads (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  type TEXT,                        -- contractor | waitlist | contact
  name TEXT, phone TEXT, details TEXT, created_at INTEGER
);
