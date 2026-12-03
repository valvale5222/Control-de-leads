-- =====================================================================
-- 37: Importe referencial
--
-- Marca el importe de una oportunidad como REFERENCIAL: todavía no hay
-- cotización, pero el importe se carga igual para que cuente y se vea. El
-- panel lo muestra con una etiqueta pequeña «Referencial» junto al importe.
--   importe_referencial = true  -> importe referencial (sin cotización)
--   importe_referencial = NULL  -> importe normal (como hasta ahora)
--
-- Permisos: los de siempre. Quien edita el Planner lo cambia; el ejecutivo
-- solo en SUS oportunidades, como el resto de «Información general» (34):
-- se suma la columna a las que el trigger le deja cambiar.
--
-- Requiere 36. Idempotente. No borra ni modifica datos.
-- Ejecutar en Supabase: SQL Editor -> pegar y Run.
-- =====================================================================

do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'oportunidades' and column_name = 'ratios'
  ) then
    raise exception 'Falta correr 36_ratios.sql.';
  end if;
end $$;


-- 1) Columna (nullable, sin default: NULL = importe normal).
alter table public.oportunidades add column if not exists importe_referencial boolean;

comment on column public.oportunidades.importe_referencial is
  'true = importe referencial (aún sin cotización). NULL = importe normal. Ver supabase/37_importe_referencial.sql.';


-- 2) Ejecutivo: misma función de 36, con `importe_referencial` entre las
--    columnas de sus oportunidades.
create or replace function public.oportunidades_limitar_ejecutivo()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_cambiadas text[];
  v_revision  text[] := '{prioridad_tablero,semana_revision,secuencia_semana,updated_at}';
  v_info      text[] := '{cliente,cliente_id,proyecto,contacto,importe,valor_no_frio_eemm,valor_no_frio_oocc,
                          margen_comercial,refrigerante,refrigerante_otro,f_inicio,fecha_seguimiento,
                          fecha_comprometida_cliente,etapa,estado_operativo,segmento_cliente,sector,productos,
                          productos_otro,probabilidad_cierre,mes_cierre,duracion_proyecto,zona,region,cotizaciones,
                          ratios,importe_referencial}';
  v_mia       boolean;
begin
  if not public.es_ejecutivo() or public.puede_editar() then return new; end if;

  v_mia := public.mi_codigo_comercial() is not null
           and old.kam is not distinct from public.mi_codigo_comercial();

  select coalesce(array_agg(n.key), '{}') into v_cambiadas
  from jsonb_each(to_jsonb(new)) n
  join jsonb_each(to_jsonb(old)) o using (key)
  where n.value is distinct from o.value;

  if exists (
    select 1 from unnest(v_cambiadas) c
    where c <> all (v_revision)
      and (not v_mia or c <> all (v_info))
  ) then
    raise exception 'Tu perfil solo edita la Información general y los Ratios de tus oportunidades y el orden de la Revisión semanal.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;


-- Recargar el esquema de PostgREST para que vea la columna nueva.
notify pgrst, 'reload schema';
