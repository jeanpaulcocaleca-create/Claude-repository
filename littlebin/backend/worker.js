// Little Bin ATL backend: one small Cloudflare Worker.
// It takes bookings, checks real availability, and creates the Stripe checkout page.
// Prices and rules are NOT typed here. They come from config.generated.json, which
// "npm run sync" copies out of the CONFIG block in ../site/index.html.
//
// Secrets (set with "wrangler secret put", never written in any file):
//   STRIPE_SECRET_KEY       your Stripe secret key (sk_live_... or sk_test_...)
//   STRIPE_WEBHOOK_SECRET   the signing secret Stripe shows for your webhook (whsec_...)
// Settings (in wrangler.toml):
//   SITE_URL                where the website lives, e.g. https://littlebinatl.com
//   DB                      the D1 database binding
//   PHOTOS                  optional R2 bucket for placement photos

import CFG from "./config.generated.json" with { type: "json" };

const HOLD_MINUTES = 35; // an unpaid booking holds its bin this long, then frees it

/* ---------- small helpers ---------- */
const json = (data, status, origin) =>
  new Response(JSON.stringify(data), { status: status || 200, headers: { "Content-Type": "application/json", ...cors(origin) } });
const cors = origin => ({
  "Access-Control-Allow-Origin": origin || "*",
  "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Vary": "Origin"
});
const sizeById = id => CFG.sizes.find(s => s.id === id);
const toUTC = d => new Date(d + "T12:00:00Z");
const addDays = (d, n) => { const x = toUTC(d); x.setUTCDate(x.getUTCDate() + n); return x.toISOString().slice(0, 10); };
const isDate = d => /^\d{4}-\d{2}-\d{2}$/.test(d) && !isNaN(toUTC(d));
function atlantaNow(now) {
  const p = new Intl.DateTimeFormat("en-CA", { timeZone: "America/New_York", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", hour12: false }).formatToParts(now || new Date());
  const g = t => p.find(x => x.type === t).value;
  return { date: `${g("year")}-${g("month")}-${g("day")}`, hour: parseInt(g("hour"), 10) % 24 };
}
function newId() {
  const a = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789", r = crypto.getRandomValues(new Uint8Array(6));
  return "LB-" + Array.from(r, b => a[b % a.length]).join("");
}
const newToken = () => Array.from(crypto.getRandomValues(new Uint8Array(16)), b => b.toString(16).padStart(2, "0")).join("");
const clean = (s, max) => String(s == null ? "" : s).trim().slice(0, max);

/* ---------- pricing: the one place the server works out what to charge ---------- */
export function priceFor(sizeId, extraDays, hasReferral) {
  const size = sizeById(sizeId), F = CFG.fees;
  if (!size) return null;
  const sub = size.price + extraDays * F.extraDay - (hasReferral ? CFG.referral.friendCredit : 0);
  const tax = F.taxIncluded ? 0 : Math.round(sub * F.taxRate * 100) / 100;
  return { size, total: Math.round((sub + tax) * 100) / 100 };
}

/* ---------- availability ----------
   A booking holds one bin from delivery day through pickup day plus turnaround.
   A day is free for a size while fewer bins are busy than we own (fleet). */
const SCH = CFG.schedule;
const ACTIVE = "(status IN ('paid','delivered') OR (status = 'pending' AND hold_expires > ?))";
export function earliestDate(now) { const n = atlantaNow(now); return addDays(n.date, n.hour < SCH.cutoffHour ? 1 : 2); }
const isOpenDay = d => !SCH.closedWeekdays.includes(toUTC(d).getUTCDay()) && !SCH.blockedDates.includes(d);

async function busyRanges(env, sizeId) {
  const r = await env.DB.prepare(`SELECT start_date, end_date FROM bookings WHERE size_id = ? AND ${ACTIVE}`).bind(sizeId, Date.now()).all();
  return r.results || [];
}
function isFree(ranges, fleet, start, end) {
  return ranges.filter(b => b.start_date <= end && b.end_date >= start).length < fleet;
}
async function unavailableDates(env, size, days) {
  const first = earliestDate(), ranges = await busyRanges(env, size.id), out = [];
  for (let i = 0; i <= SCH.bookAheadDays; i++) {
    const d = addDays(first, i);
    if (!isFree(ranges, size.fleet, d, addDays(d, days + SCH.turnaroundDays))) out.push(d);
  }
  return { earliest: first, unavailable: out };
}

/* ---------- Stripe (plain web requests, no library needed) ---------- */
async function stripe(env, path, params) {
  const r = await fetch("https://api.stripe.com/v1/" + path, {
    method: "POST",
    headers: { Authorization: "Bearer " + env.STRIPE_SECRET_KEY, "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(params)
  });
  const data = await r.json();
  if (!r.ok) throw new Error((data.error && data.error.message) || "Stripe error");
  return data;
}
function checkoutParams(env, b, size) {
  const back = `${env.SITE_URL}/?booking=${b.id}&t=${b.token}`;
  return {
    mode: "payment",
    success_url: back + "#book",
    cancel_url: back + "#book",
    client_reference_id: b.id,
    customer_email: b.email,
    customer_creation: "always",                                   // creates a Stripe customer so the card can be kept on file
    "payment_intent_data[setup_future_usage]": "off_session",      // saves the card for extra days / overweight
    "payment_intent_data[description]": `Little Bin ATL ${size.name} bin, booking ${b.id}`,
    "payment_intent_data[metadata][booking_id]": b.id,
    "metadata[booking_id]": b.id,
    "line_items[0][quantity]": "1",
    "line_items[0][price_data][currency]": "usd",
    "line_items[0][price_data][unit_amount]": String(Math.round(b.total * 100)),
    "line_items[0][price_data][product_data][name]": `${size.name} bin rental, delivered ${b.start_date}`,
    "line_items[0][price_data][product_data][description]": `${b.days} days, up to ${size.includedTons} ton(s) included. ${b.address}`,
    "custom_text[submit][message]": `Your card is kept on file for this rental only for extra days ($${CFG.fees.extraDay}/day) or overweight ($${CFG.fees.overweightPerTon}/ton, with scale ticket). We text you first.`,
    expires_at: String(Math.floor(Date.now() / 1000) + 31 * 60)
  };
}
// Checks that a webhook really came from Stripe.
export async function verifyStripeSignature(body, header, secret, nowSec) {
  const parts = Object.fromEntries(String(header || "").split(",").map(p => p.split("=")));
  if (!parts.t || !parts.v1) return false;
  if (Math.abs((nowSec || Date.now() / 1000) - Number(parts.t)) > 300) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(parts.t + "." + body));
  const hex = Array.from(new Uint8Array(sig), b => b.toString(16).padStart(2, "0")).join("");
  if (hex.length !== parts.v1.length) return false;
  let diff = 0; for (let i = 0; i < hex.length; i++) diff |= hex.charCodeAt(i) ^ parts.v1.charCodeAt(i);
  return diff === 0;
}

/* ---------- routes ---------- */
async function createBooking(req, env, origin) {
  let d; try { d = await req.json(); } catch (e) { return json({ error: "Bad request." }, 400, origin); }
  const size = sizeById(d.sizeId), extra = Number(d.extraDays);
  if (!size) return json({ error: "Please pick a bin size." }, 400, origin);
  if (!Number.isInteger(extra) || extra < 0 || extra > CFG.fees.maxExtraDays) return json({ error: "Extra days are out of range." }, 400, origin);
  if (!isDate(d.date) || d.date < earliestDate() || d.date > addDays(earliestDate(), SCH.bookAheadDays) || !isOpenDay(d.date))
    return json({ error: "That delivery date isn't available. Please pick another." }, 400, origin);
  if (!SCH.windows.some(w => w.id === d.window)) return json({ error: "Please pick a delivery window." }, 400, origin);
  const name = clean(d.name, 80), phone = clean(d.phone, 30), email = clean(d.email, 120);
  const address = clean(d.address && d.address.label, 200);
  if (name.length < 2 || phone.replace(/\D/g, "").length < 10 || !/^\S+@\S+\.\S+$/.test(email) || address.length < 5)
    return json({ error: "Please check your name, phone, email and address." }, 400, origin);
  if (d.termsAccepted !== true) return json({ error: "Please agree to the rental terms." }, 400, origin);

  // Referral credit only counts if the code is a real, paid booking.
  let ref = null;
  if (d.ref && /^LB-[A-Z0-9]{6}$/.test(d.ref)) {
    const r = await env.DB.prepare("SELECT id FROM bookings WHERE id = ? AND status IN ('paid','delivered','picked_up')").bind(d.ref).first();
    if (r) ref = d.ref;
  }
  const price = priceFor(size.id, extra, !!ref);
  // The customer must be charged exactly what the page showed them.
  if (Math.abs(price.total - Number(d.shownTotal)) > 0.005)
    return json({ error: "Our prices were just updated. Please refresh the page to see the current total." }, 409, origin);

  const days = size.includedDays + extra, end = addDays(d.date, days + SCH.turnaroundDays);
  const b = { id: newId(), token: newToken(), start_date: d.date, days, total: price.total, email, address };
  // One statement checks availability and reserves the bin, so two people can't grab the last one.
  const ins = await env.DB.prepare(
    `INSERT INTO bookings (id, token, status, hold_expires, size_id, start_date, end_date, days, extra_days, window, address, address_confirmed, lat, lon, spot_lat, spot_lon, placement, notes, name, phone, email, tossing, sms_consent, ref, total, created_at)
     SELECT ?, ?, 'pending', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
     WHERE (SELECT COUNT(*) FROM bookings WHERE size_id = ? AND start_date <= ? AND end_date >= ? AND ${ACTIVE}) < ?`
  ).bind(b.id, b.token, Date.now() + HOLD_MINUTES * 60000, size.id, d.date, end, days, extra, d.window, address,
    clean(d.address.confirmed, 10), num(d.address.lat), num(d.address.lon), num(d.spot && d.spot.lat), num(d.spot && d.spot.lon),
    clean(d.placement, 60), clean(d.notes, 200), name, phone, email, clean(d.tossing, 160), d.smsConsent ? 1 : 0, ref, price.total, Date.now(),
    size.id, end, d.date, Date.now(), size.fleet).run();
  if (!ins.meta || !ins.meta.changes) {
    const a = await unavailableDates(env, size, days);
    let next = null;
    for (let i = 0; i <= SCH.bookAheadDays && !next; i++) { const x = addDays(a.earliest, i); if (isOpenDay(x) && !a.unavailable.includes(x)) next = x; }
    return json({ error: `That ${size.name} bin was just booked for those dates.` + (next ? ` The next one is free on ${next}.` : ""), nextAvailable: next }, 409, origin);
  }
  try {
    const session = await stripe(env, "checkout/sessions", checkoutParams(env, b, size));
    await env.DB.prepare("UPDATE bookings SET stripe_session = ? WHERE id = ?").bind(session.id, b.id).run();
    const self = new URL(req.url).origin;
    return json({ id: b.id, checkoutUrl: session.url, photoUploadUrl: env.PHOTOS ? `${self}/api/booking/${b.id}/photo?t=${b.token}` : null }, 200, origin);
  } catch (e) {
    await env.DB.prepare("UPDATE bookings SET status = 'failed' WHERE id = ?").bind(b.id).run();   // frees the bin
    return json({ error: "We couldn't open the payment page. Please try again in a moment." }, 502, origin);
  }
}
const num = v => (typeof v === "number" && isFinite(v) ? v : null);

async function getBooking(env, id, token, origin) {
  const b = await env.DB.prepare("SELECT * FROM bookings WHERE id = ? AND token = ?").bind(id, token || "").first();
  if (!b) return json({ error: "Booking not found." }, 404, origin);
  const size = sizeById(b.size_id);
  return json({ id: b.id, paid: ["paid", "delivered", "picked_up"].includes(b.status), status: b.status, sizeName: size ? size.name : b.size_id,
    date: b.start_date, window: b.window, days: b.days, address: b.address, placement: b.placement, total: b.total, name: b.name, phone: b.phone }, 200, origin);
}

async function stripeWebhook(req, env) {
  const body = await req.text();
  if (!(await verifyStripeSignature(body, req.headers.get("Stripe-Signature"), env.STRIPE_WEBHOOK_SECRET))) return new Response("bad signature", { status: 400 });
  const ev = JSON.parse(body), o = ev.data && ev.data.object;
  if (ev.type === "checkout.session.completed" && o.payment_status === "paid") {
    await env.DB.prepare("UPDATE bookings SET status = 'paid', paid_at = ?, stripe_customer = ?, stripe_payment_intent = ? WHERE id = ? AND status IN ('pending','failed')")
      .bind(Date.now(), o.customer || null, o.payment_intent || null, o.client_reference_id).run();
    // NEXT STAGE: send the "booking confirmed" text to the customer and the "new paid booking" alert to the owners (Twilio).
  } else if (ev.type === "checkout.session.expired") {
    await env.DB.prepare("UPDATE bookings SET status = 'expired' WHERE id = ? AND status = 'pending'").bind(o.client_reference_id).run();
  }
  return new Response("ok");
}

async function savePhoto(req, env, id, token, origin) {
  if (!env.PHOTOS) return json({ error: "Photo storage is not set up." }, 501, origin);
  const b = await env.DB.prepare("SELECT id FROM bookings WHERE id = ? AND token = ?").bind(id, token || "").first();
  if (!b) return json({ error: "Booking not found." }, 404, origin);
  const type = req.headers.get("Content-Type") || "";
  if (!type.startsWith("image/")) return json({ error: "Images only." }, 400, origin);
  const data = await req.arrayBuffer();
  if (data.byteLength > 12 * 1024 * 1024) return json({ error: "Photo is too large." }, 413, origin);
  await env.PHOTOS.put(`placement/${id}`, data, { httpMetadata: { contentType: type } });
  await env.DB.prepare("UPDATE bookings SET has_photo = 1 WHERE id = ?").bind(id).run();
  return json({ ok: true }, 200, origin);
}

async function saveLead(req, env, origin) {
  let d; try { d = await req.json(); } catch (e) { return json({ error: "Bad request." }, 400, origin); }
  const name = clean(d.name, 80), phone = clean(d.phone, 30);
  if (name.length < 2 || phone.replace(/\D/g, "").length < 10) return json({ error: "Name and phone are required." }, 400, origin);
  await env.DB.prepare("INSERT INTO leads (type, name, phone, details, created_at) VALUES (?, ?, ?, ?, ?)")
    .bind(clean(d.type, 20) || "contact", name, phone, JSON.stringify({ company: clean(d.company, 80), frequency: clean(d.frequency, 40), message: clean(d.message, 400), sizeId: clean(d.sizeId, 10) }), Date.now()).run();
  // NEXT STAGE: text the owners (notifications.owner.formSubmission).
  return json({ ok: true }, 200, origin);
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url), path = url.pathname, origin = env.SITE_URL || "*";
    try {
      if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors(origin) });
      if (path === "/api/stripe-webhook" && req.method === "POST") return stripeWebhook(req, env);
      if (path === "/api/availability" && req.method === "GET") {
        const size = sizeById(url.searchParams.get("size")), days = Number(url.searchParams.get("days"));
        if (!size || !Number.isInteger(days) || days < size.includedDays || days > size.includedDays + CFG.fees.maxExtraDays) return json({ error: "Bad request." }, 400, origin);
        return json(await unavailableDates(env, size, days), 200, origin);
      }
      if (path === "/api/booking" && req.method === "POST") return createBooking(req, env, origin);
      let m = path.match(/^\/api\/booking\/(LB-[A-Z0-9]{6})$/);
      if (m && req.method === "GET") return getBooking(env, m[1], url.searchParams.get("t"), origin);
      m = path.match(/^\/api\/booking\/(LB-[A-Z0-9]{6})\/photo$/);
      if (m && req.method === "POST") return savePhoto(req, env, m[1], url.searchParams.get("t"), origin);
      if (path === "/api/lead" && req.method === "POST") return saveLead(req, env, origin);
      if (path === "/api/chat") return json({ error: "The chat assistant is connected in the next build stage." }, 501, origin);
      return json({ error: "Not found." }, 404, origin);
    } catch (e) {
      return json({ error: "Something went wrong on our side. Please text us and we'll sort it out." }, 500, origin);
    }
  }
};
