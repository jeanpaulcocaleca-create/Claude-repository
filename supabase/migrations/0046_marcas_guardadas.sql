-- =====================================================================================================
-- Canopy OS · migración 0046 · Marcas guardadas en la tableta (versión 6 del plan del corte de noviembre; sale APAGADA)
-- Pegar TODO en Supabase → SQL Editor → New query → Run. Requiere: 0045. Una sola transacción.
--
-- Qué hace (D-079, docs/ACTIVACION-MARCAS-GUARDADAS.md)
--   * Un interruptor «Marcas guardadas en la tableta» (`clock_offline`: off, note u hours), APAGADO (también cada vez que
--     se aplica la 0046). Solo el dueño, con el código del teléfono, lo cambia (Inicio → Ajustes del sistema), y solo lo
--     enciende después de anotar la confirmación del contador (`clock_offline_rules`: quién, dónde está escrita y la
--     fecha; sin la fecha funciona como apagado). Apagarlo se puede siempre.
--   * Apagado: nada cambia. La tableta no guarda marcas; la marca que no llega va a la hoja de papel (versión 1).
--     reloj_guardada_subir no guarda nada, reloj_marcar es exactamente clock_punch y aprobar una marca guardada que ya
--     estaba se niega (rechazarla se puede siempre).
--   * Encendido: la marca que no llega al servidor queda en la tableta y sube después (reloj_guardada_subir) a una tabla
--     aparte (clock_kept_punches) con la hora de la tableta, la hora de llegada y la diferencia de relojes, marcada para
--     revisión. NUNCA entra en las horas, la aprobación del período ni la planilla mientras un encargado no la apruebe.
--     La misma marca subida dos veces responde «ya estaba» (su número lo pone la tableta). Tope: 4 marcas de la tableta
--     por persona y día; las de más quedan anotadas con la marca «tope» y nunca se aprueban; con 12 ya no se guarda nada
--     más de esa persona ese día (una marca con PIN no tiene tope). Un reloj de tableta desfasado más de 5 minutos queda
--     marcado («reloj»); una marca a menos de 10 minutos de la misma marca ya registrada en el sistema queda marcada
--     «duplicada».
--   * Cada persona confirma después sus marcas guardadas con su propio PIN (reloj_guardada_confirmar: «es mía» o «no es
--     mía»). Una marca con PIN (reloj_marcar) es clock_punch salvo en tres casos: si la última marca guardada de la
--     persona es una entrada de menos de 16 horas, la marca con PIN es su salida y queda guardada con ella, con la hora
--     del servidor y ya confirmada; si su turno del sistema sigue abierto pero después de su inicio hay una salida
--     guardada, la marca con PIN queda guardada como su entrada (hora del servidor, ya confirmada) y el turno viejo
--     sigue abierto hasta que se revise su salida guardada: la 0046 nunca deja dos turnos abiertos de una persona ni
--     cierra el viejo con horas equivocadas (revisión de integración 2026-12-09: abría un turno nuevo, y la Caja o la
--     marca siguiente cerraban después el viejo con horas que se cruzaban); y si esa última marca guardada vino de la
--     tableta y la persona no dijo si es suya, el reloj le pregunta primero («¿es suya?»).
--   * Un encargado con su PIN (nunca para sí mismo) o el dueño con el código aprueba o rechaza, de a una o varias a la vez
--     (reloj_guardadas_revisar; rechazar pide motivo). Solo se aprueba lo confirmado por la persona, sin marcas de
--     alerta, en pareja entrada–salida con su vecina inmediata (o la salida que le falta a su turno abierto), de 16 horas
--     o menos y sin cruzarse con otro turno (ni con uno abierto: primero se revisa su salida): nunca las mismas horas
--     dos veces; y solo lo que la lista mostraba: la página manda lo que mostró de cada marca y, si al aprobar ya no es
--     eso (otro aparato rechazó o aprobó algo entretanto), no se aprueba («cambio»). Rechazar la salida guardada de un
--     turno que sigue abierto lo dice: ese turno se cierra a mano en Horas. Con «hours», aprobar crea un turno NUEVO o
--     pone la salida que faltaba (lo mismo que
--     hace una marca normal; ninguna hora ya registrada cambia); con «note», queda solo como nota y no suma horas, salvo
--     lo marcado con PIN en el reloj. Cada marca se decide una sola vez (dos índices únicos lo aseguran).
--   * Lecturas: reloj_guardadas_estado (la tableta), reloj_guardadas_lista (el encargado, con las áreas del dueño
--     abiertas), reloj_guardadas_periodo (Contabilidad › Planilla: lo pendiente se lista y nunca bloquea; un turno abierto
--     cuya salida es una marca guardada se nombra, porque un turno abierto sigue impidiendo la aprobación, como siempre).
-- Qué NO cambia: ninguna función, regla, permiso ni registro existente. clock_punch, timesheet, timesheet_approve y
--   payroll_prepare quedan iguales: una marca guardada sin aprobar no está en time_entries y por eso no cuenta; la
--   aprobación del período nunca la espera.
-- Qué cambia para el personal: nada hasta que se publiquen las páginas y el dueño encienda el interruptor.
-- Cuándo: después de la 0045, fuera del horario de atención; no detiene ventas.
-- Reversión: supabase/tools/reversion-0046.sql (apaga el interruptor y quita las funciones; las tablas y lo registrado
--   quedan; los turnos creados al aprobar siguen siendo turnos).
-- =====================================================================================================
select canopy.migration_begin(46, 'marcas_guardadas');
set local lock_timeout = '8s';

-- 1) the switch: a setting of the existing kind (0008), off, guarded by the accountant's confirmation ----------------
insert into canopy.setting_defs (key, kind, choices, default_value, guard, description) values
  ('clock_offline', 'choice', '{off,note,hours}', '"off"', 'clock_offline_rules',
   'Marcas guardadas en la tableta (versión 6): off = la marca que no llega va a la hoja de papel; note = queda guardada y, aprobada por un encargado, es solo una nota; hours = aprobada por un encargado, suma horas. Se enciende solo con la confirmación del contador (A-17).')
on conflict (key) do update set kind = excluded.kind, choices = excluded.choices, default_value = excluded.default_value,
                                guard = excluded.guard, description = excluded.description;
-- it starts OFF every time the 0046 is applied, also when it was set by hand after reversion-0046.sql (a setting, not a
-- business record; the log says how it was)
insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
  select 'setting_change', null, 'migración 0046', s.key, s.key || ': ' || (s.value #>> '{}') || ' → off (al aplicar la 0046)',
         jsonb_build_object('before', s.value, 'after', '"off"'::jsonb, 'migracion', 46)
    from public.settings s where s.key = 'clock_offline' and s.value <> '"off"'::jsonb;
update public.settings set value = '"off"'::jsonb, updated_at = now(), updated_by = 'migración 0046'
 where key = 'clock_offline' and value <> '"off"'::jsonb;

-- 2) the kept punches and their reviews: never edited, never deleted ----------------------------------------------------
create table if not exists public.clock_kept_punches (
  id          uuid primary key,              -- the tablet's own number for the punch: the same punch sent twice is one
  staff_id    uuid not null,                 -- public.staff.id (no foreign key: a record outlives a person)
  staff_name  text not null,
  kind        text not null check (kind in ('in', 'out')),
  device_at   timestamptz not null,          -- the tablet's time when the person punched
  device_now  timestamptz,                   -- the tablet's time when it sent the punch (null: not sent)
  arrived_at  timestamptz not null default now(),   -- the server's time when it arrived
  skew_s      int,                           -- server minus tablet when it arrived, in seconds (null: unknown)
  flags       text[] not null default '{}',  -- tope, reloj, futura, antigua, duplicada, inactiva
  via         text not null default 'tableta' check (via in ('tableta', 'pin')),   -- kept by the tablet, or a punch with a PIN kept with them
  station     text,                          -- the device's name
  login_id    uuid default auth.uid(),       -- the sign-in that sent it
  session_id  text,
  reason      text                           -- why the tablet kept it (no connection, a refusal, no answer)
);
create index if not exists clock_kept_punches_staff_idx on public.clock_kept_punches (staff_id, device_at);

create table if not exists public.clock_kept_reviews (
  id          uuid primary key default gen_random_uuid(),
  punch_id    uuid not null references public.clock_kept_punches (id),
  action      text not null check (action in ('confirmada', 'negada', 'aprobada', 'rechazada')),
  by_staff_id uuid,                          -- the person (confirmada, negada) or the manager (aprobada, rechazada); null: the owner's login
  by_name     text not null,
  at          timestamptz not null default now(),
  reason      text,
  mode        text,                          -- the switch as it was (off, note, hours)
  counted     boolean not null default false,   -- this approval made hours
  entry_id    uuid,                          -- the shift it made (a new public.time_entries row) or closed
  entry_was   text check (entry_was in ('nuevo', 'salida')),
  station     text,
  login_id    uuid default auth.uid()
);
-- one word from the person and one decision from a manager per punch: a punch is never approved twice
create unique index if not exists clock_kept_reviews_person_uq on public.clock_kept_reviews (punch_id) where action in ('confirmada', 'negada');
create unique index if not exists clock_kept_reviews_final_uq on public.clock_kept_reviews (punch_id) where action in ('aprobada', 'rechazada');
create index if not exists clock_kept_reviews_entry_idx on public.clock_kept_reviews (entry_id) where entry_id is not null;

do $$ declare t text; begin
  foreach t in array array['clock_kept_punches', 'clock_kept_reviews'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    if exists (select 1 from pg_roles where rolname = 'canopy_backup') then
      execute format('grant select on public.%I to canopy_backup', t);
    end if;
  end loop;
end $$;

create or replace function public._reloj_inmutable()
returns trigger language plpgsql as $$
begin
  raise exception 'clock_kept_immutable: una marca guardada y sus revisiones no se cambian ni se borran; una corrección es un registro nuevo' using errcode = 'P0001';
end $$;
revoke all on function public._reloj_inmutable() from public, anon, authenticated;
drop trigger if exists clock_kept_punches_immutable on public.clock_kept_punches;
create trigger clock_kept_punches_immutable before update or delete on public.clock_kept_punches for each row execute function public._reloj_inmutable();
drop trigger if exists clock_kept_reviews_immutable on public.clock_kept_reviews;
create trigger clock_kept_reviews_immutable before update or delete on public.clock_kept_reviews for each row execute function public._reloj_inmutable();

-- 3) helpers ------------------------------------------------------------------------------------------------------------
-- the rules, fixed (changing one is a new migration): 4 kept punches of the tablet per person and day (12 at most
-- stored; a punch with a PIN is never capped), a tablet clock 5 minutes off, 14 days old, 16 hours the longest shift
-- (12: approvable, with a warning), 10 minutes from the same punch in the system
create or replace function public._reloj_reglas()
returns jsonb language sql immutable as $$
  select jsonb_build_object('tope', 4, 'tope_duro', 12, 'desfase_min', 5, 'dias', 14, 'largo_h', 16, 'aviso_h', 12, 'duplicada_min', 10);
$$;

-- the switch as it works: on only when the owner set it AND the accountant's confirmation is recorded with its date
-- (Home writes «Fecha de la confirmación: AAAA-MM-DD» in the note; a confirmation without a date leaves it off)
create or replace function public._reloj_modo()
returns text language sql stable security definer set search_path = public as $$
  select case when (public.setting('clock_offline') #>> '{}') in ('note', 'hours')
               and exists (select 1 from public.compliance_confirmations
                            where key = 'clock_offline_rules' and coalesce(note, '') ~ '[0-9]{4}-[0-9]{2}-[0-9]{2}')
              then public.setting('clock_offline') #>> '{}' else 'off' end;
$$;

-- one person's punches one at a time: the kept ones, the punches with a PIN and the reviews (always taken before the
-- person's row, which _verify_pin locks)
create or replace function public._reloj_lock(p_staff uuid)
returns void language plpgsql as $$
begin
  perform pg_advisory_xact_lock(hashtext('canopy.reloj'), hashtext(coalesce(p_staff::text, '')));
end $$;

-- the person's word (p_final false: confirmada / negada) or a manager's decision (true: aprobada / rechazada); null: none
create or replace function public._reloj_dicho(p_id uuid, p_final boolean)
returns text language sql stable security definer set search_path = public as $$
  select r.action from public.clock_kept_reviews r
   where r.punch_id = p_id
     and r.action = any(case when p_final then array['aprobada', 'rechazada'] else array['confirmada', 'negada'] end)
   limit 1;
$$;

-- one person's kept punches that take part in pairing and in the chain: ALL of them, flagged and decided ones included,
-- except those the person denied, those a manager rejected and the copies of a punch the system already has
-- («duplicada»: the system's own punch stands for it). A punch pairs only with its immediate neighbour here, so a flagged
-- punch in a sequence stops the pairing instead of being skipped
create or replace function public._reloj_vivas(p_staff uuid)
returns setof public.clock_kept_punches language sql stable security definer set search_path = public as $$
  select p.* from public.clock_kept_punches p
   where p.staff_id = p_staff and not ('duplicada' = any(p.flags))
     and not exists (select 1 from public.clock_kept_reviews r where r.punch_id = p.id and r.action in ('rechazada', 'negada'));
$$;

-- what the person's next punch with a PIN does (reloj_marcar), from their shifts in the system and their kept punches
-- after the last of them. clock_punch closes the person's open shift or opens a new one; that is wrong only when a kept
-- punch says otherwise, and only then is something else done:
--   clock_punch  no kept punch after the system's last punch, or the last kept one agrees with the system
--   salida       the last kept punch is a clock-in of the last 16 hours: the punch with the PIN is its clock-out, kept
--                with it (confirmed by the PIN, the server's time) so the two are reviewed together
--   entrada      the person's shift in the system is open, but a kept punch after its start is a clock-out (or a clock-in
--                older than 16 hours): the punch with the PIN is KEPT as a clock-in (confirmed by the PIN, the server's
--                time), and the open shift waits for its kept clock-out to be reviewed (clock_punch would close it now,
--                with the wrong hours). It never opens a second shift: with two open, the till's «End my turn → also
--                clock out» or a later clock_punch closed the old one over the new one (integration review 2026-12-09)
--   preguntar    that last kept punch is of the last 16 hours, came from the tablet without a PIN and the person has not
--                said whether it is theirs: the clock asks first (it may be somebody else's tap)
-- A punch with a PIN is kept only by these two (entrada, salida); a kept clock-in older than 16 hours no longer counts
-- (a new day). Not looked at: the denied, the rejected, the copies and those with a time in the future
create or replace function public._reloj_cadena(p_staff uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o public.time_entries; base timestamptz; l public.clock_kept_punches; reciente boolean; acc text; sig text;
begin
  select * into o from public.time_entries t where t.staff_id = p_staff and t.clock_out is null order by t.clock_in desc limit 1;
  if o.id is not null then base := o.clock_in;
  else select max(t.clock_out) into base from public.time_entries t where t.staff_id = p_staff; end if;
  select v.* into l from public._reloj_vivas(p_staff) v
   where v.device_at > coalesce(base, '-infinity'::timestamptz) and not ('futura' = any(v.flags))
   order by v.device_at desc, v.arrived_at desc, v.id desc limit 1;
  if l.id is null then
    return jsonb_build_object('accion', 'clock_punch', 'siguiente', case when o.id is null then 'in' else 'out' end);
  end if;
  reciente := l.device_at > now() - make_interval(hours => (public._reloj_reglas()->>'largo_h')::int);
  if l.kind = 'in' and reciente then acc := 'salida'; sig := 'out';
  elsif o.id is not null then acc := 'entrada'; sig := 'in';
  else acc := 'clock_punch'; sig := 'in';
  end if;
  if reciente and l.via = 'tableta' and public._reloj_dicho(l.id, false) is null and public._reloj_dicho(l.id, true) is null then
    acc := 'preguntar';
  end if;
  return jsonb_build_object('accion', acc, 'siguiente', sig, 'abierto', o.id, 'abierto_desde', o.clock_in,
                            'marca', jsonb_build_object('id', l.id, 'kind', l.kind, 'device_at', l.device_at, 'via', l.via,
                                                       'reciente', reciente, 'final', public._reloj_dicho(l.id, true)));
end $$;

-- what stops a punch from being approved by itself: a decision already, denied or not confirmed by the person, a flag
create or replace function public._reloj_falta(p_id uuid)
returns text language sql stable security definer set search_path = public as $$
  select case when public._reloj_dicho(p.id, true) is not null then 'revisada'
              when public._reloj_dicho(p.id, false) = 'negada' then 'negada'
              when public._reloj_dicho(p.id, false) is null then 'sin_confirmar'
              when p.flags && array['tope', 'reloj', 'futura', 'antigua', 'duplicada', 'inactiva'] then 'marcada'
         end
    from public.clock_kept_punches p where p.id = p_id;
$$;

-- what approving a kept punch would do, worked out from the records as they are now:
--   {tipo: turno, in, out, desde, hasta, horas, pin, aviso}   a kept in and its immediate next kept punch, an out
--   {tipo: cierra, out, entry_id, desde, hasta, horas, pin, aviso}   a kept out with no kept in right before it: the
--                                                  missing clock-out of the person's shift in the system begun last before it
--   {motivo: …, marca}                             why it cannot be approved: revisada, negada, sin_confirmar, marcada,
--                                                  sin_pareja, largo (over 16 h), traslape (crosses a shift in the system),
--                                                  abierto (an earlier shift of the person is still open)
-- pin: every kept punch in it came with the person's PIN at the clock (it counts in «note» mode too); aviso: over 12 h
create or replace function public._reloj_efecto(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.clock_kept_punches; q public.clock_kept_punches; a public.clock_kept_punches; b public.clock_kept_punches;
        e public.time_entries; m text; lim interval := make_interval(hours => (public._reloj_reglas()->>'largo_h')::int);
        avi interval := make_interval(hours => (public._reloj_reglas()->>'aviso_h')::int);
begin
  select * into p from public.clock_kept_punches where id = p_id;
  if p.id is null then return jsonb_build_object('motivo', 'no_existe'); end if;
  m := public._reloj_falta(p.id);
  if m is not null then return jsonb_build_object('motivo', m, 'marca', p.id); end if;
  if p.kind = 'in' then
    a := p;
    select * into q from public._reloj_vivas(p.staff_id) v where (v.device_at, v.arrived_at, v.id) > (p.device_at, p.arrived_at, p.id)
     order by v.device_at, v.arrived_at, v.id limit 1;
    if q.id is null or q.kind <> 'out' then
      -- no kept out after it yet: an earlier shift of the person still open is said first (it is what waits)
      select * into e from public.time_entries t where t.staff_id = p.staff_id and t.clock_out is null and t.clock_in < p.device_at
       order by t.clock_in desc limit 1;
      if e.id is not null then
        return jsonb_build_object('motivo', 'abierto', 'marca', p.id, 'entry_id', e.id, 'abierto_desde', e.clock_in);
      end if;
      return jsonb_build_object('motivo', 'sin_pareja', 'marca', p.id);
    end if;
    b := q;
  else
    b := p;
    select * into q from public._reloj_vivas(p.staff_id) v where (v.device_at, v.arrived_at, v.id) < (p.device_at, p.arrived_at, p.id)
     order by v.device_at desc, v.arrived_at desc, v.id desc limit 1;
    if q.id is not null and q.kind = 'in' then a := q; end if;
  end if;
  if a.id is not null then
    m := public._reloj_falta(case when p.kind = 'in' then b.id else a.id end);
    if m is not null then return jsonb_build_object('motivo', m, 'marca', case when p.kind = 'in' then b.id else a.id end); end if;
    if b.device_at - a.device_at > lim then return jsonb_build_object('motivo', 'largo', 'marca', p.id, 'in', a.id, 'out', b.id); end if;
    if exists (select 1 from public.time_entries t where t.staff_id = p.staff_id and t.clock_out is not null
                 and tstzrange(t.clock_in, t.clock_out) && tstzrange(a.device_at, b.device_at)) then
      return jsonb_build_object('motivo', 'traslape', 'marca', p.id, 'in', a.id, 'out', b.id);
    end if;
    -- an earlier shift of the person still open (its clock-out is a kept punch, or was lost): it is reviewed or closed
    -- by hand first, then this pair can be approved
    select * into e from public.time_entries t where t.staff_id = p.staff_id and t.clock_out is null and t.clock_in < b.device_at
     order by t.clock_in desc limit 1;
    if e.id is not null then
      return jsonb_build_object('motivo', 'abierto', 'marca', p.id, 'in', a.id, 'out', b.id, 'entry_id', e.id, 'abierto_desde', e.clock_in);
    end if;
    return jsonb_build_object('tipo', 'turno', 'in', a.id, 'out', b.id, 'desde', a.device_at, 'hasta', b.device_at,
                              'horas', round((extract(epoch from b.device_at - a.device_at) / 3600)::numeric, 2),
                              'pin', a.via = 'pin' and b.via = 'pin',
                              'aviso', case when b.device_at - a.device_at > avi then 'mas_de_12h' end);
  end if;
  -- a kept out with no kept in right before it: the person's shift in the system begun last before it, still open, with
  -- no other kept punch between its start and this out, and crossing no other shift
  select * into e from public.time_entries t where t.staff_id = p.staff_id and t.clock_in < p.device_at order by t.clock_in desc limit 1;
  if e.id is null or e.clock_out is not null or (q.id is not null and q.device_at > e.clock_in) then
    return jsonb_build_object('motivo', 'sin_pareja', 'marca', p.id);
  end if;
  if p.device_at - e.clock_in > lim then return jsonb_build_object('motivo', 'largo', 'marca', p.id, 'entry_id', e.id); end if;
  if exists (select 1 from public.time_entries t where t.staff_id = p.staff_id and t.id <> e.id
               and tstzrange(t.clock_in, coalesce(t.clock_out, 'infinity'::timestamptz)) && tstzrange(e.clock_in, p.device_at)) then
    return jsonb_build_object('motivo', 'traslape', 'marca', p.id, 'entry_id', e.id);
  end if;
  return jsonb_build_object('tipo', 'cierra', 'out', p.id, 'entry_id', e.id, 'desde', e.clock_in, 'hasta', p.device_at,
                            'horas', round((extract(epoch from p.device_at - e.clock_in) / 3600)::numeric, 2),
                            'pin', p.via = 'pin', 'aviso', case when p.device_at - e.clock_in > avi then 'mas_de_12h' end);
end $$;

-- keeps one punch (the caller holds the person's lock). The same number again: «ya estaba», nothing changes. The cap
-- counts and flags only the tablet's punches (without a PIN); a punch with a PIN is never capped nor taken for a copy
create or replace function public._reloj_guardar(p_id uuid, p_staff uuid, p_kind text, p_device_at timestamptz, p_device_now timestamptz,
                                                 p_via text, p_station text, p_motivo text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.staff; k public.clock_kept_punches; fl text[] := '{}'; sk int; n int; nt int; d date; rg jsonb := public._reloj_reglas();
begin
  select * into k from public.clock_kept_punches where id = p_id;
  if k.id is null then
    select * into s from public.staff where id = p_staff;
    if s.id is null then return jsonb_build_object('ok', false, 'error', 'unknown_staff'); end if;
    if p_device_at < now() - interval '60 days' or p_device_at > now() + interval '1 day' then
      return jsonb_build_object('ok', false, 'error', 'fecha');
    end if;
    if p_via = 'tableta' then
      d := public._shift_day(p_device_at);
      select count(*), count(*) filter (where not ('tope' = any(x.flags))) into n, nt
        from public.clock_kept_punches x where x.staff_id = p_staff and x.via = 'tableta' and public._shift_day(x.device_at) = d;
      if n >= (rg->>'tope_duro')::int then return jsonb_build_object('ok', false, 'error', 'tope_duro', 'tope', true); end if;
      if nt >= (rg->>'tope')::int then fl := fl || 'tope'::text; end if;
    end if;
    sk := case when p_device_now is not null then round(extract(epoch from (now() - p_device_now)))::int end;
    if sk is null or abs(sk) > (rg->>'desfase_min')::int * 60 then fl := fl || 'reloj'::text; end if;
    if p_device_at > coalesce(p_device_now, now()) + interval '1 minute' or p_device_at > now() + interval '5 minutes' then fl := fl || 'futura'::text; end if;
    if p_device_at < now() - make_interval(days => (rg->>'dias')::int) then fl := fl || 'antigua'::text; end if;
    if p_via = 'tableta' and exists (select 1 from public.time_entries t where t.staff_id = p_staff
                 and ((p_kind = 'in' and abs(extract(epoch from t.clock_in - p_device_at)) <= (rg->>'duplicada_min')::int * 60)
                   or (p_kind = 'out' and t.clock_out is not null and abs(extract(epoch from t.clock_out - p_device_at)) <= (rg->>'duplicada_min')::int * 60))) then
      fl := fl || 'duplicada'::text;
    end if;
    if not s.active then fl := fl || 'inactiva'::text; end if;
    insert into public.clock_kept_punches (id, staff_id, staff_name, kind, device_at, device_now, skew_s, flags, via, station, session_id, reason)
      values (p_id, p_staff, s.name, p_kind, p_device_at, p_device_now, sk, fl, p_via, nullif(left(trim(coalesce(p_station, '')), 40), ''),
              public._jwt_session(), nullif(left(trim(coalesce(p_motivo, '')), 120), ''))
      on conflict (id) do nothing
      returning * into k;
    if k.id is not null then
      return jsonb_build_object('ok', true, 'ya_estaba', false, 'guardada', true, 'id', k.id, 'kind', k.kind, 'device_at', k.device_at,
                                'arrived_at', k.arrived_at, 'skew_s', k.skew_s, 'flags', to_jsonb(k.flags), 'tope', 'tope' = any(k.flags));
    end if;
    select * into k from public.clock_kept_punches where id = p_id;     -- sent at the same moment by another tab
  end if;
  return jsonb_build_object('ok', true, 'ya_estaba', true, 'guardada', true, 'id', k.id, 'kind', k.kind, 'device_at', k.device_at,
                            'arrived_at', k.arrived_at, 'skew_s', k.skew_s, 'flags', to_jsonb(k.flags), 'tope', 'tope' = any(k.flags),
                            'igual', k.staff_id = p_staff and k.kind = p_kind and k.device_at = p_device_at);
end $$;

revoke all on function public._reloj_reglas(), public._reloj_modo(), public._reloj_lock(uuid), public._reloj_dicho(uuid, boolean),
                       public._reloj_vivas(uuid), public._reloj_cadena(uuid), public._reloj_falta(uuid), public._reloj_efecto(uuid),
                       public._reloj_guardar(uuid, uuid, text, timestamptz, timestamptz, text, text, text)
  from public, anon, authenticated;

-- 4) what the tablet calls ---------------------------------------------------------------------------------------------
-- the switch, the rules and the kept punches still waiting (14 days), with each person's word; per person, what their
-- next punch with a PIN does and the kept punch behind it (their card says «guardada, pendiente»); the server's time
create or replace function public.reloj_guardadas_estado()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare pend jsonb; cad jsonb;
begin
  if not public.is_cafe() then return jsonb_build_object('ok', false, 'error', 'no_account'); end if;
  with w as (
    select p.* from public.clock_kept_punches p
     where p.device_at >= now() - interval '14 days' and public._reloj_dicho(p.id, true) is null
     order by p.device_at desc limit 300)
  select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'staff_id', w.staff_id, 'name', w.staff_name, 'kind', w.kind,
                                               'device_at', w.device_at, 'via', w.via, 'flags', to_jsonb(w.flags),
                                               'persona', public._reloj_dicho(w.id, false)) order by w.device_at), '[]'::jsonb)
    into pend from w;
  select coalesce(jsonb_agg(jsonb_build_object('staff_id', s.staff_id, 'id', z.c -> 'marca' -> 'id', 'kind', z.c -> 'marca' ->> 'kind',
                                               'device_at', z.c -> 'marca' -> 'device_at', 'siguiente', z.c ->> 'siguiente',
                                               'accion', z.c ->> 'accion')), '[]'::jsonb)
    into cad
    from (select distinct x.staff_id from public.clock_kept_punches x where x.device_at > now() - interval '60 days') s
    cross join lateral (select public._reloj_cadena(s.staff_id) as c) z
   where z.c ? 'marca'
     and (z.c ->> 'accion' <> 'clock_punch' or ((z.c -> 'marca' ->> 'reciente')::boolean and z.c -> 'marca' ->> 'final' is null));
  return jsonb_build_object('ok', true, 'modo', public._reloj_modo(), 'reglas', public._reloj_reglas(), 'ahora', now(),
                            'pendientes', pend, 'cadena', cad);
end $$;

-- a punch the tablet kept, sent now. Off: nothing is stored (a punch already here still answers «ya estaba»)
create or replace function public.reloj_guardada_subir(p_client_id uuid, p_staff_id uuid, p_kind text, p_device_at timestamptz,
                                                       p_device_now timestamptz default null, p_station text default null,
                                                       p_motivo text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.is_cafe() then return jsonb_build_object('ok', false, 'error', 'no_account'); end if;
  if p_client_id is null or p_staff_id is null or p_device_at is null or p_kind is null or p_kind not in ('in', 'out') then
    return jsonb_build_object('ok', false, 'error', 'datos');
  end if;
  perform public._reloj_lock(p_staff_id);
  if exists (select 1 from public.clock_kept_punches where id = p_client_id) then
    return public._reloj_guardar(p_client_id, p_staff_id, p_kind, p_device_at, p_device_now, 'tableta', p_station, p_motivo);
  end if;
  if public._reloj_modo() = 'off' then return jsonb_build_object('ok', false, 'error', 'apagado'); end if;
  return public._reloj_guardar(p_client_id, p_staff_id, p_kind, p_device_at, p_device_now, 'tableta', p_station, p_motivo);
end $$;

-- a punch with a PIN, on time. Off: exactly clock_punch. On: what _reloj_cadena says (clock_punch in every case but
-- three); «por_confirmar» records nothing and names the kept punch the person has to answer first: the page asks «is
-- it yours?» and calls again with p_marca and p_es_mia (and the PIN again), which records the answer and goes on
create or replace function public.reloj_marcar(p_staff_id uuid, p_pin text, p_client_id uuid default null, p_station text default null,
                                              p_marca uuid default null, p_es_mia boolean default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v record; c jsonb; r jsonb; st text := nullif(left(trim(coalesce(p_station, '')), 40), '');
begin
  if not public.is_cafe() then return jsonb_build_object('ok', false, 'error', 'no_account'); end if;
  if public._reloj_modo() = 'off' then return public.clock_punch(p_staff_id, p_pin); end if;
  perform public._reloj_lock(p_staff_id);
  select * into v from public._verify_pin(p_staff_id, p_pin, false);
  if v.err is not null then return jsonb_build_object('ok', false, 'error', v.err); end if;
  if p_client_id is not null and exists (select 1 from public.clock_kept_punches where id = p_client_id) then
    r := public._reloj_guardar(p_client_id, p_staff_id, null, null, null, 'pin', p_station, null);     -- the same tap again
    return r || jsonb_build_object('action', r->>'kind', 'at', r->'device_at');
  end if;
  -- the person's answer to «is this kept punch yours?», with their own PIN (only their own, only once)
  if p_marca is not null and p_es_mia is not null
     and exists (select 1 from public.clock_kept_punches where id = p_marca and staff_id = v.sid)
     and public._reloj_dicho(p_marca, false) is null and public._reloj_dicho(p_marca, true) is null then
    insert into public.clock_kept_reviews (punch_id, action, by_staff_id, by_name, reason, mode, station)
      values (p_marca, case when p_es_mia then 'confirmada' else 'negada' end, v.sid, v.sname, 'PIN de la persona, al marcar',
              public._reloj_modo(), st);
  end if;
  c := public._reloj_cadena(p_staff_id);
  if c ->> 'accion' = 'preguntar' then
    return jsonb_build_object('ok', false, 'error', 'por_confirmar', 'marca', c -> 'marca', 'siguiente', c ->> 'siguiente');
  end if;
  if c ->> 'accion' in ('entrada', 'salida') then
    r := public._reloj_guardar(coalesce(p_client_id, gen_random_uuid()), p_staff_id, c ->> 'siguiente', now(), now(), 'pin', p_station,
                               case c ->> 'accion' when 'salida' then 'marca con PIN después de una entrada guardada'
                                    else 'marca con PIN con el turno anterior abierto y su salida guardada' end);
    if coalesce((r->>'ok')::boolean, false) and not coalesce((r->>'ya_estaba')::boolean, false) then
      insert into public.clock_kept_reviews (punch_id, action, by_staff_id, by_name, reason, mode, station)
        values ((r->>'id')::uuid, 'confirmada', v.sid, v.sname, 'PIN al marcar', public._reloj_modo(), st);
    end if;
    if c ->> 'accion' = 'entrada' then
      return r || jsonb_build_object('action', 'in', 'at', now(), 'abierto', c -> 'abierto', 'abierto_desde', c -> 'abierto_desde');
    end if;
    return r || jsonb_build_object('action', 'out', 'at', now(), 'after', 'in', 'after_at', c -> 'marca' -> 'device_at');
  end if;
  return public.clock_punch(p_staff_id, p_pin);
end $$;

-- the person says, with their own PIN, which of their kept punches are theirs («es mía») and which are not («no es
-- mía»). Accepted with the switch off too (the page offers it only while on): a word changes no hours by itself
create or replace function public.reloj_guardada_confirmar(p_staff_id uuid, p_pin text, p_ids uuid[], p_si boolean)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v record; k public.clock_kept_punches; ids uuid[]; n int := 0; ya int := 0; ajenas int := 0;
begin
  if not public.is_cafe() then return jsonb_build_object('ok', false, 'error', 'no_account'); end if;
  if p_si is null then return jsonb_build_object('ok', false, 'error', 'datos'); end if;
  ids := array(select distinct x from unnest(coalesce(p_ids, '{}'::uuid[])) x where x is not null);
  if cardinality(ids) = 0 then return jsonb_build_object('ok', false, 'error', 'nada'); end if;
  if cardinality(ids) > 50 then return jsonb_build_object('ok', false, 'error', 'demasiadas'); end if;
  perform public._reloj_lock(p_staff_id);
  select * into v from public._verify_pin(p_staff_id, p_pin, false);
  if v.err is not null then return jsonb_build_object('ok', false, 'error', v.err); end if;
  for k in select * from public.clock_kept_punches p where p.id = any(ids) order by p.device_at loop
    if k.staff_id <> v.sid then ajenas := ajenas + 1; continue; end if;
    if public._reloj_dicho(k.id, false) is not null or public._reloj_dicho(k.id, true) is not null then ya := ya + 1; continue; end if;
    insert into public.clock_kept_reviews (punch_id, action, by_staff_id, by_name, reason, mode)
      values (k.id, case when p_si then 'confirmada' else 'negada' end, v.sid, v.sname, 'PIN de la persona', public._reloj_modo());
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'hechas', n, 'ya', ya, 'ajenas', ajenas);
end $$;

-- 5) what a manager reads and decides ----------------------------------------------------------------------------------
-- the kept punches of the days asked (two weeks by default, 62 days at most) and every one still waiting, each with the
-- person's word, the decision and what approving it would do now. Owner areas open (a manager's PIN, or the owner)
create or replace function public.reloj_guardadas_lista(p_desde date default null, p_hasta date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d1 date := coalesce(p_desde, public.cr_today() - 13); d2 date := coalesce(p_hasta, public.cr_today()); v_out jsonb;
begin
  if not public.is_owner() then return jsonb_build_object('ok', false, 'error', 'owner_only'); end if;
  if d2 < d1 or d2 - d1 > 62 then return jsonb_build_object('ok', false, 'error', 'bad_range'); end if;
  with w as (
    select p.* from public.clock_kept_punches p
     where public._shift_day(p.device_at) between d1 and d2
        or not exists (select 1 from public.clock_kept_reviews r where r.punch_id = p.id and r.action in ('aprobada', 'rechazada'))
     order by p.device_at desc limit 400)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', w.id, 'staff_id', w.staff_id, 'name', w.staff_name, 'kind', w.kind, 'device_at', w.device_at,
           'device_now', w.device_now, 'arrived_at', w.arrived_at, 'skew_s', w.skew_s, 'flags', to_jsonb(w.flags), 'via', w.via,
           'station', w.station, 'reason', w.reason,
           'persona', (select jsonb_build_object('action', r.action, 'at', r.at) from public.clock_kept_reviews r
                        where r.punch_id = w.id and r.action in ('confirmada', 'negada')),
           'final', f.j,
           'efecto', case when f.j is null then public._reloj_efecto(w.id) end) order by w.device_at), '[]'::jsonb)
    into v_out
    from w left join lateral (
      select jsonb_build_object('action', r.action, 'by', r.by_name, 'at', r.at, 'reason', r.reason, 'counted', r.counted,
                                'entry_id', r.entry_id, 'entry_was', r.entry_was, 'mode', r.mode) as j
        from public.clock_kept_reviews r where r.punch_id = w.id and r.action in ('aprobada', 'rechazada')) f on true;
  return jsonb_build_object('ok', true, 'modo', public._reloj_modo(), 'desde', d1, 'hasta', d2, 'reglas', public._reloj_reglas(), 'marcas', v_out);
end $$;

-- approve or reject kept punches, one or many. A manager's PIN (never for their own punches) or, with no PIN, the owner
-- areas open by the owner. Rejecting needs a reason and is always possible; approving is refused with the switch off
-- («apagado»: reject them, and enter the hours by hand). Approving takes each punch's pair with it, and only what the
-- list showed: p_vistos carries, for each punch, the «efecto» the page displayed (reloj_guardadas_lista); a punch is
-- approved only when what approving it does as things are BEFORE this call is exactly that (same kind, same punches,
-- same shift, same times), else «cambio» (integration review 2026-12-09: after a rejection on another device, a clock-in
-- listed as a 4-hour shift was approved as an 8-hour one, with a clock-out the list showed as not approvable). Nor is a
-- punch approved because an earlier one in the same call changed things («cambio»). Hours mode: a new shift or the
-- missing clock-out; note mode: the decision only, except punches all made with the person's PIN at the clock (they
-- count, as any punch with a PIN). Rejecting the kept clock-out of a shift still open says so (abierto: that shift is
-- closed by hand in Hours). Each result says what happened to each punch
-- (an earlier build had no p_vistos: never two versions side by side)
drop function if exists public.reloj_guardadas_revisar(uuid[], text, text, uuid, text, text);
create or replace function public.reloj_guardadas_revisar(p_ids uuid[], p_decision text, p_motivo text default null,
                                                          p_manager_id uuid default null, p_manager_pin text default null,
                                                          p_station text default null, p_vistos jsonb default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v record; u record; msid uuid; msname text; m text; ids uuid[]; sid uuid; k public.clock_kept_punches; ef jsonb; ef0 jsonb := '{}';
        pid uuid; nid uuid; cnt boolean; res jsonb := '[]'; done uuid[] := '{}'; n_ok int := 0; n_sh int := 0; hrs numeric := 0;
        names text[] := '{}'; st text; sv jsonb; ab public.time_entries;
begin
  if not public.is_cafe() then return jsonb_build_object('ok', false, 'error', 'no_account'); end if;
  if p_decision is null or p_decision not in ('aprobar', 'rechazar') then return jsonb_build_object('ok', false, 'error', 'datos'); end if;
  ids := array(select distinct x from unnest(coalesce(p_ids, '{}'::uuid[])) x where x is not null);
  if cardinality(ids) = 0 then return jsonb_build_object('ok', false, 'error', 'nada'); end if;
  if cardinality(ids) > 200 then return jsonb_build_object('ok', false, 'error', 'demasiadas'); end if;
  if p_decision = 'rechazar' and coalesce(trim(p_motivo), '') = '' then return jsonb_build_object('ok', false, 'error', 'missing_reason'); end if;
  if p_decision = 'aprobar' and public._reloj_modo() = 'off' then return jsonb_build_object('ok', false, 'error', 'apagado'); end if;
  if public.is_owner() and p_manager_id is null and coalesce(p_manager_pin, '') = '' then
    select * into u from public._unlock_staff();
    msid := u.staff_id; msname := public._owner_label();
  else
    select * into v from public._verify_pin(p_manager_id, p_manager_pin, true);
    if v.err is not null then return jsonb_build_object('ok', false, 'error', v.err); end if;
    msid := v.sid; msname := v.sname;
  end if;
  -- approving needs what the list showed of each punch
  if p_decision = 'aprobar' and (p_vistos is null or jsonb_typeof(p_vistos) <> 'object') then
    return jsonb_build_object('ok', false, 'error', 'sin_vista');
  end if;
  -- the people concerned, one at a time and always in the same order (never the reviewer: their own are refused)
  for sid in select distinct p.staff_id from public.clock_kept_punches p where p.id = any(ids) and p.staff_id is distinct from msid order by 1 loop
    perform public._reloj_lock(sid);
  end loop;
  m := public._reloj_modo();
  if p_decision = 'aprobar' and m = 'off' then return jsonb_build_object('ok', false, 'error', 'apagado'); end if;
  st := nullif(left(trim(coalesce(p_station, '')), 40), '');
  -- what approving each one does as things are before this call
  if p_decision = 'aprobar' then
    select coalesce(jsonb_object_agg(p.id::text, public._reloj_efecto(p.id)), '{}'::jsonb) into ef0
      from public.clock_kept_punches p where p.id = any(ids);
  end if;
  for k in select * from public.clock_kept_punches p where p.id = any(ids) order by p.staff_id, p.device_at, p.arrived_at loop
    if k.id = any(done) then continue; end if;                        -- approved already as the pair of an earlier one
    if k.staff_id = msid then res := res || jsonb_build_object('id', k.id, 'ok', false, 'error', 'propia'); continue; end if;
    if p_decision = 'rechazar' then
      if public._reloj_dicho(k.id, true) is not null then res := res || jsonb_build_object('id', k.id, 'ok', false, 'error', 'revisada'); continue; end if;
      insert into public.clock_kept_reviews (punch_id, action, by_staff_id, by_name, reason, mode, station)
        values (k.id, 'rechazada', msid, msname, left(trim(p_motivo), 200), m, st);
      done := done || k.id; n_ok := n_ok + 1;
      if not (k.staff_name = any(names)) then names := names || k.staff_name; end if;
      -- a kept clock-out after the start of the person's shift still open: that shift stays open (its clock-out by hand)
      ab := null;
      if k.kind = 'out' then
        select * into ab from public.time_entries t where t.staff_id = k.staff_id and t.clock_out is null and t.clock_in < k.device_at
         order by t.clock_in desc limit 1;
      end if;
      res := res || (jsonb_build_object('id', k.id, 'ok', true, 'decision', 'rechazada')
                     || case when ab.id is not null then jsonb_build_object('abierto', ab.id, 'abierto_desde', ab.clock_in) else '{}'::jsonb end);
      continue;
    end if;
    if (ef0 -> (k.id::text)) ? 'motivo' then
      res := res || jsonb_build_object('id', k.id, 'ok', false, 'error', ef0 -> (k.id::text) ->> 'motivo', 'marca', ef0 -> (k.id::text) -> 'marca'); continue;
    end if;
    -- not what the page showed (or nothing shown for it): look again
    sv := p_vistos -> (k.id::text);
    if sv is null or jsonb_typeof(sv) <> 'object'
       or exists (select 1 from unnest(array['tipo', 'in', 'out', 'entry_id', 'desde', 'hasta']) f
                   where (sv ->> f) is distinct from (ef0 -> (k.id::text) ->> f)) then
      res := res || jsonb_build_object('id', k.id, 'ok', false, 'error', 'cambio'); continue;
    end if;
    ef := public._reloj_efecto(k.id);
    if ef ? 'motivo' then res := res || jsonb_build_object('id', k.id, 'ok', false, 'error', ef->>'motivo', 'marca', ef->'marca'); continue; end if;
    if ef is distinct from (ef0 -> (k.id::text)) then res := res || jsonb_build_object('id', k.id, 'ok', false, 'error', 'cambio'); continue; end if;
    nid := null;
    cnt := m = 'hours' or (m = 'note' and coalesce((ef->>'pin')::boolean, false));
    if cnt then
      begin
        if ef->>'tipo' = 'turno' then
          insert into public.time_entries (staff_id, clock_in, clock_out)
            values (k.staff_id, (ef->>'desde')::timestamptz, (ef->>'hasta')::timestamptz) returning id into nid;
        else
          update public.time_entries set clock_out = (ef->>'hasta')::timestamptz
           where id = (ef->>'entry_id')::uuid and clock_out is null returning id into nid;
        end if;
      exception when sqlstate 'P0001' then
        if sqlerrm like 'period_locked%' then
          res := res || jsonb_build_object('id', k.id, 'ok', false, 'error', 'periodo_aprobado'); continue;
        end if;
        raise;
      end;
      if nid is null then res := res || jsonb_build_object('id', k.id, 'ok', false, 'error', 'sin_pareja'); continue; end if;
      n_sh := n_sh + 1; hrs := hrs + (ef->>'horas')::numeric;
    end if;
    for pid in select x from unnest(array[(ef->>'in')::uuid, (ef->>'out')::uuid]) x where x is not null loop
      insert into public.clock_kept_reviews (punch_id, action, by_staff_id, by_name, reason, mode, counted, entry_id, entry_was, station)
        values (pid, 'aprobada', msid, msname, nullif(left(trim(coalesce(p_motivo, '')), 200), ''), m, cnt, nid,
                case when cnt then case ef->>'tipo' when 'turno' then 'nuevo' else 'salida' end end, st);
      done := done || pid; n_ok := n_ok + 1;
    end loop;
    if not (k.staff_name = any(names)) then names := names || k.staff_name; end if;
    res := res || jsonb_build_object('id', k.id, 'ok', true, 'decision', 'aprobada', 'tipo', ef->>'tipo', 'counted', cnt,
                                     'entry_id', nid, 'in', ef->'in', 'out', ef->'out', 'desde', ef->'desde', 'hasta', ef->'hasta');
  end loop;
  for pid in select x from unnest(ids) x where not exists (select 1 from public.clock_kept_punches p where p.id = x) loop
    res := res || jsonb_build_object('id', pid, 'ok', false, 'error', 'no_existe');
  end loop;
  if n_ok > 0 then
    insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
      values (case p_decision when 'aprobar' then 'marcas_guardadas_aprobadas' else 'marcas_guardadas_rechazadas' end,
              msid, msname, done[1]::text,
              case p_decision when 'aprobar'
                then 'aprobó ' || n_ok || case when n_ok = 1 then ' marca guardada' else ' marcas guardadas' end
                     || case when m = 'hours' or n_sh > 0 then ' (' || n_sh || case when n_sh = 1 then ' turno, ' else ' turnos, ' end || round(hrs, 2) || ' h)'
                             else ' como nota (no suman horas)' end
                else 'rechazó ' || n_ok || case when n_ok = 1 then ' marca guardada: ' else ' marcas guardadas: ' end || left(trim(p_motivo), 200) end,
              jsonb_build_object('staff_name', array_to_string(names, ', '), 'ids', to_jsonb(done), 'modo', m, 'turnos', n_sh, 'horas', round(hrs, 2),
                                 'motivo', nullif(trim(coalesce(p_motivo, '')), '')));
  end if;
  return jsonb_build_object('ok', true, 'hechas', n_ok, 'turnos', n_sh, 'horas', round(hrs, 2), 'modo', m, 'resultados', res);
end $$;

-- a pay period's kept punches per person (Contabilidad › Planilla): still waiting, approved as hours, approved as a
-- note, rejected, over the cap. Listed beside the hours; never part of them and never a reason not to approve. And the
-- shifts of the period still open whose clock-out is a kept punch (an open shift keeps stopping the approval, as
-- always): approving that kept punch closes it in «hours» mode; otherwise it is closed by hand in Hours
create or replace function public.reloj_guardadas_periodo(p_period_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.pay_periods; v_out jsonb; ab jsonb;
begin
  if not (public._pay_staff_allowed() or public.is_owner()) then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  select * into p from public.pay_periods where id = p_period_id;
  if p.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  select coalesce(jsonb_agg(x order by x->>'name'), '[]'::jsonb) into v_out from (
    select jsonb_build_object('staff_id', k.staff_id, 'name', min(k.staff_name),
             'pendientes', count(*) filter (where f.action is null),
             'aprobadas_horas', count(*) filter (where f.action = 'aprobada' and f.counted),
             'aprobadas_nota', count(*) filter (where f.action = 'aprobada' and not f.counted),
             'rechazadas', count(*) filter (where f.action = 'rechazada'),
             'tope', count(*) filter (where 'tope' = any(k.flags))) as x
      from public.clock_kept_punches k
      left join lateral (select r.action, r.counted from public.clock_kept_reviews r
                          where r.punch_id = k.id and r.action in ('aprobada', 'rechazada') limit 1) f on true
     where public._shift_day(k.device_at) between p.starts_on and p.ends_on
     group by k.staff_id) q;
  select coalesce(jsonb_agg(jsonb_build_object('staff_id', t.staff_id, 'entry_id', t.id, 'clock_in', t.clock_in, 'out_id', o.id,
                                               'out_at', o.device_at, 'final', public._reloj_dicho(o.id, true)) order by t.clock_in), '[]'::jsonb)
    into ab
    from public.time_entries t
    cross join lateral (select v.id, v.device_at from public._reloj_vivas(t.staff_id) v
                         where v.kind = 'out' and v.device_at > t.clock_in order by v.device_at, v.arrived_at, v.id limit 1) o
   where t.clock_out is null and public._shift_day(t.clock_in) between p.starts_on and p.ends_on;
  return jsonb_build_object('ok', true, 'modo', public._reloj_modo(), 'people', v_out, 'abiertos', ab);
end $$;

revoke all on function public.reloj_guardadas_estado(), public.reloj_guardada_subir(uuid, uuid, text, timestamptz, timestamptz, text, text),
                       public.reloj_marcar(uuid, text, uuid, text, uuid, boolean), public.reloj_guardada_confirmar(uuid, text, uuid[], boolean),
                       public.reloj_guardadas_lista(date, date), public.reloj_guardadas_revisar(uuid[], text, text, uuid, text, text, jsonb),
                       public.reloj_guardadas_periodo(uuid)
  from public, anon;
grant execute on function public.reloj_guardadas_estado(), public.reloj_guardada_subir(uuid, uuid, text, timestamptz, timestamptz, text, text),
                          public.reloj_marcar(uuid, text, uuid, text, uuid, boolean), public.reloj_guardada_confirmar(uuid, text, uuid[], boolean),
                          public.reloj_guardadas_lista(date, date), public.reloj_guardadas_revisar(uuid[], text, text, uuid, text, text, jsonb),
                          public.reloj_guardadas_periodo(uuid)
  to authenticated;

select canopy.migration_end(46, 'marcas_guardadas');
notify pgrst, 'reload schema';
