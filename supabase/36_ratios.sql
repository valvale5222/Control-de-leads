-- =====================================================================
-- 36: Ratios por oportunidad
--
-- Agrega la columna jsonb `ratios` a oportunidades. La llena la pestaña
-- «Ratios» de la ficha y la lee la vista general «Ratios» del panel:
--   {
--     "v":   {"pe":kW eléctricos, "cf":kW frigoríficos, "at":m² de alcance,
--             "ar":m² refrigerados, "sp":m² de paneles,
--             "eq":USD suministro de equipos, "ins":USD instalación,
--             "gg":USD gastos generales},
--     "na":  ["claves marcadas «No aplica»"],
--     "tipo": "Tipo de proyecto",
--     "act": {"f":"AAAA-MM-DD", "por":"usuario", "ronda":n}
--   }
--   · Un campo sin dato no está en "v" (un vacío nunca se guarda como 0).
--   · NULL = la oportunidad no tiene ratios cargados.
--   · El importe total es la columna `importe` (opción principal): los
--     ratios se calculan en el panel y no se guardan.
--
-- Permisos: los de siempre. Quien edita el Planner (admin, editor,
-- gerencia) edita los ratios. El ejecutivo los edita solo en SUS
-- oportunidades, igual que «Información general» (34): se suma `ratios` a
-- las columnas que el trigger le deja cambiar. Nada más cambia.
--
-- Requiere 01, 31 y 34. Idempotente. No borra ni modifica datos.
-- Ejecutar en Supabase: SQL Editor -> pegar y Run.
-- =====================================================================

do $$
begin
  if to_regprocedure('public.es_ejecutivo()') is null then
    raise exception 'Falta correr 31_perfiles_permisos.sql.';
  end if;
  if to_regprocedure('public.oportunidades_limitar_ejecutivo()') is null then
    raise exception 'Falta correr 34_ejecutivo_edicion_acotada.sql.';
  end if;
end $$;


-- 1) Columna (nullable, sin default: NULL = sin ratios).
alter table public.oportunidades add column if not exists ratios jsonb;

comment on column public.oportunidades.ratios is
  'Ratios: parámetros técnicos (kW, m²) y partidas de referencia (USD) de la oportunidad. NULL = sin datos. Ver supabase/36_ratios.sql.';


-- 2) Ejecutivo: misma función de 34, con `ratios` entre las columnas de sus
--    oportunidades.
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
                          ratios}';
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
