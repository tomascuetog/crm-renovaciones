-- ===== Tablero: KPIs y gráficos en una sola llamada =====
create or replace function public.tablero(p_cementerio int default null, p_tramite int default null)
returns jsonb language plpgsql stable set search_path = public as $$
declare r jsonb; anio int := extract(year from current_date)::int; deuda_ini numeric;
begin
  with base as (
    select * from public.v_ubicacion
    where (p_cementerio is null or cementerio_id = p_cementerio) and (p_tramite is null or tramite_tipo_id = p_tramite)
  ), deu as (select * from base where periodos > 0),
  pag as (
    select b.* from public.boleta b join base on base.id = b.ubicacion_id
    where b.estado = 'Pagada' and b.fecha_pago is not null
  )
  select jsonb_build_object(
    'total_deuda', coalesce((select sum(deuda) from deu), 0),
    'total_periodos', coalesce((select sum(periodos) from deu), 0),
    'total_deudores', (select count(distinct coalesce(titular_id::text, id::text)) from deu),
    'ubicaciones_deudoras', (select count(*) from deu),
    'ingresos_anio', coalesce((select sum(monto) from pag where extract(year from fecha_pago) = anio), 0),
    'boletas_pagadas_anio', (select count(*) from pag where extract(year from fecha_pago) = anio),
    'por_cementerio', coalesce((select jsonb_agg(x order by x.deuda desc) from (
        select cementerio as nombre, sum(deuda) as deuda, count(*) as ubicaciones from deu group by cementerio) x), '[]'::jsonb),
    'antiguedad', coalesce((select jsonb_agg(x order by x.orden) from (
        select least(periodos, 4) as orden, case when periodos >= 4 then '4+ años' when periodos = 1 then '1 año' else periodos || ' años' end as nombre,
               count(*) as ubicaciones, sum(deuda) as deuda
        from deu group by 1, 2) x), '[]'::jsonb),
    'cobrado_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select extract(month from fecha_pago)::int as mes, sum(monto) as monto from pag
        where extract(year from fecha_pago) = anio group by 1) x), '[]'::jsonb),
    'vence_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select to_char(date_trunc('month', vencimiento), 'YYYY-MM') as mes, sum(tarifa) as monto, count(*) as ubicaciones
        from base where vencimiento >= current_date and vencimiento < (date_trunc('month', current_date) + interval '4 months')
        group by 1) x), '[]'::jsonb)
  ) into r;

  select deuda_total into deuda_ini from public.snapshot_deuda
  where fecha <= make_date(anio, 1, 31) and extract(year from fecha) = anio order by fecha limit 1;
  -- Sin foto al 1/1: se estima como deuda actual + lo cobrado en el año
  r := r || jsonb_build_object('deuda_inicio_anio', coalesce(deuda_ini, (r->>'total_deuda')::numeric + (r->>'ingresos_anio')::numeric),
                               'deuda_inicio_estimada', deuda_ini is null);
  return r;
end $$;

-- Foto diaria de la deuda (para el % de recupero)
create or replace function public.tomar_snapshot() returns void language sql set search_path = public as $$
  insert into public.snapshot_deuda (fecha, deuda_total, deudores, ubicaciones)
  select current_date, coalesce(sum(deuda), 0), count(distinct titular_id), count(*) from public.v_ubicacion where periodos > 0
  on conflict (fecha) do update set deuda_total = excluded.deuda_total, deudores = excluded.deudores, ubicaciones = excluded.ubicaciones;
$$;

-- ===== Importación del export del sistema de registros =====
-- filas: [{id_externo, cementerio, galeria_seccion, fila, numero, tipo, tramite, vencimiento, apellido, nombre, dni, email, telefono, domicilio}]
-- p_aplicar=false devuelve solo el resumen (vista previa) sin escribir nada.
create or replace function public.importar_filas(filas jsonb, p_aplicar boolean default false, p_archivo text default null)
returns jsonb language plpgsql set search_path = public as $$
declare
  f jsonb; n int := 0;
  nuevos int := 0; siguen int := 0; a_vigente int := 0; vigentes int := 0; contacto_cambiado int := 0; conflictos int := 0;
  errores jsonb := '[]'::jsonb; revisar jsonb := '[]'::jsonb;
  v_cem int; v_tra int; v_tit uuid; v_ub record; v_venc date; v_tipo text; v_dni text; v_tit_row record;
  era_deudor boolean; es_deudor boolean;
begin
  for f in select * from jsonb_array_elements(filas) loop
    n := n + 1;
    begin
      if coalesce(trim(f->>'id_externo'), '') = '' then
        errores := errores || jsonb_build_object('fila', n, 'error', 'Sin ID de ubicación'); continue;
      end if;
      if coalesce(trim(f->>'cementerio'), '') = '' or coalesce(trim(f->>'tramite'), '') = '' then
        errores := errores || jsonb_build_object('fila', n, 'id', f->>'id_externo', 'error', 'Falta cementerio o trámite'); continue;
      end if;
      v_venc := nullif(f->>'vencimiento', '')::date;
      v_dni := nullif(regexp_replace(coalesce(f->>'dni', ''), '\D', '', 'g'), '');
      v_tipo := coalesce(nullif(initcap(trim(f->>'tipo')), ''), 'Otro');
      if v_tipo = 'Boveda' then v_tipo := 'Bóveda'; end if;
      if v_tipo not in ('Nicho','Bóveda','Sepultura','Urna') then v_tipo := 'Otro'; end if;

      select * into v_ub from public.v_ubicacion where id_externo = trim(f->>'id_externo');
      era_deudor := coalesce(v_ub.periodos, 0) > 0;
      es_deudor := public.periodos_adeudados(v_venc, 12) > 0;

      if v_ub.id is null then
        if es_deudor then nuevos := nuevos + 1; else vigentes := vigentes + 1; end if;
      else
        if era_deudor and not es_deudor then
          a_vigente := a_vigente + 1;
          revisar := revisar || jsonb_build_object('id', v_ub.id_externo, 'titular', v_ub.apellido || ', ' || v_ub.nombre, 'situacion', 'Pasó a vigente');
        elsif es_deudor then siguen := siguen + 1;
        else vigentes := vigentes + 1; end if;
        if (nullif(f->>'telefono','') is not null and f->>'telefono' is distinct from v_ub.telefono)
           or (nullif(f->>'email','') is not null and lower(f->>'email') is distinct from lower(v_ub.email)) then
          if coalesce(v_ub.telefono, '') <> '' or coalesce(v_ub.email, '') <> '' then conflictos := conflictos + 1; end if;
          contacto_cambiado := contacto_cambiado + 1;
        end if;
      end if;

      if p_aplicar then
        insert into public.cementerio (nombre) values (initcap(trim(f->>'cementerio'))) on conflict (nombre) do nothing;
        select id into v_cem from public.cementerio where nombre = initcap(trim(f->>'cementerio'));
        insert into public.tramite_tipo (nombre) values (trim(f->>'tramite')) on conflict (nombre) do nothing;
        select id into v_tra from public.tramite_tipo where nombre = trim(f->>'tramite');

        v_tit := null;
        if v_dni is not null then select id into v_tit from public.titular where dni = v_dni; end if;
        if v_tit is null and v_ub.titular_id is not null then v_tit := v_ub.titular_id; end if;
        if v_tit is null then
          insert into public.titular (apellido, nombre, dni, email, telefono, domicilio)
          values (coalesce(nullif(trim(f->>'apellido'), ''), 'Sin nombre'), coalesce(trim(f->>'nombre'), ''), v_dni,
                  nullif(trim(f->>'email'), ''), nullif(trim(f->>'telefono'), ''), nullif(trim(f->>'domicilio'), ''))
          returning id into v_tit;
        else
          -- No se pisan datos de contacto cargados en el CRM: solo se completan los vacíos
          update public.titular set
            dni = coalesce(dni, v_dni),
            email = coalesce(nullif(email, ''), nullif(trim(f->>'email'), '')),
            telefono = coalesce(nullif(telefono, ''), nullif(trim(f->>'telefono'), '')),
            domicilio = coalesce(nullif(domicilio, ''), nullif(trim(f->>'domicilio'), ''))
          where id = v_tit;
        end if;

        insert into public.ubicacion (id_externo, cementerio_id, galeria_seccion, fila, numero, tipo, tramite_tipo_id, titular_id, vencimiento)
        values (trim(f->>'id_externo'), v_cem, nullif(f->>'galeria_seccion', ''), nullif(f->>'fila', ''), nullif(f->>'numero', ''), v_tipo, v_tra, v_tit, v_venc)
        on conflict (id_externo) do update set cementerio_id = excluded.cementerio_id, galeria_seccion = excluded.galeria_seccion,
          fila = excluded.fila, numero = excluded.numero, tipo = excluded.tipo, tramite_tipo_id = excluded.tramite_tipo_id,
          titular_id = excluded.titular_id, vencimiento = excluded.vencimiento;

        if v_ub.id is null then
          insert into public.evento (ubicacion_id, titular_id, tipo, detalle)
          select id, v_tit, 'alta', jsonb_build_object('archivo', p_archivo, 'deudor', es_deudor) from public.ubicacion where id_externo = trim(f->>'id_externo');
        elsif era_deudor and not es_deudor then
          insert into public.evento (ubicacion_id, titular_id, tipo, detalle)
          values (v_ub.id, v_tit, 'vigente', jsonb_build_object('archivo', p_archivo, 'vencimiento', v_venc, 'con_boleta_crm', coalesce(v_ub.pagado, false)));
          update public.caso set estado_final = 'Pagado' where ubicacion_id = v_ub.id and estado_final <> 'Pagado';
        end if;
      end if;
    exception when others then
      errores := errores || jsonb_build_object('fila', n, 'id', f->>'id_externo', 'error', sqlerrm);
    end;
  end loop;

  return jsonb_build_object('filas', n, 'nuevos', nuevos, 'siguen', siguen, 'pasaron_vigente', a_vigente, 'vigentes', vigentes,
    'contacto_cambiado', contacto_cambiado, 'conflictos', conflictos, 'errores', errores, 'revisar', revisar, 'aplicado', p_aplicar);
end $$;

create or replace function public.registrar_importacion(p_archivo text, p_totales jsonb) returns void language sql set search_path = public as $$
  insert into public.importacion (archivo, totales) values (p_archivo, p_totales);
$$;

revoke execute on all functions in schema public from anon, public;
grant execute on all functions in schema public to authenticated;
alter default privileges in schema public revoke execute on functions from anon, public;
alter default privileges in schema public revoke all on tables from anon;

-- Foto diaria de la deuda a las 03:00 (hora Argentina = 06:00 UTC)
create extension if not exists pg_cron;
select cron.schedule('snapshot_deuda_diario', '0 6 * * *', $$select public.tomar_snapshot()$$);
