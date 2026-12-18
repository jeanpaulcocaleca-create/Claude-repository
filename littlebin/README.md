# Little Bin ATL website

```
littlebin/
  site/        the website (upload this folder to any host)
    index.html   the whole page. CONFIG block at the top holds every price, size, fee, phone, etc.
    404.html     "page not found" page
    og-image.jpg picture shown when the link is shared
    images/      photos (generated concept photos for now; replace with real ones, same file names)
  backend/     booking + Stripe checkout (one small Cloudflare Worker, pay-per-use, no subscription)
```

## Changing prices, sizes, phone, anything

Open `site/index.html`, find **CONFIG** near the top, change the value, save. The price cards,
booking form, live total, FAQ, terms, chat answers and footer all read from that one block.

- Add a size: copy one entry in `sizes`, change its values.
- Remove a size: delete its entry.
- One-day rental (morning drop-off, afternoon pickup): `sameDay`. It asks people to text for a quote
  until you put prices in `sameDay.prices`; then the page, FAQ and chat show them.
- Block a day off: add it to `schedule.blockedDates`, e.g. `"2027-01-01"`.

After changing prices, sizes, fees or schedule on a live site, also run `npm run deploy` in
`backend/` so the checkout charges the same numbers (the backend refuses a booking whose total
doesn't match, so a customer is never charged a price they didn't see).

## Demo mode vs live

`CONFIG.backend.demoMode: true` (current): the page runs by itself. Availability uses sample
bookings and "payment" is a stand-in dialog. Nothing is charged, nothing is sent anywhere.

`demoMode: false`: the page sends bookings to the backend, which reserves the bin and opens
Stripe's hosted checkout for the exact total.

## Going live (about 30 minutes, once)

You need a free Cloudflare account and a free Stripe account. No monthly fees on either.

1. **Stripe**: create the account. From Developers > API keys copy the **Secret key**.
2. **Install tools** on a computer: Node.js, then in the `backend` folder run `npm install`.
3. **Database**: `npx wrangler d1 create littlebin`, paste the id it prints into `wrangler.toml`,
   then `npm run db:setup`.
4. **Secrets** (typed into the terminal, never saved in a file):
   `npx wrangler secret put STRIPE_SECRET_KEY`
5. Set `SITE_URL` in `wrangler.toml` to your real web address, then `npm run deploy`.
   It prints the Worker address.
6. **Stripe webhook**: in Stripe > Developers > Webhooks, add endpoint
   `https://<worker address>/api/stripe-webhook` with events `checkout.session.completed` and
   `checkout.session.expired`. Copy its signing secret and run
   `npx wrangler secret put STRIPE_WEBHOOK_SECRET`.
7. In `site/index.html` CONFIG set `backend.apiBase` to the Worker address and
   `backend.demoMode` to `false`. Upload the `site` folder to your host.
8. Do one real booking with a Stripe **test** key first (card 4242 4242 4242 4242).

Optional placement photos: `npx wrangler r2 bucket create littlebin-photos` and uncomment the
R2 lines in `wrangler.toml`.

## What the backend does today

| Address | What it does |
|---|---|
| `GET /api/availability` | which days are full for a size, from real bookings |
| `POST /api/booking` | checks the data, re-computes the price, reserves a bin, returns the Stripe checkout link |
| `POST /api/stripe-webhook` | Stripe tells us the payment went through; booking becomes paid, card stays on file |
| `GET /api/booking/LB-XXXXXX` | the confirmation the customer sees after paying |
| `POST /api/booking/LB-XXXXXX/photo` | saves the placement photo |
| `POST /api/lead` | contractor-account requests |

`npm test` in `backend/` runs these against an in-memory database and a pretend Stripe.
It has not yet been run against a real Stripe account.

## Not built yet (next stages)

- Text messages (Twilio): the message wording is already in CONFIG under `notifications`.
- Live chat assistant: the widget answers from CONFIG in the browser today; `/api/chat` is a stub.
- Owner dispatch dashboard, customer self-service link, charging extra days / overweight to the saved card.

## Good to know

- Address suggestions come from Photon (free OpenStreetMap search). Many Atlanta houses have no
  house number in OpenStreetMap, so the page often matches the **street** and keeps the number the
  customer typed, then asks them to mark the exact spot on the map. The booking is flagged
  "street matched" so you know to glance at it.
- The I-285 outline in CONFIG is hand-drawn and approximate. Addresses near the line may be
  judged wrong; those customers get a "text us" message rather than a dead end.
- Map tiles and address search need an internet connection; everything else is in the one file.
