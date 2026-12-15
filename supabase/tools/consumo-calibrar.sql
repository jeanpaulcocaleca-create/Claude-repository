-- =====================================================================================================
-- Canopy OS · CALIBRAR LA LECTURA DE CONSUMO (docs/ACTIVACION-AVISOS.md, paso 7) · v1
-- Supabase → SQL Editor → New query → pegar TODO → Run. Resultado: UNA celda ("calibracion"). Requiere la migración 0044.
--
-- Para qué: la lectura de cada 6 horas (canopy.consumo_tomar) CUENTA consultas, lecturas con fotos y el peso de los datos,
--   pero el tráfico lo ESTIMA con unas constantes (bytes por consulta, por consulta registrada, por lectura con fotos, y el
--   respaldo nocturno). Hasta que usted las calibre, la tarjeta de Inicio y el resumen dicen «sin calibrar» y las fotos
--   (Cached Egress) no dan alarma. Calibrar = comparar una semana de lecturas con lo que Supabase midió esa semana.
--
-- Cómo (una vez, después de 7 días de lecturas verdes; otra vez si cambia algo grande: una versión nueva de las cajas o
-- las TV, el respaldo, o si la estimación se aleja de «Usage»):
--   1. Supabase → su organización → Usage. Elija los MISMOS 7 días que pondrá abajo (días completos ya terminados).
--      Anote, sumando los 7 días: «Egress» total, «Cached Egress», del desglose de «Egress» la parte «Shared Pooler»
--      (el respaldo nocturno), y «Logs Ingest». En GB, como los muestra Supabase (con punto decimal: 1.25).
--   2. Cambie SOLO las líneas marcadas con ▶ más abajo. Deje guardar = false la primera vez: solo muestra el cálculo.
--   3. Run. Lea "calcula" y "avisos". Si está conforme, cambie guardar a true y Run otra vez: queda anotada una
--      calibración nueva (las anteriores no se borran; vale la más nueva) y la próxima lectura ya la usa.
--   4. Para volver a la calibración anterior: corra este archivo con volver_a_la_anterior = true (anota otra vez la
--      anterior como la más nueva; nada se borra).
-- Lo que NO hace: no se conecta a Supabase ni lee «Usage» por usted; no cambia ninguna venta, foto, respaldo ni lectura
--   ya tomada (las lecturas pasadas conservan su estimación; la tarjeta muestra la próxima); no toca permisos.
-- Se niega (ERROR que empieza con "NO SE CAMBIÓ NADA", copie el mensaje en el chat) si los días no tienen lecturas
--   suficientes (90 % de las horas, sin reinicio de contadores en medio), si una cifra es imposible (negativa, el
--   Shared Pooler o el Cached Egress mayores que el total) o si el resultado se sale de lo razonable.
-- Supabase agrupa «Usage» por días en hora universal (UTC, 6 horas adelante de Costa Rica): este archivo cuenta los mismos
--   días en UTC. Las cifras de Supabase pueden tardar unas horas en completarse: use días de hace 2 o más.
-- =====================================================================================================
select set_config('canopy.calibrar_resultado', '', true);
do $$
declare
  -- ▶▶▶ CAMBIE SOLO ESTAS LÍNEAS ◀◀◀ ----------------------------------------------------------------------------------------
  desde              date    := date '2000-01-01';   -- ▶ primer día comparado (como lo muestra «Usage»), AAAA-MM-DD
  hasta              date    := date '2000-01-07';   -- ▶ último día comparado (7 días: desde + 6)
  egress_gb          numeric := null;                -- ▶ «Egress» total de esos días, en GB (por ejemplo 1.85)
  cached_gb          numeric := null;                -- ▶ «Cached Egress» de esos días, en GB
  pooler_gb          numeric := null;                -- ▶ la parte «Shared Pooler» del Egress de esos días, en GB (0 si no aparece)
  logs_gb            numeric := null;                -- ▶ «Logs Ingest» de esos días, en GB
  dia_ciclo          int     := null;                -- ▶ el día del mes en que empieza su ciclo (Billing → «Upcoming Invoice»); null = no cambia
  guardar            boolean := false;               -- ▶ false = solo mostrar el cálculo; true = anotar la calibración
  volver_a_la_anterior boolean := false;             -- ▶ true = anotar otra vez la calibración anterior (deshacer la última)
  -- ---------------------------------------------------------------------------------------------------------------------------
  cal canopy.consumo_calibracion; ant canopy.consumo_calibracion;
  t0 timestamptz; t1 timestamptz; a record; z record; horas numeric; cubiertas numeric; dias numeric;
  api numeric; fotos numeric; datos numeric; bpc numeric; brc numeric; bcf numeric; fr numeric; avisos text[] := '{}';
  res jsonb; nid bigint;
begin
  perform set_config('lock_timeout', '5s', true);
  if to_regclass('canopy.consumo_calibracion') is null then
    raise exception 'NO SE CAMBIÓ NADA: falta la migración 0044 (canopy.consumo_calibracion no existe).';
  end if;
  select * into cal from canopy.consumo_calibracion order by anotada_en desc, id desc limit 1;

  -- undo: the one before the newest, recorded again as the newest
  if volver_a_la_anterior then
    select * into ant from canopy.consumo_calibracion where id <> cal.id order by anotada_en desc, id desc limit 1;
    if ant.id is null then raise exception 'NO SE CAMBIÓ NADA: no hay una calibración anterior a la actual.'; end if;
    insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto,
                                            factor_respaldo, dia_ciclo, nota)
    values (ant.calibrada, ant.bytes_por_consulta, ant.bytes_registro_por_consulta, ant.bytes_cache_por_lectura_foto, ant.factor_respaldo,
            ant.dia_ciclo, left('vuelta a la calibración ' || ant.id || ' (de ' || to_char(ant.anotada_en, 'YYYY-MM-DD') || ')', 500))
    returning id into nid;
    perform set_config('canopy.calibrar_resultado', jsonb_build_object('estado', 'listo: se volvió a la calibración ' || ant.id,
      'nueva', nid, 'calibrada', ant.calibrada)::text, true);
    return;
  end if;

  -- only the billing day: no week needed
  if egress_gb is null and cached_gb is null and pooler_gb is null and logs_gb is null then
    if dia_ciclo is null then
      raise exception 'NO SE CAMBIÓ NADA: escriba las cifras de «Usage» en las líneas ▶ (o solo dia_ciclo para anotar el día del ciclo).';
    end if;
    if dia_ciclo not between 1 and 31 then raise exception 'NO SE CAMBIÓ NADA: dia_ciclo debe ir de 1 a 31.'; end if;
    res := jsonb_build_object('estado', case when guardar then 'listo: día del ciclo anotado' else 'solo cálculo: cambie guardar a true para anotarlo' end,
                              'dia_ciclo', dia_ciclo, 'calibrada', cal.calibrada);
    if guardar then
      insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto,
                                              factor_respaldo, dia_ciclo, nota)
      values (cal.calibrada, cal.bytes_por_consulta, cal.bytes_registro_por_consulta, cal.bytes_cache_por_lectura_foto, cal.factor_respaldo,
              dia_ciclo, 'día del ciclo: ' || dia_ciclo) returning id into nid;
      res := res || jsonb_build_object('nueva', nid);
    end if;
    perform set_config('canopy.calibrar_resultado', res::text, true);
    return;
  end if;

  -- the figures: all four, possible
  if egress_gb is null or cached_gb is null or pooler_gb is null or logs_gb is null then
    raise exception 'NO SE CAMBIÓ NADA: faltan cifras (egress_gb, cached_gb, pooler_gb y logs_gb; ponga 0 en la que Usage no muestre).';
  end if;
  if least(egress_gb, cached_gb, pooler_gb, logs_gb) < 0 then raise exception 'NO SE CAMBIÓ NADA: una cifra negativa.'; end if;
  if egress_gb <= 0 or logs_gb <= 0 then raise exception 'NO SE CAMBIÓ NADA: Egress y Logs Ingest de una semana no pueden ser 0 (¿días equivocados?).'; end if;
  if cached_gb > egress_gb or pooler_gb > egress_gb - cached_gb then
    raise exception 'NO SE CAMBIÓ NADA: Cached Egress y Shared Pooler son partes del Egress total: no pueden sumar más que él (revise las cifras).';
  end if;
  if dia_ciclo is not null and dia_ciclo not between 1 and 31 then raise exception 'NO SE CAMBIÓ NADA: dia_ciclo debe ir de 1 a 31.'; end if;
  if hasta < desde or hasta - desde + 1 < 5 or hasta - desde + 1 > 31 then
    raise exception 'NO SE CAMBIÓ NADA: compare de 5 a 31 días completos (recomendado 7); van del % al %.', desde, hasta;
  end if;
  if hasta >= (now() at time zone 'UTC')::date then
    raise exception 'NO SE CAMBIÓ NADA: el último día (%) no ha terminado en hora universal; use días ya terminados.', hasta;
  end if;
  t0 := desde::timestamp at time zone 'UTC'; t1 := (hasta + 1)::timestamp at time zone 'UTC';
  horas := extract(epoch from t1 - t0) / 3600; dias := horas / 24;

  -- the readings that bracket the days: the last good one at or before the start (up to 7 hours before) and the first good one at
  -- or after the end (up to 7 hours after), in the same «época» (no counters reset in between); the counts are scaled to the days
  select l.medido_en, l.datos into a from canopy.consumo_lecturas l
   where l.estado = 'ok' and coalesce((l.datos -> 'consultas' ->> 'disponible')::boolean, false)
     and l.medido_en between t0 - interval '7 hours' and t0 + interval '7 hours' order by l.medido_en limit 1;
  select l.medido_en, l.datos into z from canopy.consumo_lecturas l
   where l.estado = 'ok' and coalesce((l.datos -> 'consultas' ->> 'disponible')::boolean, false)
     and l.medido_en between t1 - interval '7 hours' and t1 + interval '7 hours' order by l.medido_en desc limit 1;
  if a.medido_en is null or z.medido_en is null then
    raise exception 'NO SE CAMBIÓ NADA: no hay lecturas buenas cerca del principio (%) o del final (%) de esos días: elija días con la corrida «Lectura de consumo» en verde.',
      t0, t1;
  end if;
  if coalesce((a.datos ->> 'epoca')::int, 1) <> coalesce((z.datos ->> 'epoca')::int, 1)
     or exists (select 1 from canopy.consumo_lecturas l where l.medido_en > a.medido_en and l.medido_en <= z.medido_en
                   and coalesce((l.datos ->> 'epoca')::int, 1) <> coalesce((a.datos ->> 'epoca')::int, 1)) then
    raise exception 'NO SE CAMBIÓ NADA: los contadores se reiniciaron en esos días; elija otros días sin reinicio.';
  end if;
  cubiertas := extract(epoch from z.medido_en - a.medido_en) / 3600;
  if cubiertas < 0.9 * horas then
    raise exception 'NO SE CAMBIÓ NADA: las lecturas cubren % horas de %; hacen falta al menos el 90 %%.', round(cubiertas), round(horas);
  end if;
  if (select count(*) from canopy.consumo_lecturas l where l.medido_en between a.medido_en and z.medido_en and l.estado = 'fallida') > 0 then
    avisos := avisos || 'hubo lecturas fallidas en esos días: el conteo de consultas sigue valiendo (es acumulado), pero revise por qué fallaron'::text;
  end if;
  api := ((z.datos -> 'consultas' ->> 'api')::numeric - (a.datos -> 'consultas' ->> 'api')::numeric) * horas / cubiertas;
  fotos := case when (z.datos -> 'consultas' ->> 'lecturas_foto') is not null and (a.datos -> 'consultas' ->> 'lecturas_foto') is not null
                then ((z.datos -> 'consultas' ->> 'lecturas_foto')::numeric - (a.datos -> 'consultas' ->> 'lecturas_foto')::numeric) * horas / cubiertas end;
  select avg((l.datos ->> 'datos_bytes')::numeric) into datos from canopy.consumo_lecturas l
   where l.medido_en between a.medido_en and z.medido_en and (l.datos ->> 'datos_bytes') is not null;
  if api is null or api <= 0 then raise exception 'NO SE CAMBIÓ NADA: las lecturas no contaron consultas en esos días.'; end if;

  -- the constants
  bpc := (egress_gb - cached_gb - pooler_gb) * 1e9 / api;
  brc := logs_gb * 1e9 / api;
  bcf := case when fotos > 0 then cached_gb * 1e9 / fotos end;
  fr  := case when datos > 0 then pooler_gb * 1e9 / (datos * dias) end;
  if bcf is null then
    bcf := cal.bytes_cache_por_lectura_foto;
    avisos := avisos || 'no se pudieron contar las lecturas con fotos (sin permiso para ver el texto de las consultas): las fotos quedan con el valor anterior'::text;
  end if;
  if fr is null then fr := cal.factor_respaldo; avisos := avisos || 'sin el peso de los datos: el respaldo queda con el valor anterior'::text; end if;
  if bpc <= 0 then raise exception 'NO SE CAMBIÓ NADA: el Egress sin fotos ni respaldo da 0 o menos por consulta: revise las cifras.'; end if;
  if bpc >= 10000000 or brc >= 10000000 or bcf >= 1000000000 or fr > 10 then
    raise exception 'NO SE CAMBIÓ NADA: el resultado no es razonable (% bytes por consulta, % por consulta registrada, % por lectura con fotos, respaldo × %): ¿días o cifras equivocados?',
      round(bpc), round(brc), round(bcf), round(fr, 2);
  end if;
  if bpc < 200 or bpc > 50000 then avisos := avisos || ('bytes por consulta poco usual: ' || round(bpc) || ' (lo esperado: entre 500 y 10 000)'); end if;
  if fr > 3 then avisos := avisos || ('el respaldo pesa ' || round(fr, 1) || ' veces los datos: ¿corrió también un respaldo manual o un ensayo esos días?'); end if;

  res := jsonb_build_object(
    'estado', case when guardar then 'listo: calibración anotada; la próxima lectura ya la usa' else 'solo cálculo: si está conforme, cambie guardar a true y Run otra vez' end,
    'dias', jsonb_build_object('desde', desde, 'hasta', hasta, 'horas_con_lecturas', round(cubiertas, 1)),
    'contado', jsonb_build_object('consultas', round(api), 'lecturas_con_fotos', round(fotos), 'datos_bytes_promedio', round(datos)),
    'calcula', jsonb_build_object('bytes_por_consulta', round(bpc), 'bytes_registro_por_consulta', round(brc),
                                  'bytes_cache_por_lectura_foto', round(bcf), 'factor_respaldo', round(fr, 3),
                                  'dia_ciclo', coalesce(dia_ciclo, cal.dia_ciclo)),
    'antes', jsonb_build_object('calibrada', cal.calibrada, 'bytes_por_consulta', cal.bytes_por_consulta,
                                'bytes_registro_por_consulta', cal.bytes_registro_por_consulta,
                                'bytes_cache_por_lectura_foto', cal.bytes_cache_por_lectura_foto, 'factor_respaldo', cal.factor_respaldo,
                                'dia_ciclo', cal.dia_ciclo),
    'avisos', to_jsonb(avisos));
  if guardar then
    insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto,
                                            factor_respaldo, dia_ciclo, nota)
    values (true, round(bpc), round(brc), round(bcf), round(fr, 3), coalesce(dia_ciclo, cal.dia_ciclo),
            left(format('calibrada con Usage del %s al %s: Egress %s GB, Cached %s GB, Shared Pooler %s GB, Logs %s GB; %s consultas',
                        desde, hasta, egress_gb, cached_gb, pooler_gb, logs_gb, round(api)), 500))
    returning id into nid;
    res := res || jsonb_build_object('nueva', nid);
  end if;
  perform set_config('canopy.calibrar_resultado', res::text, true);
end $$;
select coalesce(nullif(current_setting('canopy.calibrar_resultado', true), '')::jsonb,
                '{"estado": "REVISAR: el pegado no corrió como una sola ejecución; repítalo completo, sin seleccionar"}'::jsonb) as calibracion;
