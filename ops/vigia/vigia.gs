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
   Cuida los cupos gratuitos de Apps Script (100 destinatarios de correo al día en una cuenta personal) SIN callar lo
   importante (revisión del 2026-12-09):
     * un 402 (URGENTE) sale siempre: solo lo detiene el cupo que Google dice que queda;
     * una caída de 30 minutos o más sale siempre, y la vuelta de una caída avisada también, dejando una reserva de
       RESERVA_DESTINATARIOS en el cupo de Google para los 402;
     * solo las caídas CORTAS (menos de 30 minutos, sin 402) tienen un tope propio: MAX_AVISOS_CORTOS_DIA al día; después,
       un solo correo «sube y baja» ese día, y una caída corta que se alarga a 30 minutos sale igual.
   No se conecta a nada más, no guarda contraseñas y no usa ninguna llave secreta (revisa que la llave sea la pública).
   El simulacro corre APARTE: mientras dura, el vigía sigue revisando el sistema de verdad cada 5 minutos.
   Versión 7 (opcional, docs/ACTIVACION-SITIO-PUBLICO.md): con la propiedad PUBLICADO_URL (la dirección del lugar donde
   el publicador pone la copia del menú, la misma que «publico» en website/config.js), una vez por hora lee su
   manifiesto.json (público, sin llave) y escribe UN correo si la copia lleva más de PUBLICADO_HORAS horas sin moverse
   (8 por defecto) o no se puede leer dos horas seguidas, y otro cuando vuelve a moverse.
   Lo que se prueba en la computadora (tests/ops/test-vigia.js) son las funciones puras: clasificar, decidir y los textos,
   y el programa entero con dobles de Google.
   ===================================================================================================== */

var VIGIA = {
  version: 2,
  fallasParaAvisar: 2,        // fallas seguidas antes del correo de caída (2 × 5 min = 10 min)
  okParaVolver: 2,            // respuestas buenas seguidas antes del correo de vuelta
  semanaMs: 7 * 24 * 3600000, // «sigo vigilando» cada 7 días
  largaMs: 30 * 60000,        // una caída de 30 minutos o más se avisa siempre (aunque el día ya tuvo caídas cortas)
  maxAvisosCortosDia: 3,      // caídas cortas (sin 402) avisadas por día de Costa Rica; después, un «sube y baja»
  reservaDestinatarios: 20,   // lo que se deja del cupo de Google para los 402 (10 correos de 2 destinatarios)
  simulacroMs: 16 * 60000,    // el simulacro: 16 minutos contra una dirección que nunca contesta (3 sondeos; 2 bastan)
  crMs: -6 * 3600000,         // Costa Rica: UTC-6 todo el año
  publicadoCadaMs: 3600000,   // versión 7: la copia publicada se revisa una vez por hora (si hay PUBLICADO_URL)
  publicadoHoras: 8           // … y se avisa si lleva más de 8 horas sin moverse (el publicador la reescribe cada 6 como máximo)
};

/* ---------------------------------------------------------------- puras (se prueban en node) */

/* base64url → text (only ASCII matters: a Supabase key's middle part is JSON); null when it is not base64url */
function vigiaB64url(s) {
  var abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_', out = '', buf = 0, bits = 0;
  s = String(s).replace(/=+$/, '');
  for (var i = 0; i < s.length; i++) {
    var v = abc.indexOf(s.charAt(i));
    if (v < 0) return null;
    buf = (buf << 6) | v; bits += 6;
    if (bits >= 8) { bits -= 8; out += String.fromCharCode((buf >> bits) & 255); buf &= (1 << bits) - 1; }
  }
  return out;
}
/* what a key says it is, read from the key itself (a JWT carries its role in its middle part, base64url-encoded: the
   text «service_role» never appears in it as such) */
function vigiaLlave(key) {
  if (/^sb_secret_/.test(key)) return { tipo: 'secreta' };
  if (/^sb_publishable_[A-Za-z0-9_-]{10,}$/.test(key)) return { tipo: 'publica' };
  var p = String(key).split('.');
  if (p.length !== 3 || !/^eyJ/.test(p[0])) return { tipo: 'rara' };
  var txt = vigiaB64url(p[1]), j = null;
  try { j = txt === null ? null : JSON.parse(txt); } catch (e) { j = null; }
  if (!j || typeof j !== 'object') return { tipo: 'rara' };
  if (j.role === 'anon') return { tipo: 'publica', ref: typeof j.ref === 'string' ? j.ref : null };
  return { tipo: j.role === 'service_role' ? 'secreta' : 'otra', rol: String(j.role).slice(0, 40) };
}

/* the settings the owner pasted, checked; never the key in a message */
function vigiaConfig(p) {
  p = p || {};
  var url = String(p.SUPABASE_URL || '').trim().replace(/\/+$/, '');
  var key = String(p.SUPABASE_ANON_KEY || '').trim();
  var c1 = String(p.CORREO_1 || '').trim(), c2 = String(p.CORREO_2 || '').trim();
  var problemas = [];
  if (!/^https:\/\/[a-z0-9][a-z0-9.-]*[a-z0-9]$/i.test(url)) problemas.push('SUPABASE_URL debe ser https://<proyecto>.supabase.co');
  var ll = key ? vigiaLlave(key) : { tipo: 'rara' };
  if (ll.tipo === 'secreta') problemas.push('SUPABASE_ANON_KEY es una llave SECRETA: bórrela de aquí y use la pública');
  else if (ll.tipo === 'otra') problemas.push('SUPABASE_ANON_KEY no es la llave pública (dice ser «' + ll.rol + '»): use la de website/config.js');
  else if (ll.tipo === 'rara') problemas.push('SUPABASE_ANON_KEY no parece la llave pública (empieza con eyJ o sb_publishable_; péguela completa)');
  else if (ll.ref) {
    var m = /^https:\/\/([a-z0-9]+)\.supabase\.co$/i.exec(url);
    if (m && m[1].toLowerCase() !== ll.ref.toLowerCase()) problemas.push('SUPABASE_ANON_KEY es de otro proyecto que SUPABASE_URL');
  }
  var correo = /^[^\s@,;]+@[^\s@,;]+\.[^\s@,;]+$/;
  if (!correo.test(c1)) problemas.push('CORREO_1 no es un correo');
  if (!correo.test(c2)) problemas.push('CORREO_2 no es un correo');
  if (correo.test(c1) && c1.toLowerCase() === c2.toLowerCase()) problemas.push('CORREO_1 y CORREO_2 son el mismo: ponga a una segunda persona');
  /* version 7, optional: the published place (empty: not watched) and how many hours it may stay still */
  /* a wrong one never stops the outage watch itself: the copy is just not watched, and instalar() says why */
  var pub = String(p.PUBLICADO_URL || '').trim().replace(/\/+$/, ''), pubMal = null;
  if (pub && !/^https:\/\/[^\s?#]+$/i.test(pub)) {
    pubMal = 'PUBLICADO_URL debe ser la dirección https del lugar publicado (la de «publico» en website/config.js), o quedar vacía';
    pub = '';
  }
  var horas = Number(p.PUBLICADO_HORAS);
  return { url: url, key: key, para: [c1, c2], problemas: problemas, publicado: pub, publicadoProblema: pubMal,
           publicadoHoras: isFinite(horas) && horas >= 1 && horas <= 72 ? horas : VIGIA.publicadoHoras };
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

function vigiaCorreosDia(ahora, antes) {
  return { dia: vigiaDiaCR(ahora), n: 0, cortos: 0, intermitente: false, retenidos: (antes && antes.retenidos) || 0 };
}
function vigiaEstadoNuevo(ahora) {
  return { v: VIGIA.version, desde: ahora, sondeos: 0, fallasSeguidas: 0, cuotaSeguidas: 0, okSeguidos: 0, ultimoOk: null, ultimaFalla: null,
           episodio: null, semanal: ahora, semana: { sondeos: 0, fallas: 0, episodios: 0 }, correosDia: vigiaCorreosDia(ahora) };
}

function vigiaTextoCuota_() {
  return 'Es el mismo corte del 24 al 29 de noviembre: Supabase rechaza TODO por cuota. Con la versión 1 publicada, las cajas siguen vendiendo'
       + ' con lo guardado; sin ella, notas en papel (docs/RECUPERACION-CORTE-2026-11.md). El Reloj NO guarda marcas: use la hoja de papel.'
       + ' Para quitarlo ya: Supabase → Billing → Upgrade a Pro (si está en el plan gratuito),'
       + ' o revise el tope de gasto (Spend Cap) si ya está en Pro.';
}

/* THE decision. estado: what PropertiesService kept (or null); s: vigiaClasificar(...); ahora: ms; opts: {simulacro: bool}.
   Returns { estado, correos: [{tipo, asunto, cuerpo, prioridad, corta, simulacro}] }. Never sends: the caller does, after
   vigiaFiltrarCupo. prioridad 'cuota' = a 402 (only Google's own limit stops it); corta = a caída under 30 minutes. */
function vigiaDecidir(estado, s, ahora, opts) {
  opts = opts || {};
  var e = estado && estado.v === VIGIA.version ? JSON.parse(JSON.stringify(estado)) : vigiaEstadoNuevo(ahora);
  var correos = [];
  var sim = !!opts.simulacro, marca = sim ? ' (SIMULACRO)' : '';
  if (!e.correosDia || e.correosDia.dia !== vigiaDiaCR(ahora)) e.correosDia = vigiaCorreosDia(ahora, e.correosDia);
  e.sondeos++; e.semana.sondeos++;
  if (e.vueltaPendiente && s.clase === 'ok') { correos.push(e.vueltaPendiente); e.vueltaPendiente = null; }   // held by Google's limit
  if (s.clase === 'ok') {
    e.fallasSeguidas = 0; e.cuotaSeguidas = 0; e.okSeguidos++; e.ultimoOk = ahora;
    if (e.episodio && e.okSeguidos === 1) e.episodio.primerOk = ahora;
    if (e.episodio && e.okSeguidos >= VIGIA.okParaVolver) {
      var ep = e.episodio, volvio = ep.primerOk || ahora;
      if (ep.avisado) {
        correos.push({ tipo: 'vuelta', prioridad: 'normal', simulacro: sim, asunto: 'Canopy: el sistema del café VOLVIÓ a responder' + marca,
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
    e.cuotaSeguidas = s.clase === 'cuota' ? (e.cuotaSeguidas || 0) + 1 : 0;
    if (!e.episodio) { e.episodio = { desde: ahora, avisado: false, urgente: false, clases: [], ultimoDetalle: '' }; e.semana.episodios++; }
    e.episodio.primerOk = null;
    e.vueltaPendiente = null;   // a «back» e-mail held is no longer true: it is down again
    var epi = e.episodio;
    if (epi.clases.indexOf(s.clase) < 0) epi.clases.push(s.clase);
    epi.ultimoDetalle = s.detalle;
    var cuota = s.clase === 'cuota';
    if (!epi.avisado && e.fallasSeguidas >= VIGIA.fallasParaAvisar) {
      epi.avisado = true; epi.urgente = cuota;
      correos.push({ tipo: 'caida', prioridad: cuota ? 'cuota' : 'normal', corta: !cuota && ahora - epi.desde < VIGIA.largaMs, simulacro: sim,
        asunto: (cuota ? 'URGENTE Canopy: Supabase cortó el servicio por CUOTA (402)' : 'Canopy: el sistema del café NO responde') + marca,
        cuerpo: ['El vigía no recibe respuesta buena del sistema del café desde ' + vigiaHoraCR(epi.desde) + ' (' + e.fallasSeguidas + ' intentos seguidos, cada 5 minutos).',
                 'Lo que ve: ' + s.detalle + '.',
                 e.ultimoOk ? 'La última respuesta buena fue a las ' + vigiaHoraCR(e.ultimoOk) + '.' : 'Todavía no hubo ninguna respuesta buena desde que se instaló.',
                 '',
                 cuota ? vigiaTextoCuota_()
                       : 'Puede ser Supabase, internet de Google o la llave pública. Revise status.supabase.com y abra la Caja en un aparato.',
                 cuota ? 'No se mandará otro correo por esta caída; sí uno cuando vuelva.'
                       : 'No se mandará otro correo por esta caída, salvo si pasa a ser un 402 (cuota); sí uno cuando vuelva.',
                 'Guía: docs/ACTIVACION-AVISOS.md («Qué hacer con un aviso»).'].join('\n') });
    } else if (epi.avisado && !epi.urgente && cuota && e.cuotaSeguidas >= VIGIA.fallasParaAvisar) {
      /* an outage first seen as a timeout or an HTTP error became a 402: that one is URGENTE, once */
      epi.urgente = true;
      correos.push({ tipo: 'escalada', prioridad: 'cuota', simulacro: sim, asunto: 'URGENTE Canopy: Supabase cortó el servicio por CUOTA (402)' + marca,
        cuerpo: ['La caída avisada desde ' + vigiaHoraCR(epi.desde) + ' ahora es un 402: Supabase restringió el servicio por cuota (' + e.cuotaSeguidas + ' intentos seguidos).',
                 '',
                 vigiaTextoCuota_(),
                 'No se mandará otro correo por esta caída; sí uno cuando vuelva.',
                 'Guía: docs/ACTIVACION-AVISOS.md («Qué hacer con un aviso»).'].join('\n') });
    }
  }
  /* the weekly «still watching» (the real watch only, never the drill's state) */
  if (!sim && ahora - e.semanal >= VIGIA.semanaMs) {
    var w = e.semana, lineas = ['El vigía de caída sigue funcionando. Esta semana: ' + w.sondeos + ' revisiones, ' + w.fallas + ' sin respuesta buena, '
               + w.episodios + (w.episodios === 1 ? ' caída.' : ' caídas.'),
               e.episodio ? 'AHORA MISMO el sistema NO responde, desde ' + vigiaHoraCR(e.episodio.desde) + ' (' + e.episodio.ultimoDetalle + ').'
                          : 'Última respuesta buena: ' + vigiaHoraCR(e.ultimoOk) + '.'];
    if (e.correosDia.retenidos) lineas.push('Avisos no enviados (caídas cortas de días que «subían y bajaban», o el cupo de Google agotado) desde el último resumen: ' + e.correosDia.retenidos + '.');
    lineas.push('', 'Llega cada 7 días. Si no llega, el vigía está detenido: ops/vigia/INSTALAR.md, «Si el vigía se detiene».');
    correos.push({ tipo: 'semanal', prioridad: 'normal', asunto: 'Canopy: el vigía sigue vigilando', cuerpo: lineas.join('\n') });
    e.semanal = ahora; e.semana = { sondeos: 0, fallas: 0, episodios: 0 }; e.correosDia.retenidos = 0;
  }
  return { estado: e, correos: correos };
}

/* which of these e-mails go now. estado: the REAL watch's state (its daily counters; a held caída is tried again on the
   next probe); quedan: the recipients Google says are left today (null if unknown); destinatarios: 2.
   * a 402 (prioridad 'cuota'): whenever Google has room for it — never held by this script's own limits;
   * a short caída (under 30 minutes, no 402): up to maxAvisosCortosDia a day; the first one held that day sends instead a
     single «sube y baja» e-mail, and the held one is tried again on each probe: once the outage lasts 30 minutes it goes;
   * everything else (a long caída, a «back» of an alerted caída, the weekly, the drill): whenever Google has room
     beyond the reserve kept for 402s.
   What is held must not leave the owner believing the wrong thing: a held «VOLVIÓ» waits in the state and goes out with
   the next good answer, unless it is down again by then; a held weekly is only counted (next week's comes). */
function vigiaFiltrarCupo(estado, correos, quedan, destinatarios) {
  var enviar = [], retener = [], cd = estado.correosDia;
  function cabe(conReserva) {
    return quedan === null || quedan === undefined || quedan - destinatarios >= (conReserva ? VIGIA.reservaDestinatarios : 0);
  }
  function mandar(c) { enviar.push(c); cd.n++; if (quedan !== null && quedan !== undefined) quedan -= destinatarios; }
  correos.slice().sort(function (a, b) { return (a.prioridad === 'cuota' ? 0 : 1) - (b.prioridad === 'cuota' ? 0 : 1); }).forEach(function (c) {
    var puede = c.prioridad === 'cuota' ? cabe(false)
              : c.tipo === 'caida' && c.corta && !c.simulacro ? cabe(true) && (cd.cortos || 0) < VIGIA.maxAvisosCortosDia
              : cabe(true);
    if (puede) { mandar(c); if (c.tipo === 'caida' && c.corta && !c.simulacro) cd.cortos = (cd.cortos || 0) + 1; return; }
    retener.push(c);
    if (c.simulacro) { cd.retenidos++; return; }   // a drill that did not fit: the owner runs it again another day
    var nuevo = !c.reintento;
    if ((c.tipo === 'caida' || c.tipo === 'escalada') && estado.episodio) {
      nuevo = !estado.episodio.retenido; estado.episodio.retenido = true;
      if (c.tipo === 'caida') estado.episodio.avisado = false; else estado.episodio.urgente = false;   // asked again on the next probe
      /* the first short outage held today: one «sube y baja» e-mail instead, once a day */
      if (c.tipo === 'caida' && c.corta && !cd.intermitente && cabe(true)) {
        cd.intermitente = true;
        mandar({ tipo: 'intermitente', prioridad: 'normal', asunto: 'Canopy: el sistema del café sube y baja',
          cuerpo: ['Hoy el sistema del café dejó de responder ' + ((cd.cortos || 0) + 1) + ' veces por ratos cortos (la última desde '
                   + vigiaHoraCR(estado.episodio.desde) + ': ' + estado.episodio.ultimoDetalle + ').',
                   'Ya se avisaron ' + (cd.cortos || 0) + '. Hasta mañana NO se avisa cada caída corta: solo una que dure 30 minutos o más,'
                   + ' y siempre un 402 (cuota).',
                   'Puede ser la conexión de Google o de Supabase. Revise status.supabase.com y abra la Caja en un aparato.',
                   'Guía: docs/ACTIVACION-AVISOS.md («Qué hacer con un aviso»).'].join('\n') });
      }
    }
    if (c.tipo === 'vuelta') { c.reintento = true; estado.vueltaPendiente = c; }
    if (nuevo) cd.retenidos++;
  });
  return { enviar: enviar, retener: retener };
}

/* ---------------------------------------------------------------- versión 7: la copia publicada (opcional) */

/* what <PUBLICADO_URL>/manifiesto.json says (r: what UrlFetchApp returned, or the error it threw): al-dia, quieto (the
   copy is older than `horas`: the publisher stopped, failed or was switched off), sin-copia (no manifest, or unreadable),
   sin-respuesta (the place did not answer) */
function vigiaPublicadoClasificar(r, ahora, horas) {
  horas = horas || VIGIA.publicadoHoras;
  if (!r || (r.error !== undefined && r.error !== null)) return { clase: 'sin-respuesta', detalle: 'el lugar publicado no contestó' };
  var code = Number(r.code);
  if (code !== 200) return { clase: 'sin-copia', detalle: 'HTTP ' + (isFinite(code) ? code : '?')
    + (code === 404 ? ': no hay manifiesto.json (¿se apagó GitHub Pages o cambió la dirección?)' : '') };
  var m = null;
  try { m = JSON.parse(String(r.body)); } catch (e) { m = null; }
  var t = m && m.v === 1 && typeof m.leido_en === 'string' ? Date.parse(m.leido_en) : NaN;
  if (!isFinite(t)) return { clase: 'sin-copia', detalle: 'manifiesto.json ilegible' };
  var edad = ahora - t;
  if (edad > horas * 3600000) return { clase: 'quieto', detalle: 'la copia es de ' + vigiaHoraCR(t) + ' (hace ' + vigiaDuracion(edad) + ')', leido: t };
  return { clase: 'al-dia', detalle: 'copia de ' + vigiaHoraCR(t), leido: t };
}
/* one e-mail when the copy stops (at once if the manifest itself is too old; after two hourly checks if it cannot be
   read), one when it moves again. est: PUBLICADO_ESTADO (or null) */
function vigiaPublicadoDecidir(est, s, ahora) {
  var e = est && est.v === 1 ? JSON.parse(JSON.stringify(est)) : { v: 1, revisado: 0, avisado: false, desde: null, fallas: 0, detalle: '' };
  var correos = [];
  e.revisado = ahora;
  if (s.clase === 'al-dia') {
    if (e.avisado) correos.push({ tipo: 'publicador-vuelta', prioridad: 'normal', asunto: 'Canopy: la copia publicada del menú se actualiza otra vez',
      cuerpo: ['La copia del menú y las fotos que leen las páginas públicas se actualiza otra vez (' + s.detalle + ').',
               'Estuvo detenida desde ' + vigiaHoraCR(e.desde) + ' (' + e.detalle + ').',
               'Guía: docs/ACTIVACION-SITIO-PUBLICO.md («Si el publicador se detiene»).'].join('\n') });
    e.avisado = false; e.desde = null; e.fallas = 0; e.detalle = '';
    return { estado: e, correos: correos };
  }
  e.fallas = (e.fallas || 0) + 1; e.detalle = s.detalle;
  if (!e.desde) e.desde = ahora;
  if (!e.avisado && (s.clase === 'quieto' || e.fallas >= 2)) {
    e.avisado = true;
    correos.push({ tipo: 'publicador', prioridad: 'normal', asunto: 'Canopy: la copia publicada del menú está DETENIDA',
      cuerpo: ['La copia del menú y las fotos que leen las páginas públicas (versión 7) no se actualiza: ' + s.detalle + '.',
               '',
               'Las páginas NO muestran nada viejo: comparan cada parte con la base y, si no coincide, la leen de la base como antes.',
               'Pero así cada visita vuelve a gastar la cuota de la base, y las fotos nuevas salen de Supabase.',
               'Qué revisar: en el repositorio separado, pestaña Actions → «Publicar menú y fotos». En rojo: abra la última corrida y',
               'lea su resumen (dice por qué no publicó). Apagado («disabled»): GitHub lo apaga tras 60 días sin actividad; botón «Enable workflow».',
               'No se mandará otro correo por esto; sí uno cuando se actualice otra vez.',
               'Guía: docs/ACTIVACION-SITIO-PUBLICO.md («Si el publicador se detiene»).'].join('\n') });
  }
  return { estado: e, correos: correos };
}

/* ---------------------------------------------------------------- Apps Script (lo que corre en Google) */

function vigiaPropiedades_() { return PropertiesService.getScriptProperties(); }
function vigiaLeerEstado_(props, nombre) {
  try { var v = JSON.parse(props.getProperty(nombre || 'ESTADO') || 'null'); return v && typeof v === 'object' ? v : null; } catch (e) { return null; }
}
function vigiaSondear_(cfg, url) {
  try {
    var res = UrlFetchApp.fetch(url, { method: 'get', muteHttpExceptions: true, followRedirects: false, validateHttpsCertificates: true,
                                       headers: { apikey: cfg.key, Authorization: 'Bearer ' + cfg.key, Accept: 'application/json' } });
    return { code: res.getResponseCode(), body: String(res.getContentText()).slice(0, 200) };
  } catch (err) {
    return { error: err };
  }
}
function vigiaLeerPublicado_(url, ahora) {   /* the published place is public: no key is ever sent to it */
  try {
    var res = UrlFetchApp.fetch(url + '/manifiesto.json?vigia=' + Math.floor(ahora / 60000), { method: 'get', muteHttpExceptions: true,
                                followRedirects: false, validateHttpsCertificates: true, headers: { Accept: 'application/json' } });
    return { code: res.getResponseCode(), body: String(res.getContentText()).slice(0, 20000) };
  } catch (err) {
    return { error: err };
  }
}
function vigiaEnviar_(cfg, c) {
  MailApp.sendEmail({ to: cfg.para.join(','), subject: c.asunto, body: c.cuerpo + '\n\n— Vigía de caída de Canopy OS (cuenta de Google del dueño)' });
}

/* every 5 minutes (the trigger instalar() creates). The real system is probed EVERY time, also during a drill: the drill
   runs beside it, with its own state (SIMULACRO_ESTADO) and an address that never answers. */
function vigilar() {
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(20000)) return;   // the previous run is still going: skip this one
  try {
    var props = vigiaPropiedades_(), cfg = vigiaConfig(props.getProperties());
    if (cfg.problemas.length) { console.error('Vigía sin configurar: ' + cfg.problemas.join('; ')); throw new Error('Vigía sin configurar: ' + cfg.problemas.join('; ')); }
    var ahora = Date.now();
    var s = vigiaClasificar(vigiaSondear_(cfg, cfg.url + '/rest/v1/rpc/canopy_schema_version'));
    var d = vigiaDecidir(vigiaLeerEstado_(props), s, ahora, {});
    var correos = d.correos.slice(), log = 'sondeo: ' + s.clase + ' · ' + s.detalle;
    /* the drill, if one is running: its own probe and its own state */
    var hasta = Number(props.getProperty('SIMULACRO_HASTA') || 0), est = vigiaLeerEstado_(props, 'SIMULACRO_ESTADO'), ds = null;
    if (ahora < hasta || (est && est.episodio)) {
      var ss = ahora < hasta ? vigiaClasificar(vigiaSondear_(cfg, 'https://simulacro.invalid/rest/v1/rpc/canopy_schema_version'))
                             : { clase: 'ok', detalle: 'fin del simulacro' };
      ds = vigiaDecidir(est, ss, ahora, { simulacro: true });
      correos = correos.concat(ds.correos);
      log += ' · simulacro: ' + ss.clase;
    }
    /* version 7: the published copy, once an hour, only with PUBLICADO_URL */
    var dp = null;
    if (cfg.publicadoProblema) console.error('Copia publicada sin vigilar: ' + cfg.publicadoProblema);
    if (cfg.publicado) {
      var pe = vigiaLeerEstado_(props, 'PUBLICADO_ESTADO');
      if (!pe || ahora - (Number(pe.revisado) || 0) >= VIGIA.publicadoCadaMs - 60000) {
        var ps = vigiaPublicadoClasificar(vigiaLeerPublicado_(cfg.publicado, ahora), ahora, cfg.publicadoHoras);
        dp = vigiaPublicadoDecidir(pe, ps, ahora);
        correos = correos.concat(dp.correos);
        log += ' · copia publicada: ' + ps.clase;
      }
    }
    var quedan = null;
    try { quedan = MailApp.getRemainingDailyQuota(); } catch (e) { quedan = null; }
    var f = vigiaFiltrarCupo(d.estado, correos, quedan, cfg.para.length);
    f.enviar.forEach(function (c) { vigiaEnviar_(cfg, c); });
    props.setProperty('ESTADO', JSON.stringify(d.estado));
    if (dp) {
      /* held by Google's limit: asked again at the next hourly check */
      if (f.retener.some(function (c) { return c.tipo === 'publicador'; })) dp.estado.avisado = false;
      if (pe && f.retener.some(function (c) { return c.tipo === 'publicador-vuelta'; })) { dp.estado = JSON.parse(JSON.stringify(pe)); dp.estado.revisado = 0; }
      props.setProperty('PUBLICADO_ESTADO', JSON.stringify(dp.estado));
    }
    if (ds && (ahora < hasta || ds.estado.episodio)) props.setProperty('SIMULACRO_ESTADO', JSON.stringify(ds.estado));
    else if (ds || est || hasta) { props.deleteProperty('SIMULACRO_ESTADO'); props.deleteProperty('SIMULACRO_HASTA'); }
    console.log(log + (f.enviar.length ? ' · correos: ' + f.enviar.map(function (c) { return c.tipo + (c.simulacro ? '(simulacro)' : ''); }).join(',') : '')
                + (f.retener.length ? ' · retenidos: ' + f.retener.length : ''));
  } finally { lock.releaseLock(); }
}

/* once, by the owner: checks the settings, creates the 5-minute trigger (only one), probes once and sends a first e-mail */
function instalar() {
  var props = vigiaPropiedades_(), cfg = vigiaConfig(props.getProperties());
  if (cfg.publicadoProblema) cfg.problemas.push(cfg.publicadoProblema);
  if (cfg.problemas.length) throw new Error('Corrija las propiedades del script: ' + cfg.problemas.join('; '));
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'vigilar') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('vigilar').timeBased().everyMinutes(5).create();
  var ahora = Date.now(), s = vigiaClasificar(vigiaSondear_(cfg, cfg.url + '/rest/v1/rpc/canopy_schema_version'));
  props.setProperty('ESTADO', JSON.stringify(vigiaEstadoNuevo(ahora)));
  /* version 7: with PUBLICADO_URL, the published copy read once now (then once an hour) */
  var pl = [];
  props.deleteProperty('PUBLICADO_ESTADO');
  if (cfg.publicado) {
    var ps = vigiaPublicadoClasificar(vigiaLeerPublicado_(cfg.publicado, ahora), ahora, cfg.publicadoHoras);
    props.setProperty('PUBLICADO_ESTADO', JSON.stringify(vigiaPublicadoDecidir(null, ps, ahora).estado));
    pl.push('Copia publicada del menú (se revisa una vez por hora): ' + (ps.clase === 'al-dia' ? 'bien (' + ps.detalle + ')' : 'FALLA: ' + ps.detalle) + '.');
  }
  vigiaEnviar_(cfg, { asunto: 'Canopy: vigía de caída instalado', cuerpo:
    ['El vigía de caída quedó instalado: revisa el sistema del café cada 5 minutos.',
     'Primera revisión, ' + vigiaHoraCR(ahora) + ': ' + (s.clase === 'ok' ? 'bien (' + s.detalle + ')' : 'FALLA: ' + s.detalle) + '.'].concat(pl).concat([
     'Si una persona de las dos no recibió este correo, revise su carpeta de spam y márquelo como «No es spam».',
     'Haga el simulacro (ops/vigia/INSTALAR.md, paso 5) para probar el correo de caída y el de vuelta.']).join('\n') });
  console.log('Instalado. Primera revisión: ' + s.clase + ' · ' + s.detalle);
}

/* the drill: for the next 16 minutes a SECOND probe asks an address that never answers (not the café's), with its own
   state, so the real path runs: 2 failures → the «NO responde» e-mail (SIMULACRO) → back → the «VOLVIÓ» e-mail
   (SIMULACRO). Nothing of the café is touched, and the real watch goes on during and after: a real outage that starts
   during the drill gets its own e-mail (a 402 its URGENTE). */
function simulacroCompleto() {
  var props = vigiaPropiedades_(), cfg = vigiaConfig(props.getProperties());
  if (cfg.problemas.length) throw new Error('Corrija las propiedades del script: ' + cfg.problemas.join('; '));
  props.deleteProperty('SIMULACRO_ESTADO');
  props.setProperty('SIMULACRO_HASTA', String(Date.now() + VIGIA.simulacroMs));
  console.log('Simulacro en marcha hasta ' + vigiaHoraCR(Date.now() + VIGIA.simulacroMs) + ': en unos 10 minutos llega «NO responde (SIMULACRO)» y unos 15 minutos después «VOLVIÓ a responder (SIMULACRO)». El vigía de verdad sigue revisando.');
}

/* removes the trigger (to stop the watch); its state stays */
function desinstalar() {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'vigilar') ScriptApp.deleteTrigger(t); });
  console.log('Vigía detenido: ya no revisa. Para volver: instalar().');
}

if (typeof module !== 'undefined') module.exports = { VIGIA: VIGIA, vigiaConfig: vigiaConfig, vigiaClasificar: vigiaClasificar, vigiaDecidir: vigiaDecidir,
  vigiaFiltrarCupo: vigiaFiltrarCupo, vigiaEstadoNuevo: vigiaEstadoNuevo, vigiaHoraCR: vigiaHoraCR, vigiaDuracion: vigiaDuracion,
  vigiaLlave: vigiaLlave, vigiaB64url: vigiaB64url, vigiaPublicadoClasificar: vigiaPublicadoClasificar, vigiaPublicadoDecidir: vigiaPublicadoDecidir };
