"""Canopy OS rehearsal · compare the read-only checks taken before and after the migrations.
python3 compare.py <out-dir> after|day-after|reset [fixture]     (exit 1 on any unexpected difference)
  after      the main copy: snapshot and consistency before -> after the migrations, release check. The switches (every
             setting, the confirmations given) are compared before -> after too: a copy from before the launch must get
             every regulated one at its safe value from the migrations; a copy of production after the launch keeps the
             owner's own choices (reported, never flagged) and only a change inside the window is a difference
  day-after  the main copy after a day of work on the old and the new pages
  reset      the copy that went through the one-time reset (run.sh step 10, reset-*.json; the owner's "Ensayo en pruebas"
             with reinicio = si, plain names): the reset kept what it must and cleared the rest, then the migrations
             changed nothing of what was left. With 'fixture' (the seeded copy of run.sh step 10) every cleared table
             must also have had rows, so the rehearsal proves the clearing of each one; on a copy of production a table
             the café never wrote to is reported by name, not a difference (tests/rehearsal/compare-selftest.py checks both)"""
import json
import os
import sys

# a misspelled mode or flag must never run the lenient branch by accident: anything but the three modes, and 'fixture' only
# with reset, stops here with the usage above
if len(sys.argv) not in (3, 4) or sys.argv[2] not in ('after', 'day-after', 'reset') or (len(sys.argv) == 4 and (sys.argv[2], sys.argv[3]) != ('reset', 'fixture')):
    sys.exit(__doc__)
out, mode = sys.argv[1], sys.argv[2]
load = lambda n: json.load(open(os.path.join(out, n)))
errors = []
MIGRATIONS = len([f for f in os.listdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../supabase/migrations')) if f.endswith('.sql')])


def check(cond, msg):
    if not cond:
        errors.append(msg)


# what may run without signing in, and the signed-in functions that need no account check (all reviewed: menu,
# room orders, schema version, small helpers used inside triggers and rules; docs/DECISIONS.md D-022, D-023; 0036: what
# the customer TVs read, pantalla_datos, read only, no table open to visitors; 0044: their stamp, pantalla_sello, md5 only;
# 0047: the public site's six fixed-shape reads, sitio_*, only what the public pages already show, D-081, test 620)
OPEN_POLICIES = {
    'app_settings · settings read · SELECT · anon,authenticated', 'board_group_slides · group slides read · SELECT · anon,authenticated',
    'board_settings · board settings read · SELECT · anon,authenticated', 'chat_questions · visitors can ask · INSERT · anon,authenticated',
    'locations · locations read · SELECT · authenticated', 'menu_categories · menu categories read · SELECT · anon,authenticated',
    'menu_items · menu items read · SELECT · anon,authenticated', 'objects · menu photos read · SELECT · anon,authenticated',
    'order_items · order items read · SELECT · authenticated', 'order_part_lines · part lines read · SELECT · authenticated',
    'tax_rates · tax rates read · SELECT · authenticated'}
ANON_DEFINER = ['canopy_schema_version', 'order_status', 'pantalla_datos', 'pantalla_sello', 'place_room_order', 'room_lookup',
                'sitio_menu', 'sitio_menu_habitacion', 'sitio_pantalla', 'sitio_publicacion', 'sitio_tablero', 'sitio_vivo']
# the one-time reset (supabase/tools/reinicio-operativo.sql, D-038): the original tables it clears, the ones it keeps byte
# for byte, and the two it writes (every stock item's on_hand to 0, one line in the log)
CLEARED = ('order_part_lines', 'tab_adds', 'order_items', 'orders', 'discount_approvals', 'register_days', 'time_entries', 'stock_moves',
           'purchase_lines', 'purchase_orders', 'access_unlocks', 'sales_unlocks', 'inventory_unlocks', 'chat_questions')
PRESERVED = ('menu_categories', 'menu_items', 'recipes', 'vendors', 'staff', 'app_accounts', 'app_settings', 'board_settings', 'board_group_slides', 'rooms')
# cleared tables that ops/backup/repositorio-respaldos/anonimizar.sql empties before a copy leaves the job (unlock tokens open
# things: they never leave production), so on the owner's anonymized copy they are always empty before the reset; 0038's
# tills registered for discounts (sign-in ids and device-key hashes) are emptied the same way, and so are 0039's «Recibe en
# este aparato» sessions (token hashes, sign-in ids, PIN fingerprints)
ANON_EMPTIED = ('access_unlocks', 'sales_unlocks', 'inventory_unlocks', 'discount_tills', 'work_sessions', 'staff_pin_changes')
# consistency-check.sql's Proveedores checks (0039/0040), each 0 on a sound copy: on the seeded copy after a day of work on the
# old inventory page and the new one (tests/rehearsal/after-window.sql 5b). Not in 'after' mode: production's own history
# before the window (a purchase booked at cost 0 by an old page, say) is reported by the tool, not made a difference here
PROVEEDORES = ('receipts_total_vs_moves', 'sinpe_payments_without_reference', 'payments_applied_above_amount', 'advances_ledger_vs_unapplied',
               'vendors_unapplied_with_open_invoices', 'advances_unapplied_over_30_days', 'purchase_moves_at_zero_cost',
               'posted_days_with_purchases_not_posted', 'proveedores_dangling_references')
rows = lambda fp: int(fp.split(':')[0])   # a data fingerprint is 'rows:md5 of every original column'
# every setting the migrations define and the value each one has until the owner or the accountant decides otherwise
# (CLAUDE.md: prices as today, no automatic books, no e-invoices, no payroll rule, no receipt photos, operators not enforced,
# the exchange rate as today, no first day of the books). The migrations may create them at these values; only setting_set
# and compliance_confirm, by the owner with the phone code, may change them. A setting a migration adds must be declared here
# with its safe value: the comparison refuses one it does not know, so no switch is ever accepted unseen
SAFE = {'price_mode': 'inclusive', 'ledger_auto_post': False, 'einvoice_mode': 'off', 'payroll_renta_withhold': False,
        'payroll_accrue_aguinaldo': False, 'operator_mode': 'off', 'expense_receipt_photos': False, 'fx_rate_kind': 'buy',
        'ledger_start_date': '',
        # 0038: the old free discount window stays on until the owner turns it off at the end of the activation (older
        # pages and queued sales keep working); Guía Turista stays off until the accountant confirms its IVA (A-13)
        'pos_free_discount': 'on', 'pos_discount_guia': 'off',
        # 0045: the quiet rhythm of tills and kitchen ships off (D-078), and version 5's own off switch ships on (the
        # one-call read as 0045 leaves it; «off» is the owner's way back during service, D-080); 0046: punches kept on
        # the tablet ship off until the accountant answers A-17 (D-079)
        'consultas_quieto': 'off', 'consultas_en_vivo': 'on', 'clock_offline': 'off'}


def migrated(sb, sa, cb, ca, rc):
    """the migrations changed nothing that existed and left the structure, the security and the switches as expected:
    sb/sa the snapshots before and after them, cb/ca the consistency checks, rc the release check; returns what to print"""
    check(sa['migrations_applied'] == list(range(MIGRATIONS)), f"migrations applied: {sa['migrations_applied']}")
    sc, sb_sc = sa['schema'], sb['schema']
    # production may differ from the repository before the window (found by the snapshot, e.g. a function body or an
    # extra column): that is allowed only if the migrations leave it exactly as it was; anything new is an error
    for k in ('functions_unknown', 'functions_changed'):
        new = sorted(set(sc[k]) - set(sb_sc[k]))
        check(not new, f'{k} after the migrations (not there before): {new}')
    for k in ('tables_missing', 'live_pages_rpc_missing'):
        check(sc[k] == [], f'{k}: {sc[k]}')
    # over the tables different before or after, so drift that disappears is reported here too
    db, da = sb_sc['tables_columns_differ'], sc['tables_columns_differ']
    moved = {t: da.get(t) for t in sorted(set(db) | set(da)) if db.get(t) != da.get(t)}
    check(not moved, f"original tables changed type or lost columns: {moved}")
    # the original tables' triggers: what differed before (production drift) must still differ the same way
    check(sc.get('triggers_differ', {}) == sb_sc.get('triggers_differ', {}),
          f"triggers on the original tables changed: {sb_sc.get('triggers_differ')} -> {sc.get('triggers_differ')}")
    drift = sorted(set(sb_sc['functions_changed']) | set(sb_sc['functions_unknown'])) + sorted(sb_sc['tables_columns_differ']) + \
            [f'trigger {k}: {t}' for k, ts in sorted(sb_sc.get('triggers_differ', {}).items()) for t in ts]
    sec = sa['security']
    check(sec['tables_without_rls'] == [], f"tables without RLS: {sec['tables_without_rls']}")
    extra = sorted(set(sec['policies_without_account_check']) - OPEN_POLICIES)
    check(not extra, f'open rules not reviewed: {extra}')
    # the data that existed before: every original column of every original table, byte for byte
    fb, fa = sb['data_fingerprint'], sa['data_fingerprint']
    for t in sorted(fb):
        check(fa.get(t) == fb[t], f'data changed in {t}: {fb[t]} -> {fa.get(t)}')
    check(sb['storage_fingerprint'] == sa['storage_fingerprint'], 'storage listing changed')
    # business invariants
    for k, v in cb['kept'].items():
        check(ca['kept'].get(k) == v, f'kept.{k}: {v} -> {ca["kept"].get(k)}')
    for k, v in cb['problems'].items():
        check(ca['problems'].get(k) == v, f'problems.{k}: {v} -> {ca["problems"].get(k)}')
    af = ca['after']
    for k in ('ledger_unbalanced', 'receipt_numbers_repeated', 'paid_orders_without_business_date', 'rows_without_location'):
        check(af.get(k) == '0', f'after.{k} = {af.get(k)}')
    check(rc['functions_missing'] == [], f"functions the pages need: {rc['functions_missing']}")
    check(rc['anon_can_run'] == ANON_DEFINER, f"anonymous visitors can run: {rc['anon_can_run']}")
    check(rc['tables_without_rls'] == [], 'release check: tables without RLS')
    check(rc['ledger']['unbalanced'] == 0, 'release check: ledger unbalanced')
    # a copy of production from before the launch (no migration yet) gets every setting and the Storage pieces of
    # 0015/0025 from the migrations run here; a copy of production after the launch (D-040) already had migrations: its
    # operational switches are the owner's own choices (operator_mode 'record' since 2026-10-15) and its Storage lives
    # outside the copied schemas (public, canopy, acct), so the Storage checks belong to production's own release check
    fresh = not isinstance(sb.get('migrations_applied'), list)
    # the switches: every setting's effective value and the confirmations given, read by the snapshot before and after
    # the window ('switches': null before 0008) and by the release check after it; the two readings of "after" must agree
    st, cf = rc['settings'], rc['confirmations']
    wb, wa = sb.get('switches') or {'settings': {}, 'confirmations': {}}, sa.get('switches')
    check(wa is not None and wa['settings'] == st and sorted(wa['confirmations']) == sorted(c['key'] for c in cf),
          f"the snapshot and the release check read the switches differently after the window: settings {wa and wa['settings']} vs {st}; "
          f"confirmations {wa and sorted(wa['confirmations'])} vs {sorted(c['key'] for c in cf)}")
    own, conf = {}, {}
    if fresh:
        # a copy from before the launch: the migrations run here created every setting, so each regulated one must be at
        # its safe value, and nobody's confirmation may be recorded on their behalf
        for k, v in SAFE.items():
            check(st.get(k) == v, f'setting {k} should be {v!r} after the window, is {st.get(k)!r}')
        undeclared = sorted(set(st) - set(SAFE))
        check(not undeclared, f'settings without a declared safe value (add them to SAFE in compare.py): {undeclared}')
        check(cf == [], f"no confirmation may exist before the owner/accountant gives it: {cf}")
    else:
        # a copy of production after the launch (D-040): its switches are the owner's own choices, made with the phone code
        # (setting_set, compliance_confirm; both logged) — 2026-10-26 the real copy had the books on and the chart of accounts
        # approved. They are kept and reported, never flagged; a difference is only what the window itself changed: a setting
        # with another value, a setting new in the window not at its declared safe value (or without one), a confirmation
        # that appeared (nobody is confirmed on their behalf), disappeared (approvals are never deleted) or changed its date
        # (compliance_confirm rewrites an existing key: a rewrite in the window is as unauthorized as a new one)
        bs, ba = wb['settings'], (wa or {}).get('settings', {})
        for k in sorted(set(bs) | set(ba)):
            if k in bs:
                check(ba.get(k) == bs[k], f'the window changed the setting {k}: {bs[k]!r} -> {ba.get(k)!r} (production\'s own value must stay)')
            elif k in SAFE:
                check(ba[k] == SAFE[k], f'setting {k}, new in the window, should be {SAFE[k]!r}, is {ba[k]!r}')
            else:
                check(False, f'setting {k}, new in the window, has no declared safe value (add it to SAFE in compare.py), is {ba[k]!r}')
        bc, ac = wb['confirmations'], (wa or {}).get('confirmations', {})
        appeared, gone = sorted(set(ac) - set(bc)), sorted(set(bc) - set(ac))
        redated = [(k, bc[k], ac[k]) for k in sorted(set(bc) & set(ac)) if bc[k] != ac[k]]
        check(not appeared, f'a confirmation appeared in the window (nobody is confirmed on their behalf): {appeared}')
        check(not gone, f'a confirmation disappeared in the window (approvals are never deleted): {gone}')
        check(not redated, f'a confirmation was rewritten in the window (its date changed): {redated}')
        own = {k: v for k, v in sorted(ba.items()) if k in SAFE and v != SAFE[k]}
        conf = dict(sorted(ac.items()))
    if fresh:
        # Storage: the receipts bucket and its two rules (0015), the upload rule of 0025; the menu photos rules are
        # listed by the release check only where the menu-photos bucket exists (a staging project never gets it)
        check(rc['storage_buckets_missing'] == [], f"storage buckets missing: {rc['storage_buckets_missing']}")
        check(rc['storage_policies_missing'] == [], f"storage rules missing: {rc['storage_policies_missing']}")
        check(rc['receipt_upload_rule_current'] is True, f"receipt upload rule current: {rc['receipt_upload_rule_current']}")
    return dict(drift=drift, tables=len(fb), checks=len(cb['kept']), open_rules=len(sec['policies_without_account_check']),
                functions=sc['functions_by_version'], rc=rc, rights=sb.get('storage_rights') or {}, af=af, fresh=fresh,
                had=sb.get('migrations_applied'), own=own, conf=conf)


def report(r):
    if r['drift']:
        print(f"    already different from the repository before the window, left as it was: {', '.join(r['drift'])}")
    print(f"    unchanged: {r['tables']} original tables (every original column, md5), {r['checks']} business checks; "
          f"open rules {r['open_rules']} (all reviewed); functions: {r['functions']}")
    if r['fresh']:
        print(f"    storage: receipts bucket and rules in place, upload rule current; menu photos bucket "
              f"{'and its rules present' if r['rc']['menu_photos_bucket'] else 'absent (not checked)'}")
    else:
        had = r['had'] or []
        print(f"    the copy already had migrations {had[0]:04d}-{had[-1]:04d} (production after the launch): its switches are "
              f"production's own and its Storage is not in the copy (production's release-check.sql judges it)" if had else
              "    the copy already had the migration table, empty")
        # what production itself has decided, kept exactly as it was: the switches away from their safe value and the
        # confirmations given (key and date); the window changed none of them, or the comparison would have stopped above
        print("    production's own switches, unchanged by the window: " + (', '.join(f'{k} {v!r}' for k, v in r['own'].items()) or 'every regulated one at its safe value')
              + '; confirmations: ' + (', '.join(f'{k} ({d})' for k, d in r['conf'].items()) or 'none yet'))
    # on a staging project these are Supabase's real rights: compare them with production's (follow-up query);
    # expected in production: can_insert_buckets true, member_of_storage_owner false, policy_grants_storage_objects true
    print(f"    rights of this account in Storage: " + ', '.join(f'{k} {r["rights"].get(k)}' for k in
          ('can_insert_buckets', 'member_of_storage_owner', 'policy_grants_storage_objects')))
    if r['af'].get('orders_business_date_not_sale_day') not in (None, '0'):
        print(f"    note: {r['af']['orders_business_date_not_sale_day']} sales belong to another business day than their clock time (bills paid later, by design)")


if mode == 'after':
    r = migrated(load('snapshot-before.json'), load('snapshot-after.json'), load('consistency-before.json'), load('consistency-after.json'), load('release-check.json'))
    if not errors:
        report(r)
elif mode == 'day-after':
    before_c, cd = load('consistency-before.json'), load('consistency-day-after.json')
    for k, v in before_c['problems'].items():
        check(cd['problems'].get(k) == v, f'after a day of work, problems.{k}: {v} -> {cd["problems"].get(k)}')
    af = cd['after']
    for k in ('ledger_unbalanced', 'receipt_numbers_repeated', 'paid_orders_without_business_date', 'rows_without_location'):
        check(af.get(k) == '0', f'after a day of work, after.{k} = {af.get(k)}')
    # 0039/0040: every Proveedores check of the owner's tool reads 0 (a copy migrated before 0039 has none of them)
    prov = [k for k in PROVEEDORES if k in af]
    check(prov in ([], list(PROVEEDORES)), f'after a day of work, only some Proveedores checks are reported: {prov}')
    for k in prov:
        check(af[k] == '0', f'after a day of work, after.{k} = {af[k]}')
    # 4 sales (an offline one from before the window, an old page's, a new page's, a room order) and 3 with discounts (0038:
    # the old window's, its queued sale after the switch is turned off, a late category sale)
    check(cd['kept']['orders'] == before_c['kept']['orders'] + 7, f"orders: {before_c['kept']['orders']} + 7 new -> {cd['kept']['orders']}")
    if not errors:
        print('    old pages, an offline sale from before the window, new pages, discounts old and new (switch off and on), room order, stock, register close: all recorded; no new problems'
              + (f'; Proveedores: the old page\'s orders (one paid by bank while a payment waits unapplied, one by the drawer documented by the new invoice), '
                 f'the new path received on shift and paid by SINPE; its {len(prov)} checks at 0' if prov else ''))
else:
    # before the reset (today's schema, the test period's history) -> right after it (today's schema, empty café) -> after the migrations
    # run.sh step 10 shares one folder with the main copy and prefixes its files 'reset-'; the owner's rehearsal (ensayo.sh
    # with REINICIO=si, and run.sh's own run of it) has a folder of its own and writes the plain names
    pre = 'reset-' if os.path.exists(os.path.join(out, 'reset-snapshot-before.json')) else ''
    # 'fixture' (run.sh step 10, on the seeded copy): every cleared table must have had rows, so the rehearsal proves that
    # each one is cleared. Without it (the owner's run on the anonymized copy of production, run.sh's run of ensayo.sh): a
    # table the café never wrote to is empty before the reset and stays empty; that is production's history, reported by
    # name, never a difference. 2026-10-14, the first run on the real copy stopped only here: no bill of the test period had
    # been split by item, so order_part_lines had no row to clear (the reset itself had cleared the 14 tables, kept the 13
    # preserved ones identical, and 0000-0029 had run after it)
    fixture = len(sys.argv) == 4
    s0, s1, s2 = load(f'{pre}snapshot-before.json'), load(f'{pre}snapshot-after-reset.json'), load(f'{pre}snapshot-after.json')
    c0, c1, c2 = load(f'{pre}consistency-before.json'), load(f'{pre}consistency-after-reset.json'), load(f'{pre}consistency-after.json')
    f0, f1 = s0['data_fingerprint'], s1['data_fingerprint']
    check(s1['migrations_applied'] == 'none: 0000 not applied', f"the reset ran on a migrated database: {s1['migrations_applied']}")
    # the reset's lists and the snapshot's original tables are the same 26: a table one of them forgets is caught here
    expected = set(CLEARED) | set(PRESERVED) | {'stock_items', 'audit_log'}
    if not (set(f0) == set(f1) == expected):
        # the checks below index every table by name: they would crash before the differences are printed, so stop here
        errors.append(f"the original tables are not the reset's {len(CLEARED)} cleared + {len(PRESERVED) + 2} kept: {sorted(set(f0) ^ expected) or sorted(set(f1) ^ expected)}")
        for e in errors:
            print('    DIFFERENCE:', e)
        sys.exit(1)
    # the reset refuses a café with nothing to clear (no sale, register day, shift or stock move): a copy like that is not production's
    check(any(rows(f0[t]) > 0 for t in ('orders', 'register_days', 'stock_moves', 'time_entries')),
          'nothing to clear in the copy: no sales, register days, shifts or stock moves before the reset (the reset should have refused)')
    empty = [t for t in CLEARED if rows(f0[t]) == 0]
    for t in empty:
        check(not fixture, f'{t} had nothing to clear in the rehearsal: {f0[t]} (seed-legacy.sql must give the reset a row in every cleared table)')
    for t in CLEARED:
        check(f1[t] == '0:-', f'{t} not cleared: {f1[t]}')
    for t in PRESERVED:
        check(f1[t] == f0[t], f'the reset changed {t}: {f0[t]} -> {f1[t]}')
    check(rows(f1['stock_items']) == rows(f0['stock_items']) > 0, f"stock items: {f0['stock_items']} -> {f1['stock_items']}")
    check(rows(f1['audit_log']) == rows(f0['audit_log']) + 1, f"the log should have one line more: {f0['audit_log']} -> {f1['audit_log']}")
    k0, k1 = c0['kept'], c1['kept']
    for k in ('orders', 'orders_paid_not_voided', 'orders_open_bills', 'orders_voided', 'items', 'bill_parts', 'part_lines', 'register_days',
              'stock_moves', 'purchase_orders', 'time_entries'):
        check(k1[k] == 0, f'after the reset kept.{k} should be 0, is {k1[k]}')
    for k in ('stock_items', 'staff', 'staff_md5', 'logins', 'menu_md5'):
        check(k1[k] == k0[k], f'the reset changed kept.{k}: {k0[k]} -> {k1[k]}')
    check(k1['audit_log'] == k0['audit_log'] + 1, f"kept.audit_log: {k0['audit_log']} -> {k1['audit_log']}")
    for k, v in c1['problems'].items():
        check(v == 0, f'after the reset problems.{k} should be 0, is {v}')
    # then the migrations, checked exactly as on the main copy, against the state right after the reset
    r = migrated(s1, s2, c1, c2, load(f'{pre}release-check.json'))
    if not errors:
        # how many cleared tables had rows and, by name, the ones that had none: the café never wrote to them (nothing to
        # clear is not a difference), or anonimizar.sql emptied them before the copy left the job
        notes = []
        never, tokens = sorted(t for t in empty if t not in ANON_EMPTIED), sorted(t for t in empty if t in ANON_EMPTIED)
        if never:
            notes.append(f"{', '.join(never)}: no rows in the copy of production, nothing to clear")
        if tokens:
            notes.append(f"{', '.join(tokens)}: unlock tokens, emptied by anonimizar.sql before the copy left the job")
        print(f"    reset: {len(CLEARED)} tables cleared ({len(CLEARED) - len(empty)} had rows{''.join('; ' + n for n in notes)}), "
              f"{len(PRESERVED)} kept byte for byte, {rows(f1['stock_items'])} stock items at zero, {rows(f1['audit_log'])} log lines (one new); then the migrations:")
        report(r)

for e in errors:
    print('    DIFFERENCE:', e)
sys.exit(1 if errors else 0)
