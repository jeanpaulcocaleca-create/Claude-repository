/* =====================================================================================================
   Canopy OS · VIGÍA DE CAÍDA (versión 4 del plan del corte de noviembre; guía: ops/vigia/INSTALAR.md)
   Un programa corto de Google Apps Script en la cuenta de Google del DUEÑO. Cada 5 minutos hace UNA consulta pequeña a
   la API pública del café (la función canopy_schema_version, con la llave pública: la misma que ya está en
   website/config.js) y distingue:
     ok            la API contestó con un número (la versión de la base)
     cuota         HTTP 402: Supabase restringió la organización por cuota (lo del 24 al 29 de noviembre)
     http          otro código HTTP (401 llave, 5xx servidor, 540 proyecto pausado…)
     tiempo        no contestó a tiempo
     sin-respuesta no hubo respuesta (nombre, conexión)
     rara          contestó 200 pero no con un número
   Escribe a DOS correos (propiedades CORREO_1 y CORREO_2) tras 2 fallas seguidas (10 minutos), UNA vez por episodio;
   otro correo cuando vuelve (2 respuestas buenas seguidas); y uno cada semana, «sigo vigilando», que prueba que el vigía
   sigue vivo (si pasan 8 días sin él, el vigía está detenido). Guarda su estado en las propiedades del script.
   Cuida los cupos gratuitos de Apps Script (100 destinatarios de correo al día en una cuenta personal): como mucho
   MAX_CORREOS_DIA correos al día por su cuenta, y nunca más de lo que MailApp dice que queda.
   No se conecta a nada más, no guarda contraseñas y no usa ninguna llave secreta.
   Lo que se prueba en la computadora (tests/ops/test-vigia.js) son las funciones puras: clasificar, decidir y los textos.
   ===================================================================================================== */

var VIGIA = {
  version: 1,
  fallasParaAvisar: 2,        // fallas seguidas antes del correo de caída (2 × 5 min = 10 min)
  okParaVolver: 2,            // respuestas buenas seguidas antes del correo de vuelta
  semanaMs: 7 * 24 * 3600000, // «sigo vigilando» cada 7 días
  maxCorreosDia: 8,           // por día de Costa Rica (2 destinatarios cada uno: 16 de los 100 del cupo de Google)
  simulacroMs: 16 * 60000,    // el simulacro: 16 minutos contra una dirección que nunca contesta (3 sondeos; 2 bastan)
  crMs: -6 * 3600000          // Costa Rica: UTC-6 todo el año
};

/* ---------------------------------------------------------------- puras (se prueban en node) */

/* the settings the owner pasted, checked; never the key in a message */
function vigiaConfig(p) {
  p = p || {};
  var url = String(p.SUPABASE_URL || '').trim().replace(/\/+$/, '');
  var key = String(p.SUPABASE_ANON_KEY || '').trim();
  var c1 = String(p.CORREO_1 || '').trim(), c2 = String(p.CORREO_2 || '').trim();
  var problemas = [];
  if (!/^https:\/\/[a-z0-9][a-z0-9.-]*[a-z0-9]$/i.test(url)) problemas.push('SUPABASE_URL debe ser https://<proyecto>.supabase.co');
  if (!/^(eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+|sb_publishable_[A-Za-z0-9_-]{10,})$/.test(key)) problemas.push('SUPABASE_ANON_KEY no parece la llave pública (empieza con eyJ o sb_publishable_)');
  if (/service_role/.test(key) || /^sb_secret_/.test(key)) problemas.push('SUPABASE_ANON_KEY es una llave SECRETA: bórrela de aquí y use la pública');
  var correo = /^[^\s@,;]+@[^\s@,;]+\.[^\s@,;]+$/;
  if (!correo.test(c1)) problemas.push('CORREO_1 no es un correo');
  if (!correo.test(c2)) problemas.push('CORREO_2 no es un correo');
  if (correo.test(c1) && c1.toLowerCase() === c2.toLowerCase()) problemas.push('CORREO_1 y CORREO_2 son el mismo: ponga a una segunda persona');
  return { url: url, key: key, para: [c1, c2], problemas: problemas };
}

/* one probe's outcome, from what UrlFetchApp returned (or the error it threw) */
function vigiaClasificar(r) {
  if (!r) return { clase: 'sin-respuesta', detalle: 'sin respuesta' };
  if (r.error !== undefined && r.error !== null) {
    var m = String(r.error && r.error.message || r.error);
    if (/timeout|timed out|tiempo de espera|deadline/i.test(m)) return { clase: 'tiempo', detalle: 'no contestó a tiempo' };
    return { clase: 'sin-respuesta', detalle: 'sin respuesta (' + m.replace(/https?:\/\/\S+/g, '‹dirección›').slice(0, 120) + ')' };
  }
  var code = Number(r.code);
  if (code === 402) return { clase: 'cuota', detalle: 'HTTP 402: Supabase restringió el servicio por cuota' };
  if (code === 200) {
    var t = String(r.body == null ? '' : r.body).trim();
    if (/^\d{1,4}$/.test(t)) return { clase: 'ok', detalle: 'versión de la base ' + t, version: Number(t) };
    return { clase: 'rara', detalle: 'HTTP 200 sin la versión de la base (' + (t ? t.length + ' caracteres' : 'vacía') + ')' };
  }
  var que = code === 401 || code === 403 ? ': la llave pública fue rechazada (¿cambió?)'
          : code === 540 ? ': el proyecto está pausado'
          : code >= 500 ? ': error del servidor' : code === 404 ? ': no encontró la función (¿migraciones?)' : '';
  return { clase: 'http', detalle: 'HTTP ' + (isFinite(code) ? code : '?') + que };
}

function vigiaDiaCR(ms) { return new Date(ms + VIGIA.crMs).toISOString().slice(0, 10); }
function vigiaHoraCR(ms) {
  if (!isFinite(ms)) return '?';
  var d = new Date(ms + VIGIA.crMs).toISOString();
  return d.slice(0, 10) + ' ' + d.slice(11, 16) + ' (Costa Rica)';
}
function vigiaDuracion(ms) {
  var min = Math.max(0, Math.round(ms / 60000));
  if (min < 60) return min + ' min';
  var h = Math.floor(min / 60), r = min % 60;
  return h < 48 ? h + ' h ' + r + ' min' : Math.floor(h / 24) + ' días ' + (h % 24) + ' h';
}

function vigiaEstadoNuevo(ahora) {
  return { v: VIGIA.version, desde: ahora, sondeos: 0, fallasSeguidas: 0, okSeguidos: 0, ultimoOk: null, ultimaFalla: null,
           episodio: null, semanal: ahora, semana: { sondeos: 0, fallas: 0, episodios: 0 }, correosDia: { dia: vigiaDiaCR(ahora), n: 0, retenidos: 0 } };
}

/* THE decision. estado: what PropertiesService kept (or null); s: vigiaClasificar(...); ahora: ms; opts: {simulacro: bool}.
   Returns { estado, correos: [{tipo, asunto, cuerpo}] }. Never sends: the caller does, within the quota. */
function vigiaDecidir(estado, s, ahora, opts) {
  opts = opts || {};
  var e = estado && estado.v === VIGIA.version ? JSON.parse(JSON.stringify(estado)) : vigiaEstadoNuevo(ahora);
  var correos = [];
  var marca = opts.simulacro ? ' (SIMULACRO)' : '';
  if (!e.correosDia || e.correosDia.dia !== vigiaDiaCR(ahora)) e.correosDia = { dia: vigiaDiaCR(ahora), n: 0, retenidos: (e.correosDia && e.correosDia.retenidos) || 0 };
  e.sondeos++; e.semana.sondeos++;
  if (e.vueltaPendiente && s.clase === 'ok') { correos.push(e.vueltaPendiente); e.vueltaPendiente = null; }   // held yesterday by the cap
  if (s.clase === 'ok') {
    e.fallasSeguidas = 0; e.okSeguidos++; e.ultimoOk = ahora;
    if (e.episodio && e.okSeguidos === 1) e.episodio.primerOk = ahora;
    if (e.episodio && e.okSeguidos >= VIGIA.okParaVolver) {
      var ep = e.episodio, volvio = ep.primerOk || ahora;
      if (ep.avisado) {
        correos.push({ tipo: 'vuelta', asunto: 'Canopy: el sistema del café VOLVIÓ a responder' + (ep.simulacro ? ' (SIMULACRO)' : ''),
          cuerpo: ['El sistema del café (Supabase) responde otra vez desde ' + vigiaHoraCR(volvio) + '.',
                   'Estuvo sin responder unos ' + vigiaDuracion(volvio - ep.desde) + ', desde ' + vigiaHoraCR(ep.desde) + '.',
                   'Lo que se vio: ' + ep.clases.join(', ') + '. Última falla: ' + ep.ultimoDetalle + '.',
                   '',
                   'Qué hacer ahora: abra la Caja en cada aparato y revise que diga «en línea» y suba sus ventas pendientes;',
                   'el Reloj de marcas; y la tarjeta «Respaldos» de Inicio mañana. Si hubo 402, mire Usage y Billing en Supabase.',
                   'Guía: docs/ACTIVACION-AVISOS.md («Qué hacer con un aviso»).'].join('\n') });
      }
      e.episodio = null;
    }
  } else {
    e.okSeguidos = 0; e.fallasSeguidas++; e.ultimaFalla = ahora; e.semana.fallas++;
    if (!e.episodio) { e.episodio = { desde: ahora, avisado: false, clases: [], ultimoDetalle: '', simulacro: !!opts.simulacro }; e.semana.episodios++; }
    e.episodio.primerOk = null;
    e.vueltaPendiente = null;   // a «back» e-mail held by the cap is no longer true: it is down again
    var epi = e.episodio;
    if (epi.clases.indexOf(s.clase) < 0) epi.clases.push(s.clase);
    epi.ultimoDetalle = s.detalle;
    if (!epi.avisado && e.fallasSeguidas >= VIGIA.fallasParaAvisar) {
      epi.avisado = true;
      var cuota = s.clase === 'cuota';
      correos.push({ tipo: 'caida', asunto: (cuota ? 'URGENTE Canopy: Supabase cortó el servicio por CUOTA (402)' : 'Canopy: el sistema del café NO responde') + marca,
        cuerpo: ['El vigía no recibe respuesta buena del sistema del café desde ' + vigiaHoraCR(epi.desde) + ' (' + e.fallasSeguidas + ' intentos seguidos, cada 5 minutos).',
                 'Lo que ve: ' + s.detalle + '.',
                 e.ultimoOk ? 'La última respuesta buena fue a las ' + vigiaHoraCR(e.ultimoOk) + '.' : 'Todavía no hubo ninguna respuesta buena desde que se instaló.',
                 '',
                 cuota ? 'Es el mismo corte del 24 al 29 de noviembre: Supabase rechaza TODO por cuota. Con la versión 1 publicada, las cajas siguen vendiendo'
                       + ' con lo guardado; sin ella, notas en papel (docs/RECUPERACION-CORTE-2026-11.md). El Reloj NO guarda marcas: use la hoja de papel.'
                       + ' Para quitarlo ya: Supabase → Billing → Upgrade a Pro (si está en el plan gratuito),'
                       + ' o revise el tope de gasto (Spend Cap) si ya está en Pro.'
                       : 'Puede ser Supabase, internet de Google o la llave pública. Revise status.supabase.com y abra la Caja en un aparato.',
                 'No se mandará otro correo por esta caída; sí uno cuando vuelva.',
                 'Guía: docs/ACTIVACION-AVISOS.md («Qué hacer con un aviso»).'].join('\n') });
    }
  }
  /* the weekly «still watching» */
  if (ahora - e.semanal >= VIGIA.semanaMs) {
    var w = e.semana, lineas = ['El vigía de caída sigue funcionando. Esta semana: ' + w.sondeos + ' revisiones, ' + w.fallas + ' sin respuesta buena, '
               + w.episodios + (w.episodios === 1 ? ' caída.' : ' caídas.'),
               e.episodio ? 'AHORA MISMO el sistema NO responde, desde ' + vigiaHoraCR(e.episodio.desde) + ' (' + e.episodio.ultimoDetalle + ').'
                          : 'Última respuesta buena: ' + vigiaHoraCR(e.ultimoOk) + '.'];
    if (e.correosDia.retenidos) lineas.push('Correos no enviados por el tope diario desde el último resumen: ' + e.correosDia.retenidos + '.');
    lineas.push('', 'Llega cada 7 días. Si no llega, el vigía está detenido: ops/vigia/INSTALAR.md, «Si el vigía se detiene».');
    correos.push({ tipo: 'semanal', asunto: 'Canopy: el vigía sigue vigilando', cuerpo: lineas.join('\n') });
    e.semanal = ahora; e.semana = { sondeos: 0, fallas: 0, episodios: 0 }; e.correosDia.retenidos = 0;
  }
  return { estado: e, correos: correos };
}

/* how many of these e-mails may go today: our own daily cap and what Google says is left (2 recipients each).
   What is held must not leave the owner believing the wrong thing: a held «NO responde» is tried again on every probe
   while the outage lasts (it goes out as soon as the cap allows, the next Costa Rica day); a held «VOLVIÓ» waits in the
   state and goes out then, unless it is down again by that time; a held weekly is only counted (next week's comes). */
function vigiaFiltrarCupo(estado, correos, quedanDestinatarios, destinatarios) {
  var enviar = [], retener = [];
  correos.forEach(function (c) {
    var puede = estado.correosDia.n < VIGIA.maxCorreosDia && (quedanDestinatarios === null || quedanDestinatarios >= destinatarios);
    if (puede) { enviar.push(c); estado.correosDia.n++; if (quedanDestinatarios !== null) quedanDestinatarios -= destinatarios; return; }
    retener.push(c);
    var nuevo = !c.reintento;
    if (c.tipo === 'caida' && estado.episodio) { nuevo = !estado.episodio.retenido; estado.episodio.retenido = true; estado.episodio.avisado = false; }
    if (c.tipo === 'vuelta') { c.reintento = true; estado.vueltaPendiente = c; }
    if (nuevo) estado.correosDia.retenidos++;
  });
  return { enviar: enviar, retener: retener };
}

/* ---------------------------------------------------------------- Apps Script (lo que corre en Google) */

function vigiaPropiedades_() { return PropertiesService.getScriptProperties(); }
function vigiaLeerEstado_(props) {
  try { var v = JSON.parse(props.getProperty('ESTADO') || 'null'); return v && typeof v === 'object' ? v : null; } catch (e) { return null; }
}
function vigiaSondear_(cfg, ahora, props) {
  var hasta = Number(props.getProperty('SIMULACRO_HASTA') || 0);
  var url = ahora < hasta ? 'https://simulacro.invalid/rest/v1/rpc/canopy_schema_version'      // the drill: an address that never answers
                          : cfg.url + '/rest/v1/rpc/canopy_schema_version';
  try {
    var res = UrlFetchApp.fetch(url, { method: 'get', muteHttpExceptions: true, followRedirects: false, validateHttpsCertificates: true,
                                       headers: { apikey: cfg.key, Authorization: 'Bearer ' + cfg.key, Accept: 'application/json' } });
    return { simulacro: ahora < hasta, r: { code: res.getResponseCode(), body: String(res.getContentText()).slice(0, 200) } };
  } catch (err) {
    return { simulacro: ahora < hasta, r: { error: err } };
  }
}
function vigiaEnviar_(cfg, c) {
  MailApp.sendEmail({ to: cfg.para.join(','), subject: c.asunto, body: c.cuerpo + '\n\n— Vigía de caída de Canopy OS (cuenta de Google del dueño)' });
}

/* every 5 minutes (the trigger instalar() creates) */
function vigilar() {
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(20000)) return;   // the previous run is still going: skip this one
  try {
    var props = vigiaPropiedades_(), cfg = vigiaConfig(props.getProperties());
    if (cfg.problemas.length) { console.error('Vigía sin configurar: ' + cfg.problemas.join('; ')); throw new Error('Vigía sin configurar: ' + cfg.problemas.join('; ')); }
    var ahora = Date.now();
    var p = vigiaSondear_(cfg, ahora, props);
    var s = vigiaClasificar(p.r);
    var d = vigiaDecidir(vigiaLeerEstado_(props), s, ahora, { simulacro: p.simulacro });
    var quedan = null;
    try { quedan = MailApp.getRemainingDailyQuota(); } catch (e) { quedan = null; }
    var f = vigiaFiltrarCupo(d.estado, d.correos, quedan, cfg.para.length);
    f.enviar.forEach(function (c) { vigiaEnviar_(cfg, c); });
    props.setProperty('ESTADO', JSON.stringify(d.estado));
    console.log('sondeo: ' + s.clase + ' · ' + s.detalle + (f.enviar.length ? ' · correos: ' + f.enviar.map(function (c) { return c.tipo; }).join(',') : '')
                + (f.retener.length ? ' · retenidos por el tope: ' + f.retener.length : ''));
  } finally { lock.releaseLock(); }
}

/* once, by the owner: checks the settings, creates the 5-minute trigger (only one), probes once and sends a first e-mail */
function instalar() {
  var props = vigiaPropiedades_(), cfg = vigiaConfig(props.getProperties());
  if (cfg.problemas.length) throw new Error('Corrija las propiedades del script: ' + cfg.problemas.join('; '));
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'vigilar') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('vigilar').timeBased().everyMinutes(5).create();
  var ahora = Date.now(), p = vigiaSondear_(cfg, ahora, props), s = vigiaClasificar(p.r);
  props.setProperty('ESTADO', JSON.stringify(vigiaEstadoNuevo(ahora)));
  vigiaEnviar_(cfg, { asunto: 'Canopy: vigía de caída instalado', cuerpo:
    ['El vigía de caída quedó instalado: revisa el sistema del café cada 5 minutos.',
     'Primera revisión, ' + vigiaHoraCR(ahora) + ': ' + (s.clase === 'ok' ? 'bien (' + s.detalle + ')' : 'FALLA: ' + s.detalle) + '.',
     'Si una persona de las dos no recibió este correo, revise su carpeta de spam y márquelo como «No es spam».',
     'Haga el simulacro (ops/vigia/INSTALAR.md, paso 5) para probar el correo de caída y el de vuelta.'].join('\n') });
  console.log('Instalado. Primera revisión: ' + s.clase + ' · ' + s.detalle);
}

/* the drill: for the next 16 minutes the probe asks an address that never answers (not the café's), so the real path
   runs: 2 failures → the «NO responde» e-mail (SIMULACRO) → back → the «VOLVIÓ» e-mail (SIMULACRO). Nothing of the café
   is touched; the real watch goes on during and after. */
function simulacroCompleto() {
  var props = vigiaPropiedades_(), cfg = vigiaConfig(props.getProperties());
  if (cfg.problemas.length) throw new Error('Corrija las propiedades del script: ' + cfg.problemas.join('; '));
  props.setProperty('SIMULACRO_HASTA', String(Date.now() + VIGIA.simulacroMs));
  console.log('Simulacro en marcha hasta ' + vigiaHoraCR(Date.now() + VIGIA.simulacroMs) + ': en unos 10 minutos llega «NO responde (SIMULACRO)» y unos 15 minutos después «VOLVIÓ a responder (SIMULACRO)».');
}

/* removes the trigger (to stop the watch); its state stays */
function desinstalar() {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'vigilar') ScriptApp.deleteTrigger(t); });
  console.log('Vigía detenido: ya no revisa. Para volver: instalar().');
}

if (typeof module !== 'undefined') module.exports = { VIGIA: VIGIA, vigiaConfig: vigiaConfig, vigiaClasificar: vigiaClasificar, vigiaDecidir: vigiaDecidir,
  vigiaFiltrarCupo: vigiaFiltrarCupo, vigiaEstadoNuevo: vigiaEstadoNuevo, vigiaHoraCR: vigiaHoraCR, vigiaDuracion: vigiaDuracion };
