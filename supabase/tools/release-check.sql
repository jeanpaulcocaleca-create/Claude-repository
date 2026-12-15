-- =====================================================================================================
-- Canopy OS · revisión de una versión (SOLO LECTURA: no cambia nada, no muestra ventas, nombres ni PINs)
-- Supabase → SQL Editor → New query → pegar → Run. Copie la celda del resultado si se la piden.
--
-- Muestra
--   * qué migraciones están aplicadas y cuáles faltan (0000 a la última de esta versión);
--   * los interruptores (ajustes) y las confirmaciones registradas;
--   * las funciones que la página necesita y no existen (functions_missing): las de la lista de abajo, entre ellas las
--     siete de la 0046.
--     No están las de la 0044 (avisos_inicio, pantalla_sello), las de la 0045 (caja_en_vivo, cocina_en_vivo,
--     consultas_horario, consultas_horario_cafe) ni las de la 0047 (sitio_menu, sitio_tablero, sitio_pantalla,
--     sitio_menu_habitacion, sitio_vivo, sitio_publicacion): sus páginas siguen sin ellas, leyendo como antes, y
--     migrations_missing ya dice si la 0044, la 0045 y la 0047 están aplicadas. Con la 0045 aplicada y la 0046 todavía
--     no (paso 7 del orden), functions_missing muestra las siete de la 0046: es lo esperado;
--   * funciones de la API que cualquiera sin iniciar sesión podría ejecutar (debe estar vacío salvo las públicas
--     del menú, los pedidos de habitación y lo que leen las pantallas de los clientes, pantalla_datos y, desde la 0044,
--     su sello «¿cambió algo?», pantalla_sello; desde la 0047, las lecturas públicas de forma fija sitio_*);
--   * tablas que cualquiera sin iniciar sesión puede leer, enteras o algunas columnas (anon_reads_tables: hoy las seis
--     del menú, el tablero, los ajustes y el chat; vacío después del contrato de la versión 7,
--     supabase/contrato/0048_sitio_contrato.sql), si las tablas NUEVAS de public nacerán legibles sin sesión
--     (anon_reads_new_tables: hoy true; false después del contrato) y las reglas de Storage que dejan LISTAR las fotos
--     del menú sin sesión (anon_lists_menu_photos: hoy «menu photos read»; vacío después del contrato);
--   * tablas expuestas sin RLS (debe estar vacío);
--   * Storage (storage_buckets_missing y storage_policies_missing deben estar vacíos, receipt_upload_rule_current en
--     true): el depósito de facturas de gastos y sus dos reglas (desde la 0015), la regla de subida de la 0025, y las
--     reglas de fotos del menú solo si existe ese depósito (menu_photos_bucket; un proyecto de PRUEBAS no lo tiene).
-- Las listas van en orden de bytes (collate "C"): el mismo resultado en cualquier servidor, sea cual sea su idioma.
-- =====================================================================================================
with expected as (select generate_series(0, 47) as v),
applied as (select version from canopy.migrations),
needed(fn) as (values
  ('pos_record_sale'), ('pos_record_tender'), ('register_open'), ('register_close'), ('register_expected'), ('register_today'),
  ('manager_void_order'), ('manager_refund_order'), ('order_search'), ('order_reprint'), ('pos_operator_start'), ('fx_today'), ('fx_rate_set'),
  ('settings_get'), ('setting_set'), ('compliance_confirm'), ('po_receive_delivery'), ('stock_count'), ('stock_waste'),
  ('acct_overview'), ('acct_post_days'), ('acct_entry_post'), ('acct_entry_reverse'), ('acct_journal_reverse'), ('acct_trial_balance'), ('acct_income_statement'),
  ('acct_balance_sheet'), ('acct_cash_flow'), ('acct_journal'), ('expense_save'), ('expense_attach'), ('expense_list'), ('tax_summary'),
  ('supplier_invoice_save'), ('supplier_payment_save'), ('ap_aging'), ('iva_report'), ('inventory_valuation'), ('product_profitability'),
  ('einvoice_list'), ('register_cash_move'), ('register_cash_moves'), ('cash_reconciliation'), ('cash_payouts'),
  ('bank_overview'), ('bank_import'), ('bank_post'), ('timesheet'), ('timesheet_approve'), ('payroll_prepare'), ('payroll_post'), ('labor_cost'), ('payroll_month_report'), ('aguinaldo_estimate'),
  ('dashboard_today'), ('sales_patterns'), ('trends_monthly'), ('supplier_insights'), ('stock_forecast'),
  ('po_receive_and_settle'), ('po_receipt_settle'), ('po_receipt_pay'), ('po_history'), ('po_pending'),
  ('recipe_save'), ('recipes_autolink_pin'), ('pin_lock_clear'), ('access_lock_all'),
  ('vendors_list'), ('vendor_save'), ('vendor_defaults_save'), ('vendor_history'), ('purchases_list'), ('sales_by_method'), ('cash_position'),
  ('period_compare'), ('acct_audit'), ('expense_pay'), ('expense_payment_void'), ('expense_schedule_save'), ('expense_schedule_void'),
  ('expense_schedules_list'), ('expense_due'),
  ('pantalla_datos'), ('pantallas_estado'), ('pantalla_guardar'), ('diapositiva_guardar'), ('diapositiva_estado'),
  ('descuento_estado'), ('descuento_autorizar'), ('descuento_liberar'), ('descuento_quitar_cuenta'), ('descuentos_informe'),
  ('descuento_cupo_devolver'), ('descuento_caja_registrar'), ('descuento_caja_volver'), ('descuento_cajas'),
  ('descuento_caja_reanudar'), ('descuento_caja_quitar'),
  ('turno_aqui'), ('turno_desde_caja'), ('turno_estado'), ('turno_terminar'), ('proveedores_lista'), ('proveedores_por_recibir'),
  ('proveedor_ficha'), ('proveedor_pedido'), ('proveedor_historial'), ('proveedores_alertas'), ('proveedor_guardar'), ('proveedor_producto_guardar'),
  ('proveedor_borrador_guardar'), ('proveedor_borrador_descartar'), ('proveedor_pedido_crear'), ('proveedor_pedido_editar'),
  ('proveedor_pedido_cancelar'), ('proveedor_pedido_cerrar'), ('proveedor_pedido_confirmar'), ('proveedor_pedido_asignar'),
  ('proveedor_recibir'), ('proveedor_recepcion_corregir'), ('proveedor_factura_registrar'), ('proveedor_factura_anular'),
  ('proveedor_anticipos_aplicar'), ('proveedor_pago_registrar'), ('proveedor_pago_anular'), ('proveedores_bitacora'),
  ('papel_interruptor_estado'), ('papel_interruptor'), ('papel_dia'), ('papel_registrar'), ('papel_anular'), ('papel_asentar'),
  ('reloj_guardadas_estado'), ('reloj_guardada_subir'), ('reloj_marcar'), ('reloj_guardada_confirmar'), ('reloj_guardadas_lista'),
  ('reloj_guardadas_revisar'), ('reloj_guardadas_periodo')),
menu_photos as (select exists (select 1 from storage.buckets where id = 'menu-photos') as present),
storage_rules(name) as (select policyname from pg_policies where schemaname = 'storage' and tablename = 'objects')
select jsonb_pretty(jsonb_build_object(
  'checked_at', now(),
  'migrations_applied', (select coalesce(jsonb_agg(version order by version), '[]') from applied),
  'migrations_missing', (select coalesce(jsonb_agg(v order by v), '[]') from expected where v not in (select version from applied)),
  'settings', (select coalesce(jsonb_object_agg(d.key, coalesce(s.value, d.default_value)), '{}')
                 from canopy.setting_defs d left join public.settings s on s.key = d.key),
  'confirmations', (select coalesce(jsonb_agg(jsonb_build_object('key', key, 'by', confirmed_by, 'at', confirmed_at) order by key collate "C"), '[]')
                      from public.compliance_confirmations),
  'functions_missing', (select coalesce(jsonb_agg(fn order by fn collate "C"), '[]') from needed
                         where not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = needed.fn)),
  'anon_can_run', (select coalesce(jsonb_agg(p.proname order by p.proname collate "C"), '[]')
                     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                    where n.nspname = 'public' and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype
                      and has_function_privilege('anon', p.oid, 'execute') and p.prosecdef),
  'anon_reads_tables', (select coalesce(jsonb_agg(c.relname order by c.relname collate "C"), '[]')
                          from pg_class c join pg_namespace n on n.oid = c.relnamespace
                         where n.nspname = 'public' and c.relkind in ('r', 'p', 'v', 'm', 'f')
                           and (has_table_privilege('anon', c.oid, 'select') or has_any_column_privilege('anon', c.oid, 'select'))),
  'anon_reads_new_tables', (select exists (select 1 from pg_default_acl d, aclexplode(d.defaclacl) a
                              where d.defaclrole = 'postgres'::regrole and d.defaclnamespace = 'public'::regnamespace and d.defaclobjtype = 'r'
                                and a.grantee = 'anon'::regrole and a.privilege_type = 'SELECT')),
  'anon_lists_menu_photos', (select coalesce(jsonb_agg(p.policyname order by p.policyname collate "C"), '[]') from pg_policies p
                              where p.schemaname = 'storage' and p.tablename = 'objects' and p.cmd in ('SELECT', 'ALL')
                                and p.roles && array['anon', 'public']::name[]
                                and (p.qual is null or btrim(p.qual) in ('true', '(true)') or p.qual like '%menu-photos%')),
  'tables_without_rls', (select coalesce(jsonb_agg(c.relname order by c.relname collate "C"), '[]')
                           from pg_class c join pg_namespace n on n.oid = c.relnamespace
                          where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity),
  'ledger', jsonb_build_object('entries', (select count(*) from acct.entries), 'unbalanced', (
      select count(*) from (select entry_id from acct.lines group by entry_id having sum(debit) <> sum(credit)) u)),
  'backups_last_ok', (select max(finished_at) from canopy.backup_runs where status = 'ok'),
  'menu_photos_bucket', (select present from menu_photos),
  'storage_buckets_missing', (select coalesce(jsonb_agg(b order by b collate "C"), '[]') from (values ('expense-receipts')) x(b)
                               where 15 in (select version from applied) and not exists (select 1 from storage.buckets where id = x.b)),
  'storage_policies_missing', (select coalesce(jsonb_agg(p order by p collate "C"), '[]') from (values
                                 ('expense receipts read', 15 in (select version from applied)), ('expense receipts add', 15 in (select version from applied)),
                                 ('menu photos read', (select present from menu_photos)), ('menu photos owner write', (select present from menu_photos)),
                                 ('screen photos owner write', 36 in (select version from applied))) x(p, wanted)
                                where wanted and p not in (select name from storage_rules)),
  -- 0025: uploads only into the folder of an expense that has no file yet
  'receipt_upload_rule_current', (select case when 25 in (select version from applied) then coalesce((
      select strpos(with_check, '_receipt_slot_open') > 0 from pg_policies
       where schemaname = 'storage' and tablename = 'objects' and policyname = 'expense receipts add'), false) end)
)) as release_check;
