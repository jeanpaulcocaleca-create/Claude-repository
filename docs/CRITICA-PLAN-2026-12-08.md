# Crítica independiente del plan del corte (8 y 9 de diciembre de 2026)

*Archivada el jueves 10 de diciembre de 2026.*

**Qué es.** Una revisión crítica del plan del corte de noviembre (D-071 y sus documentos: el plan
`docs/INCIDENTE-2026-11-29-PLAN.md`, `docs/VENTAS-PAPEL-FECHA-REAL.md` y la guía de recuperación con su anexo). Usted la
pidió en su autorización del 8 de diciembre (condición 9): ¿se justifica técnicamente «3 a 4 ciclos» de Pro antes de
volver al plan gratuito? La respuesta de la crítica es que no, y propone una regla medida en su lugar.

**Quién la escribió.** Un agente de IA (un asistente como el que mantiene este repositorio), no una persona. Trabajó
solo en copias locales: no entró a producción ni a ninguna cuenta.

**Qué revisó.** El repositorio tal como estaba en el commit `b0ee380` (rama `claude/proveedores`). Los números de línea
que cita («l. 71», «l. 208–214») son de ese commit; hoy esos documentos ya cambiaron.

**Dónde está la respuesta a cada punto.** La decisión D-075 de `docs/DECISIONS.md` responde cada hallazgo:
- la regla que reemplaza a «3 a 4 ciclos» (P1 a P4 y la hoja de mediciones): «The rule that replaces it»;
- cada hallazgo, H1 a H7 (altos), M1 a M11 (medios) y L1 a L9 (bajos), con lo que se hizo: «Findings and what was
  done with them»;
- el orden y las dependencias (sección 5 de la crítica): «Order, recorded»;
- las dos faltas a las reglas de este repositorio (M7, lecturas de producción; H7, rutas de ataque descritas en un
  commit público): sus propios puntos en D-075;
- los textos de reemplazo (sección 6): quedaron en `docs/VOLVER-AL-PLAN-GRATUITO.md` y en el plan, revisados después
  («Changes made when filing the companion» y «Review of the filed documents», en D-075).

**El documento acompañante.** La crítica menciona «`VOLVER-AL-PLAN-GRATUITO.md` in the same folder»: es su borrador.
La versión vigente, revisada, es `docs/VOLVER-AL-PLAN-GRATUITO.md`. El borrador no se archiva: sus diferencias con la
versión vigente son las correcciones que D-075 registra (por ejemplo, una fecha y un costo retirados, «finales de enero:
dos o tres pagos», y cifras y redacciones corregidas). Archivarlo pondría otra vez a la vista lo que se retiró.

**Qué se cambió al archivarla.** Nada del texto. Se revisó antes de publicarla aquí: no tiene secretos (solo enlaces
públicos a la documentación de Supabase y rutas de este repositorio) ni una descripción paso a paso de cómo alguien de
afuera podría abusar de una vía de escritura pública. Nombra que esas vías existen (P2, H7), como ya lo hacen D-074 y
D-075. La guardia del chat es la migración 0043 (D-074), pendiente de aplicar en producción (paso 5 del orden).

El texto, en inglés, sigue tal como se entregó.

---

# Independent critical review of the outage plan (D-071 and its three documents)

Reviewed on 2026-12-08/09 (Costa Rica) against the main checkout `/home/user/Claude-repository`, branch
`claude/proveedores`, commit `b0ee380` (also the remote-tracking `origin/claude/proveedores`):

- `docs/DECISIONS.md` D-071 (lines 3959–4262)
- `docs/INCIDENTE-2026-11-29-PLAN.md` (the consolidated plan, 274 lines)
- `docs/VENTAS-PAPEL-FECHA-REAL.md` (version 0's design)
- `docs/RECUPERACION-CORTE-2026-11.md` and its annex (the owner's recovery guide)
- the rows E-10, E-47 to E-59, A-16 to A-18 of `docs/DEPENDENCIES.md` and the D-071 rows of `docs/CHECKLIST.md`

**Method.** Every figure that can still be checked was checked against the code, the committed SQL tool and its
test, or provider documentation re-fetched on 2026-12-09 (Supabase docs pages and their source in
`supabase/supabase`, GitHub Docs, Cloudflare Docs, Google Apps Script quotas; quotes below are verbatim). The owner's
read-only SQL readings proposed in the companion document were run on a local test database built with
`tests/build-db.sh` (they parse and run on the schema at migration 0040; the database was dropped afterwards).

**Not done, on purpose.** No request to the café's Supabase project or domain; no sign-in anywhere; no credential
seen or asked for; nothing in the repository edited; no publish, tag, push or workflow. An interrupted earlier
attempt left no notes in the scratch folder (it was empty), so nothing of it is reused.

Companion document for the owner (Spanish): `VOLVER-AL-PLAN-GRATUITO.md` in the same folder.

---

## 1. Verdict in brief

The incident record is unusually candid and mostly accurate where it can still be checked: the code constants, the
auth library's behaviour, the backup's failure point and the arithmetic all hold. The plan covers the owner's ten
questions and the «why». Its weak part is exactly the one the owner singled out: **the return to Free.** The «3 to 4
cycles» bridge is a construction schedule plus one unjustified full proof cycle, not a technical requirement; the
«50 %» margin has no stated basis; the downgrade timing ignores what Supabase documents about plan changes, credits
and the database-size quota; the «transfer to a new Free organisation» route has documented traps the plan does not
name; and the quota table leaves out the Free plan's 2 GB disk, the database-size averaging, the expense-receipts
bucket and the growth of the nightly dump. Several dates in the recovery guide and version 0 have passed. Two rule
issues need recording (production reads during diagnosis; attack vectors described in a pushed public commit).

Severity counts below: 7 high, 11 medium, 9 low.

---

## 2. Condition 9: is «3 to 4 cycles» technically justified? No.

**What the plan says.** «Se estiman 3 o 4 ciclos: US$75 a 100» (plan l. 17); exit criterion 3, «Un ciclo completo
en Pro con cada medida bajo el 50 % del cupo gratuito, ajustado al mes más fuerte» (l. 224); calendar: paid cycle
for readings and versions 1–2, «ciclos siguientes: versiones 3 a 5 y 7», then «un ciclo de prueba completo» (l. 229);
the same in D-071 (l. 4198–4203) and E-56.

**Why it is not a technical requirement.**

1. *It is a build schedule.* Two of the four cycles are the time the plan expects versions 3, 4, 5 and 7 to take;
   nothing measured says those versions are needed before Free. Whether a version is needed is a measurable
   question per quota (see §2.3).
2. *A full cycle adds no information the Usage page does not already give day by day.* Supabase: «Hover over a
   specific date to view a breakdown by service» (https://supabase.com/docs/guides/platform/manage-your-usage/egress)
   and every usage item page says «You can also select a different time period». Flows (egress, cached egress, log
   ingest) can be projected from daily values; levels (database size, storage size, disk) are read directly with a
   growth rate. What a full cycle would add (monthly events) is negligible against the daily polling and the nightly
   backup.
3. *«Multiple billing cycles» is about the grace-period notice, not a precondition for downgrading.* Supabase: «This
   persistent warning means that if you exceed your plan limits again, you will not receive another grace period
   and your project will be restricted. The notice and indicator will automatically clear if you continue to stay
   under plan limits for multiple billing cycles.» (https://supabase.com/docs/guides/platform/billing-faq). The number
   is undocumented and «The support team cannot extend grace periods» (same page). Waiting on Pro would at best buy
   back a warning; it does not make Free safer. What makes Free safe is that a restriction is survivable (version 1,
   the watch, a person who can press Upgrade): «You can also lift restrictions immediately by upgrading to Pro (if on
   Free Plan)» (same page).
4. *The 50 % has no derivation,* and it is applied to a cycle total that, per criterion 3, must be «adjusted to the
   busiest month» which nobody can know from a cycle measured in December.

**What is technically required (derived; full owner-facing version in `VOLVER-AL-PLAN-GRATUITO.md`).**

### 2.1 Structural preconditions (each with a documented reason)

| # | Precondition | Documented reason |
|---|---|---|
| P1 | Version 1 live on every till, each opened once on it | «you will not receive another grace period and your project will be restricted» (billing FAQ): the next breach is immediate |
| P2 | No anonymous write path can fill the database (the chat question log guarded; any other public insert capped) | Free: «Free Plan projects have a fixed disk size of 2 GB» and «If the disk becomes full, Postgres shuts down. It stays down until you upgrade to the Pro Plan.» (https://supabase.com/docs/guides/platform/database-size) |
| P3 | The café's own backup, two-part design, green 14 consecutive nights, one restore test, one copy outside GitHub | Free has no Supabase backups: «The Backups page no longer lists backups, because the Free Plan doesn't include them» (https://supabase.com/docs/guides/platform/project-transfer/what-changes); GitHub keeps each artifact 14 days (`respaldo.yml` l. 108 `retention-days: 14`), so after 14 green nights every retained copy is a good one |
| P4 | The outage watch drilled; a second Owner/Admin able to press Upgrade; the card valid | Supabase notifies only the billing e-mail (`_partials/billing/exceeding_usage_quotas.mdx`: «you will get a notification to your billing email address»); «When an invoice becomes overdue, we will pause your projects and downgrade your organization to the Free Plan» (billing FAQ) |

Not preconditions, unless a measurement row fails: versions 3, 4, 5, 6 and 7. The plan's criterion 2 (anonymous
reads revoked, the last step of version 7, the longest path in the plan) is not technically required: abuse of the
read paths ends in a 402, which P1/P4 make survivable and reversible in minutes; on Free it is 50 times cheaper for an
attacker than on Pro, which the owner should accept explicitly or fund version 7 first. The write path that can
stop the database (P2) is the irreversible one and is required.

### 2.2 The measurement rule

- **Window:** 14 consecutive days after the last change that moves consumption (a release of a polling or photo
  page, the backup's change, a TV schedule change), with no restriction day inside. Reasons: the café's load has a
  weekly cycle (two weeks show each weekday twice, so one odd day cannot decide); Supabase itself says «Volume can be
  uneven day-to-day depending on traffic, so look at the trend over several days before drawing conclusions»
  (https://supabase.com/docs/guides/platform/manage-your-usage/logs-ingest); Pro keeps 7 days of logs (pricing:
  «7-day log retention»), so two weekly Logs Explorer readings cover the window; disk metrics «are updated daily»
  (database-size page). Seven days is the bare minimum; 14 is what the reasons above support.
- **Flows (egress, cached egress, Logs Ingest):** *days of quota* = Free quota ÷ (worst day of the window × season
  factor) must be ≥ 45. Reasons: the quota sums every day of the cycle (egress page: «Egress accumulates over the
  billing cycle and resets at the start of the next cycle»), so the worst day × 31 bounds the longest cycle; 45 =
  31 + 14, i.e. one full week at triple the worst day can pass between two weekly looks at the Usage page without
  crossing the quota (no grace period, no percentage alert: «The Spend Cap doesn't allow for … receiving
  notifications when certain costs are reached», https://supabase.com/docs/guides/platform/cost-control). With two
  looks a week the figure is 38; with a calibrated version 4 it can shrink further. Tripling is an assumption (a
  high-season weekend, a tour group, a crawler), stated so the owner can change it. This is roughly the plan's 50 %
  of an average (31/45 = 69 % of a worst-day projection), but each part now has a reason.
- **Season factor:** sales per day in the café's busiest month on record ÷ sales per day in the window (≥ 1), from a
  read-only count of `public.orders` (query checked locally). A window over 21 December–3 January sits in the peak
  and gives about 1.
- **Pro → Free metering:** «Smart CDN caching is automatically enabled for Pro Plan and above»
  (https://supabase.com/docs/guides/storage/cdn/smart-cdn), so Pro shows more cached and less uncached egress than
  Free would. Conservative test: cached egress passes alone, and uncached + cached together pass against the 5 GB
  uncached quota. If only the second fails and only because of public photos, the fix is version 3, not waiting.
- **Levels:** database size (org-wide, all databases: Supabase documents
  `select pg_size_pretty(sum(pg_database_size(pg_database.datname))) from pg_database;`) and storage size: today's
  size + 12 months of measured growth ≤ 80 % of the quota. Reasons: both quotas are averages over the cycle
  («based on the average daily database size over the billing period, not the live size»; storage: «effectively the
  average across the billing period»), so a late fix does not help; business records are never deleted (CLAUDE.md),
  so growth is one-way. Disk used ≤ 1 GB, because Free's disk is 2 GB, read-only at 95 %, and «WAL can grow past the
  default `max_wal_size` of 1 GB» (database-size page).
- **The backup dump:** Shared Pooler egress per night (the Usage breakdown labels Supavisor traffic «Shared Pooler
  Egress», egress page) grows with history; the egress row must also pass with 12 months of that growth added.

### 2.3 Earliest safe moment and order

- Earliest technically safe: the day after a passing 14-day window with P1–P4 in place (a mid-cycle downgrade is
  safe; the unused fee returns as credit). Recommended: two evenings before the next renewal (Billing → «Upcoming
  Invoice»), because those Pro days are already paid. With today's facts and if versions 1, 2, the chat guard and the
  two-part backup are in use before about 20 December, the window 21 December–3 January (peak season) could pass and
  the downgrade would fall before the late-January renewal: two or three Pro fees in all (depending on what was
  charged on 29–30 November, H2), plus any tax — not «3 to 4 cycles» by construction. If Logs Ingest fails (the plan's
  own estimate, 1.9–3.6 GB against 1 GB, says it probably will), version 5 and another 14 days are needed; each
  failing row names its version.
- Evening: two evenings before the renewal, after closing, after a green manual backup, with all tills «en línea»,
  and only if the current cycle's accumulated usage of every item is ≤ 80 % of the Free quota (two remaining days at
  triple the worst day add about 13 %). Reason: Supabase does not document whether the cycle's counters restart at a
  plan change; it documents that «Excessive usage is charged whenever a billing cycle resets, so either when your
  monthly cycle resets, or whenever you do a plan change»
  (https://supabase.com/docs/guides/platform/manage-your-subscription), which suggests a reset but does not say the
  Free quota starts at zero. The 80 % check is safe either way. If a row is above 80 %, downgrade on the first
  evening *after* the renewal instead: the prepaid fee comes back as credit («credited back to your organization for
  unused time … These credits do not expire»), which pays a future emergency upgrade. «Two evenings» rather than one
  covers the six-hour difference between Costa Rica and UTC (the reset hour is not documented).
- In place, not by transfer (finding H3).

---

## 3. Findings

Severity: **H** high (wrong or missing in a way that could cost money, data or a day of trade), **M** medium,
**L** low. Area numbers refer to the brief's checks (1 completeness, 2 no monthly fee, 3 truthfulness, 4 order,
5 rules, 6 honesty, 7 plain Spanish).

### High

**H1 · The return-to-Free rule is a schedule, not a measured rule (areas 3, 6; condition 9).**
Evidence: §2 above. Fix: replace plan §5 «Criterios de salida», «Calendario» and the cycles table, D-071 l. 4198–4203
and E-56 with the rule of §2 (text proposed in §6). Drop «3 to 4 cycles» and «US$75–100» as figures; give the cost
as «one US$25 fee per renewal until the worksheet passes», with the realistic earliest case stated conditionally.

**H2 · The downgrade timing rests on two incompatible inferences and ignores documented plan-change behaviour
(areas 3, 4).** Plan l. 229: the paid cycle «termina hacia el 29 de diciembre [deducido]». D-071 l. 4013–4016: the
cycle starts on the organisation's creation day, probably 31 August, so it «ran from 31 October to 30 November».
Supabase: «A billing cycle starts with the creation of a Supabase organization … If the anchored day is not present
in the current month, then the last day of the month is used.» (https://supabase.com/docs/guides/platform/your-monthly-invoice).
Under D-071's own inference the cycle renews on the 30th/31st, and the owner may already have paid a second fee on
30 November, which would change the cost table. Neither document mentions «Excessive usage is charged … whenever you
do a plan change» or the credits. Fix: one reading of Billing (Upcoming Invoice dates, invoices and credits since 29
November) before any date or cost is written; the 80 % accumulated-usage check of §2.3.

**H3 · The «transfer the project to a new Free organisation» route has documented traps the plan omits (areas 2, 3).**
Plan l. 231–233, E-56. Documented: «A transfer has no undo» (https://supabase.com/docs/guides/platform/project-transfer);
«An organization on the Free Plan has no billing records, so support might not be able to restore access» and the
free-project limit is «two by default, counted across all Free Plan organizations they own or administer»
(https://supabase.com/docs/guides/platform/project-transfer/requirements); «Credits stay with the source
organization» (what-changes), so the downgrade credits land in the empty old organisation. The route also exists to
sidestep the organisation's «grace period is over» record, which Supabase could read as circumvention (its Fair Use
text allows restrictions «without prior notice» for «suspected abuse»; this is a judgement, not a documented
prohibition). The plan's own trap line is wrong: «El traslado … reinicia el ingreso» — the docs list «Auth users and
sessions» among what stays the same; what happens is «The Auth service restarts to apply the Free Plan settings».
Fix: downgrade in place; remove the transfer branch; correct the sentence.

**H4 · The quota table and exit criteria miss four Free-plan facts (areas 1, 2, 3).** Plan §5 table (l. 208–214).
(a) Free's 2 GB fixed disk, read-only at 95 %, Postgres down until upgrade when full, WAL up to 1 GB
(database-size page) — not mentioned anywhere in the plan. (b) The 500 MB database quota is evaluated «per
organization, summing the database size across all of your projects» and on «the average daily database size over
the billing period» (same page); the plan reads it as a live per-project size. (c) Storage is averaged too (storage-size
page: «effectively the average across the billing period»). (d) The `expense-receipts` bucket is ignored: receipts are
uploaded unreduced, photo or PDF (`website/accounting.html` l. 239, 1092–1098, 1132; `website/contabilidad.js`
l. 541, 619, 644, 655); the new page keeps them off until E-17 and itself says «Until then, attach the file from the
previous accounting page», which uploads as before; and once E-17's S3 keys exist `backup.sh` l. 349–360 copies the
whole bucket every night with `rclone copy` into a fresh runner, i.e. the full bucket as egress each night. The row «Archivos · 1 GB · más de 20 veces» (l. 213) is therefore
unsupported. Fix: add the four rows to the worksheet; make «receipts reduced before upload» and «receipts backed up
incrementally» part of the backup and version 2 work, or measure them.

**H5 · The «after the changes» egress row omits the growth of the nightly dump (areas 2, 3).** Plan l. 211 gives
«Resto del tráfico … tras los cambios 0,3–1,8 GB». D-071 l. 4133–4136 gives the dump on the wire as 2.4 MB + 1.5 kB per
stored sale (0.28 GB a month at one month of history, 2.5 GB at twelve): at twelve months the dump alone (2.5 GB)
exceeds the row's upper bound (1.8 GB); with today's polling (1.16–2.80 GB a month) the total is 3.7–5.3 GB, at or
over the 5 GB quota within about a year at the upper end, not the «unos dos años» of l. 218 (that figure is for the
dump alone). Supabase itself lists this lever: «When running
manual backups through Supavisor, remove unneeded tables and/or reduce the frequency» (egress page). Fix: the
worksheet's egress row is computed with 12 months of measured dump growth; a weekly-full/daily-new-rows backup is
designed before Free if that row fails (the plan says it is «sin diseñar»).

**H6 · Dates in the guide and version 0 have passed; the recovery report's default window now cuts the outage
(areas 3, 4; owner's condition 2).** As of 2026-12-08: the decisions deadline (30 Nov noon), the hours screen (last
day 6 Dec), the paper-notes target (before 7 Dec) and «save the last good backup of 24 November» (GitHub keeps
artifacts 14 days; the 24 Nov 08:17 UTC run expired on 8 Dec) are all past. Pro keeps logs 7 days, so the logs of the
outage (24–29 Nov) expired around 1–6 Dec: «Urge» in plan §4 step 2 can no longer be met for those days. The cash
received and change of a late-recorded sale are refused after 14 days of the sale's own time (`0010_fx_cash.sql`
l. 158, `o.created_at < now() - interval '14 days'`): lost for 24 Nov sales on 8 Dec, for 29 Nov on 13 Dec (the sale
itself is kept, as the doc says). `recuperacion-interrupcion.sql` l. 87 looks back `14` days by default, so from 9 Dec
it no longer sees 24 November; the guide (§6.2) tells the owner not to touch the ▶ lines. Not mentioned anywhere: the
monthly IVA return for November is due in the first half of December (the accountant to confirm the date, believed
15 December), so version 0's timetable is bounded by the return, not by «hasta cuándo puede quedar abierto
noviembre». Fix (for whoever updates the guide): set `dias` to 30 (or `corte_desde`/`corte_hasta` to
'2026-11-24 14:41' / '2026-11-29 15:26') in the ▶ lines; state which staff rules of §1 are still in force; replace
«guarde el respaldo del 24» with «download the latest green run and keep one copy outside GitHub»; ask the accountant
whether November's return includes the paper notes from the approved sheets, so that recording them later with real
dates matches what was filed.

**H7 · The plan describes the outside attack vectors in a pushed public commit while the guard is not built
(areas 4, 5).** Plan l. 71 names both vectors and their effect («lo que puede detener la base hasta pagar»); D-071
says the figures were kept out «of this public repository», but the vectors themselves are in it, and `b0ee380` is the
remote-tracking `origin/claude/proveedores`. On Pro with the Spend Cap on the disk also stops autoscaling past 8 GB
(«To autoscale beyond 8 GB, disable the Spend Cap», database-size page), so the exposure exists today. Fix: build the
question-log guard in the first batch (before versions 2–7), not «beside the releases»; make it precondition P2; keep
any further detail out of the repository.

### Medium

**M1 · Logs Ingest is treated as an «announced» quota inferred from other users' reports; it is measurable today
(areas 1, 3).** Logs Ingest is tracked and shown on the Usage page now; billing waits for «a grace period that runs
through the start of 2027», and the Free row reads «1 GB · Not billed — see Exceeding quotas» (logs-ingest page and
its pricing partial). Fix: read it per day (worksheet row 3); treat it as enforceable from January 2027; version 5's
priority follows that number. Supabase's own levers (log settings) are an owner decision, and it advises reducing
rather than disabling logs.

**M2 · The 50/75/90 % alerts have no base and no action (areas 1, 4).** The plan never says whether the percentages
are of the Pro quota (meaningless as a warning for Free) or of the Free quota, nor what to do at each level. The
version 4 estimator would poll logs every 6 hours; Supabase: «Use the Logs Explorer for ad-hoc digging, not scripted
polling» and every query re-scans (logs-query page; Log Query is tracked, not yet enforced). Fix: levels against the
Free quota, as *days of quota* (≥ 45 green, 38–45 look twice a week, < 38 act: reduce or stay/return to Pro); estimator
from one daily window, not every 6 hours. Version 4 is not a precondition for Free.

**M3 · The outage watch's design would hit Google's consumer quotas during an outage (area 2).** Apps Script, consumer
accounts: «Email recipients per day … 100 / day», «Triggers total runtime 90 min / day», and «If you exceed a quota or
limitation, your script throws an exception and execution stops.»
(https://developers.google.com/apps-script/guides/services/quotas). E-54's fix «repeat while down» with two recipients
every 5 minutes reaches 100 recipients in about 4 h 10 min; a run that waits on an unanswered request eats the 90
minutes. Fix: repeat at most hourly while down (48 recipients a day), short fetch timeout, count runtime in the drill.

**M4 · The version 7 publisher's cadence collides with the free tiers it names (areas 2, 4).** Cloudflare Pages Free:
«Builds per month 500» (https://developers.cloudflare.com/pages/platform/limits/); a deploy every 5–10 minutes is
4,320–8,640 a month. Whether a direct-upload deploy counts as a build is not stated on that page. GitHub: «The schedule
event can be delayed … some queued jobs may be dropped» and «The shortest interval you can run scheduled workflows is
once every 5 minutes» (GitHub Docs, events that trigger workflows). Fix: publish only on change, count deploys, and do
not rely on a GitHub schedule for anything time-critical.

**M5 · GitHub's free artifact storage is probably already exceeded and the documents disagree (area 2).** GitHub Free:
artifact storage 500 MB, included compute US$12 a month; «If your account does not have a valid payment method on
file, usage is blocked once you consume the included compute usage»; storage beyond the allowance US$0.25 per
GB-month (https://docs.github.com/en/billing/concepts/product-billing/github-actions). Plan §3.8 estimates 520 MB;
`docs/RESPALDOS.md` l. 414 still says «unos 60 MB de los 500 MB gratis» and «2 000» minutes. Fix: the owner reads
Settings → Billing in GitHub (E-48 already asks); the two-part backup or a 7-day retention brings it under 500 MB;
update RESPALDOS «Costos».

**M6 · «Reproduced ×2» now rests on lost evidence; two dependency rows point at files that do not exist (area 3).**
The prototypes and raw files are gone. E-55 tells the owner to add `respaldo-fotos.yml` from
`ops/backup/repositorio-respaldos/`; that folder has only `comprobar-conexion.yml`, `ensayo-pruebas.yml` and
`respaldo.yml`. E-54's script text is in no file. Fix: relabel every «[reproducido ×2]» whose evidence was a lost
prototype as «reportado el 29–30 nov; se repite al construir»; E-54/E-55 say «to be rebuilt».

**M7 · Production reads during the diagnosis are not reconciled with CLAUDE.md (area 5).** CLAUDE.md l. 11: «Never
connect to, query or change the production Supabase database.» D-071 l. 4113–4115 records anonymous GET/HEAD/OPTIONS
with the public key and a guarded browser letting `GET /rest/v1/` reach production, under «Authorised so far:
diagnosis and read-only verification only». Fix: record who authorised it, when and its exact scope as an exception
to the rule, or label those figures as obtained outside the rule; future readings come from the owner (as the
companion document does).

**M8 · Status lines are outdated after the owner's authorisation of 2026-12-08 (area 3).** Plan l. 5 «Nada está
construido … solo se autorizó diagnosticar», §1 «Qué tendría que autorizar primero», E-53 «not authorised». Fix:
«development, tests and documentation of versions 0–7 authorised on 2026-12-08; publishing, migrations outside a local
test database and any change to production data are not».

**M9 · Fair Use restrictions are not only 402 (areas 1, 3).** Supabase lists «Pausing projects», «Switching databases
to read-only mode», «Disabling new project launches/transfers» and «Responding with a 402 status code for all API
requests» (billing FAQ). Version 1's tests and the guide consider 402, 429, 5xx and silence. Fix: version 1 also
treats a read-only refusal on write (SQLSTATE 25006) as «keep the sale queued», and the watch reports a paused project.

**M10 · Hidden or possible recurring costs not listed together (area 2).** Beyond US$25 per Pro cycle: tax (Supabase's
rollout «begins on May 1, 2026 and completes by June 30, 2026», so the 29 November invoice already shows whether tax
applies; separately, whether the card issuer adds Costa Rican IVA on foreign digital services is for the accountant);
about US$10 a month per further project in a Pro organisation (billing FAQ); Cloudflare R2, which `docs/RESPALDOS.md`
l. 81–82 recommends for the off-site copy and says «Pide una tarjeta» (free within 10 GB-month, per R2 pricing);
GitHub storage beyond 500 MB if a card is on file; the third-party media library holding ten menu photos, the logo and
the film (E-57), whose plan is unknown. No trial was found in the plan. Fix: one «costos posibles» list in the plan,
each with how to keep it at zero.

**M11 · The guide relies on editing time entries in place (area 5, minor).** §3 asks a manager to change «Salida» with
«Editar». This is the app's existing audited correction (approver, reason, «cambiados a mano»), done by staff, not by
the assistant; CLAUDE.md's «corrections are new records» binds new code. Fix: say so in the guide, and make version
6's corrections new records.

### Low

**L1 · Question 4 (separation) does not name the cheapest structural option.** A project in a *separate* Free
organisation would not share the café's quota (the plan only rules out a second project in the same organisation).
It costs US$0 within the two-free-projects limit but adds pausing after a week without activity and a second account
to keep. Fix: name it in plan §3.4 as considered, with why the static publisher was preferred.

**L2 · Every page loads supabase-js 2.49.1 from `cdn.jsdelivr.net` at each load** (`website/*.html` l. 15). A further
outside dependency for continuity, not named in the «why». Fix: one line in D-071; vendoring it is a design decision.

**L3 · The old `tv.html` polls every 45 s (l. 544), not 30 s;** the new TV pages are 30 s (`pantalla-*.html`,
`cada: 30000`). Fix: «TVs every 30 s (old page 45 s)».

**L4 · After the downgrade, logs are kept one day** (pricing: Free «1 day», Pro «7 days»). Fix: the post-downgrade
checks read the Logs Explorer the same day.

**L5 · Free pauses «after 1 week of inactivity»; what counts as activity is not documented.** A closure of more than a
week (holidays) needs a check; the watch's requests may or may not count. Fix: a line in the downgrade traps.

**L6 · The free-project limit interacts with decision 4.** A temporary test project in another Free organisation
uses one of the owner's two active free projects; after the downgrade the café uses the other. Fix: say so in
decision 4.

**L7 · «Una organización nueva no tiene plazo garantizado para el cupo de consultas» (l. 233) has no source.**
Remove or source it.

**L8 · Plain Spanish (area 7).** The plan is accurate but dense: «ingreso» means sign-in in the plan and income for the
accountant reading it (e.g. «reinicia el ingreso»); English UI labels appear without a gloss the first time («Usage»,
«Logs Ingest», «Spend Cap», «Upcoming Invoice»); several sentences carry three facts and two brackets. Fix: «la sesión
(el ingreso a la caja)» on first use; gloss each English label once («Usage, la página de consumo»); one fact per
sentence in §5. Examples: «Pro con tope de gasto también corta al pasar sus cupos, 50 veces mayores» → «En Pro, con
el tope de gasto encendido, Supabase también corta si se pasa un cupo. Esos cupos son 50 veces más grandes.»

**L9 · The «why» list is honest; two of this plan's own faults are missing from it (area 6).** The «3 to 4 cycles» and
the «50 %» repeat the pattern of the «150 MB al mes» estimate (a number with no basis the owner can check), and the
quota table left out the receipts and the dump growth. Fix: add both to D-071's «where this assistant's analysis was
wrong or incomplete».

---

## 4. Figures: what was re-checked, what can no longer be

**Re-checked and correct.**
- Code: tills poll every 5 s (`pos.html` l. 894), kitchen every 4 s (`kitchen.html` l. 128), new TVs every 30 s; the
  Menu Manager caps uploads at 8 MB and sets no `cacheControl` (`admin.html` l. 936, 940); the Pantallas uploader
  reduces to 1600 px JPEG 0.82 (`pantallas.js` l. 1767, 1838); the backup downloads every object each night and fails
  the whole run after the restore test, before packing (`backup.sh` l. 319–352); nightly at 08:17 UTC, artifacts 14
  days (`respaldo.yml`); auth-js 2.68.0 retries only 502/503/504 (`fetch.js` l. 19) and removes the session otherwise;
  `pos_record_sale` answers `already`/`other_lines` (0031 l. 298); `acct_post_days` refuses ranges over 92 days
  (0028 l. 169); notes up to 200 characters (0031 l. 278); «Ajuste tardío del …» (0013 l. 383); cash tenders refused
  after 14 days of the sale's time (0010 l. 158); no page uses Realtime or Edge Functions.
- Tool and test: `recuperacion-interrupcion.sql` is v3, begins with `set transaction read only`, finds silences over 18
  hours, has four ▶ lines; its window default is 14 days (H6).
- Arithmetic: 146 views (5,000 MB ÷ 34.2 MB), 87 % (29.9 ÷ 34.2), 1.04 GB (34.5 MB × 30), 15 % (0.75 ÷ 5), 1.16 GB
  (0.50 + 0.21 + 0.31 + 0.12 + 0.02), 0.28/2.5 GB dump, 77–115 MB a year at 150 sales a day. The 3.8–5.7 years
  implies a starting size of about 63 MB, not stated.
- Provider facts (re-fetched): Free 5 GB + 5 GB egress, 500 MB database, 1 GB storage, 1 GB Logs Ingest, pausing after
  a week, two active free projects; Pro «from $25», 7-day logs, 7 daily backups; restriction lifted at the next cycle
  or on upgrade; «multiple billing cycles»; Fair Use applied to all projects; GitHub Pages 100 GB soft, 1 GB site, not
  for an «online business»; scheduled workflows disabled after 60 days only «in a public repository».

**Wrong or needing correction.** «reinicia el ingreso» (H3); «termina hacia el 29 de diciembre» (H2); «Archivos … más
de 20 veces» (H4); «0,3–1,8 GB tras los cambios» (H5); «unos 60 MB de los 500 MB» in RESPALDOS (M5); «TVs every 30 s»
for the old page (L3).

**Can no longer be re-checked (raw files and prototypes lost).** The 29 November production measurements (37 files,
34.2 MB, the 13 PNG and their dates, 6,596-byte read, ~990 bytes of headers, the 402 timings) — the owner can
re-read the file count and bytes with `production-snapshot.sql` (`storage_fingerprint`, `storage_buckets`). Every
prototype figure: 2.73 → 0.31 MB, 30–42 KB thumbnails, 29.4 → 1–2 MB, 28 → 5–10 MB, «1.6 times heavier», 7.8 s and
63 s, «within 1 s after a restart», three simulated days, 23 MB a month for new photos, 520 MB and 110–230 MB of
GitHub storage, 27 backup tests, 10,000 PINs in 30 s, 1.4–2.1 kB per sale, 2.4 MB + 1.5 kB per sale, 5/20 MB a night,
1.9–3.6 GB of logs (also inferred from other users), 6,300 desktop visits for the film (the film is not in the
repository). The companion document replaces the ones that matter for Free with the owner's own readings.

---

## 5. Order and dependencies (area 4)

Recommended order, with what each unblocks:

1. Version 0 with the accountant, bounded by November's IVA return (H6).
2. The question-log guard (H7) and version 1 (P1, P2): both prerequisites for any Free attempt.
3. The two-part backup (P3), before version 2's photo button (as the plan says) and before the measurement window,
   because it changes the nightly egress.
4. The outage watch with the quota fixes of M3 (P4).
5. Version 2. Then the 14-day window starts.
6. Versions 3, 5 and the backup redesign only if their worksheet rows fail; version 4 shortens the check interval;
   versions 6 and 7 are independent of Free (6 regulated, OFF; 7 hardening).

The plan's dependencies otherwise hold (version 2 before 3; the backup before the photo button; version 6 behind the
accountant). Its criterion 6 («vigía y alertas probados») should keep the watch and drop the usage alerts.

---

## 6. Proposed replacement texts (for the orchestrator to file)

**E-56 (DEPENDENCIES), status column:** «OPEN · replaced 2026-12-08 by the measured rule of
`VOLVER-AL-PLAN-GRATUITO.md`: P1 version 1 on every till; P2 no anonymous write can fill the disk; P3 own backup green
14 nights, restore-tested, one copy outside GitHub; P4 watch drilled, second Owner/Admin, card valid; then 14
consecutive days after the last consumption change in which every flow quota lasts ≥ 45 days at the worst day ×
season factor and every level stays ≤ 80 % after 12 months of growth, disk ≤ 1 GB; downgrade in place two evenings
before a renewal if the cycle's accumulated usage is ≤ 80 % of each Free quota, else the first evening after it. No
fixed number of cycles.»

**D-071, after «The plan proposed»:** «Corrected 2026-12-08 by the independent review: the «3 to 4 cycles» was a build
schedule plus a full proof cycle without technical basis; the 50 % margin had no derivation; the transfer route is
dropped (no undo, credits stay in the source organisation, a Free organisation has no billing records); the quota
table missed the 2 GB disk, the averaged database and storage quotas, the receipts bucket and the dump's growth.»

**E-58 (support questions), add:** «whether the usage counters of the current cycle restart at a plan change, and
whether the Free quota of a cycle that started on Pro is prorated».
