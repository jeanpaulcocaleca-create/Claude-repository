// Local check of the backend logic. Uses an in-memory database and a pretend Stripe,
// so it never touches real money. Run: npm test
import { DatabaseSync } from "node:sqlite";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import crypto from "node:crypto";
import worker, { priceFor, earliestDate, verifyStripeSignature } from "./worker.js";

const CFG = JSON.parse(readFileSync(new URL("./config.generated.json", import.meta.url), "utf8"));

// Tiny stand-in for Cloudflare D1.
const sql = new DatabaseSync(":memory:");
sql.exec(readFileSync(new URL("./schema.sql", import.meta.url), "utf8"));
const DB = { prepare(q) { let args = []; const s = sql.prepare(q); return {
  bind(...a) { args = a; return this; },
  async all() { return { results: s.all(...args) }; },
  async first() { return s.get(...args) || null; },
  async run() { const r = s.run(...args); return { meta: { changes: Number(r.changes) } }; } }; } };
const env = { DB, SITE_URL: "https://example.test", STRIPE_SECRET_KEY: "sk_test_x", STRIPE_WEBHOOK_SECRET: "whsec_test" };

// Pretend Stripe.
let lastStripe = null;
globalThis.fetch = async (url, init) => {
  assert.ok(String(url).startsWith("https://api.stripe.com/v1/checkout/sessions"));
  lastStripe = Object.fromEntries(new URLSearchParams(init.body));
  return new Response(JSON.stringify({ id: "cs_test_1", url: "https://checkout.stripe.test/pay/cs_test_1" }), { status: 200 });
};

const call = (path, method, body) => worker.fetch(new Request("https://api.test" + path, { method, headers: { "Content-Type": "application/json" }, body: body ? JSON.stringify(body) : undefined }), env);
const addDays = (d, n) => { const x = new Date(d + "T12:00:00Z"); x.setUTCDate(x.getUTCDate() + n); return x.toISOString().slice(0, 10); };
const openDay = from => { let d = from; while (CFG.schedule.closedWeekdays.includes(new Date(d + "T12:00:00Z").getUTCDay())) d = addDays(d, 1); return d; };

const one = CFG.sizes.find(s => s.fleet === 1) || CFG.sizes[0];
const date = openDay(earliestDate());
const good = { sizeId: one.id, extraDays: 1, date, window: CFG.schedule.windows[0].id, address: { label: "1900 Forest Green Drive NE, Atlanta, GA 30329", lat: 33.8, lon: -84.33, confirmed: "street" },
  spot: { lat: 33.8, lon: -84.33 }, placement: "Driveway, left side", name: "Test Person", phone: "404-555-0188", email: "t@example.com", termsAccepted: true, shownTotal: one.price + CFG.fees.extraDay };

// 1. price maths
assert.equal(priceFor(one.id, 1, false).total, one.price + CFG.fees.extraDay);

// 2. a wrong total is refused (customer can never be charged something they did not see)
let r = await call("/api/booking", "POST", { ...good, shownTotal: 1 });
assert.equal(r.status, 409);

// 3. missing terms is refused
r = await call("/api/booking", "POST", { ...good, termsAccepted: false });
assert.equal(r.status, 400);

// 4. a good booking gets a Stripe checkout link for the exact amount, with the card saved for later
r = await call("/api/booking", "POST", good);
const made = await r.json();
assert.equal(r.status, 200, JSON.stringify(made));
assert.match(made.id, /^LB-[A-Z0-9]{6}$/);
assert.equal(made.checkoutUrl, "https://checkout.stripe.test/pay/cs_test_1");
assert.equal(lastStripe["line_items[0][price_data][unit_amount]"], String(Math.round(good.shownTotal * 100)));
assert.equal(lastStripe["payment_intent_data[setup_future_usage]"], "off_session");

// 5. the bin is now held: the same dates are refused when we own only one bin of that size
if (one.fleet === 1) {
  r = await call("/api/booking", "POST", good);
  assert.equal(r.status, 409);
  r = await call(`/api/availability?size=${one.id}&days=${one.includedDays}`, "GET");
  assert.ok((await r.json()).unavailable.includes(date));
}

// 6. Stripe's "paid" message marks the booking paid, and a forged message is refused
const event = JSON.stringify({ type: "checkout.session.completed", data: { object: { client_reference_id: made.id, payment_status: "paid", customer: "cus_1", payment_intent: "pi_1" } } });
const t = Math.floor(Date.now() / 1000);
const sig = crypto.createHmac("sha256", env.STRIPE_WEBHOOK_SECRET).update(t + "." + event).digest("hex");
assert.equal(await verifyStripeSignature(event, `t=${t},v1=${sig}`, "wrong_secret"), false);
r = await worker.fetch(new Request("https://api.test/api/stripe-webhook", { method: "POST", headers: { "Stripe-Signature": `t=${t},v1=bad` }, body: event }), env);
assert.equal(r.status, 400);
r = await worker.fetch(new Request("https://api.test/api/stripe-webhook", { method: "POST", headers: { "Stripe-Signature": `t=${t},v1=${sig}` }, body: event }), env);
assert.equal(r.status, 200);
const row = sql.prepare("SELECT status, token, stripe_customer FROM bookings WHERE id = ?").get(made.id);
assert.equal(row.status, "paid"); assert.equal(row.stripe_customer, "cus_1");

// 7. the customer's link shows the booking, and a wrong key does not
r = await call(`/api/booking/${made.id}?t=${row.token}`, "GET");
assert.equal((await r.json()).paid, true);
r = await call(`/api/booking/${made.id}?t=nope`, "GET");
assert.equal(r.status, 404);

// 8. a referral from a real paid booking takes the friend credit off
const other = CFG.sizes.find(s => s.id !== one.id);
r = await call("/api/booking", "POST", { ...good, sizeId: other.id, extraDays: 0, ref: made.id, shownTotal: other.price - CFG.referral.friendCredit });
assert.equal(r.status, 200, JSON.stringify(await r.clone().json()));

// 9. contractor form is saved
r = await call("/api/lead", "POST", { type: "contractor", name: "Pat Remodeler", phone: "4045550123", frequency: "Every week" });
assert.equal(r.status, 200);

console.log("All backend checks passed.");
