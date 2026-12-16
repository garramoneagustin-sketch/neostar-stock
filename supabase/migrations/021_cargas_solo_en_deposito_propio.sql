-- 021 — Cada usuario con depósito asignado carga/ajusta stock SOLO en su depósito
-- Pedido de Agustín (16/12/2026): «Lo que carga Santi, solo en Santa Fe; lo que carga Noe, solo en Cañada.
-- Que no se crucen los materiales de cada uno.»
--
-- Regla (can_load_stock):
--   · admin (Agustín): en cualquier lado.
--   · editor o usuario de depósito CON depósito asignado (Santi → Santa Fe, Noe → Cañada):
--       solo su depósito y los concesionarios que ese depósito abastece (p. ej. Kia Santa Fe).
--       Nunca en Depósito Rosario ni en otro depósito.
--   · editor SIN depósito asignado (Virginia, Mailen, …): en cualquier lado (como hasta ahora).
--
-- Se controla en un solo lugar: antes de registrar un movimiento de carga o ajuste
-- (ajuste, conteo físico, «+ Cargar stock», stock inicial al crear un material, importación)
-- y antes de registrar un «Ingreso de mercadería» (que suma a Rosario).
-- NO cambia envíos, retiros, entregas, eventos ni recepciones.
-- Sesiones sin usuario (SQL Editor / mantenimiento) no se controlan.
-- Solo crea funciones y triggers. No borra nada.

create or replace function public.can_load_stock(p_dest uuid)
 returns boolean
 language sql
 stable
 security definer
 set search_path to 'public'
as $function$
  select case
    when public.app_role() = 'admin' then true
    when public.app_role() in ('editor','punto') and public.app_destination() is not null then
      p_dest is not null and (
        p_dest = public.app_destination()
        or exists (select 1 from public.destinations x where x.id = p_dest and x.supplied_by_id = public.app_destination())
      )
    else public.is_staff()
  end
$function$;

create or replace function public.guard_load_movement()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_dest uuid; v_name text;
begin
  if new.type not in ('ajuste', 'ingreso_punto', 'stock_inicial') then return new; end if;
  if auth.uid() is null then return new; end if;
  v_dest := case new.type when 'ingreso_punto' then new.destino_id when 'ajuste' then new.origen_id else null end;
  if not public.can_load_stock(v_dest) then
    select name into v_name from public.destinations where id = public.app_destination();
    raise exception 'Tu usuario solo puede cargar o ajustar stock en % (y sus concesionarios). Si es de otro depósito, avisale a quien lo maneja.',
      coalesce(v_name, 'tu depósito');
  end if;
  return new;
end; $function$;

drop trigger if exists movements_guard_load on public.movements;
create trigger movements_guard_load before insert on public.movements
  for each row execute function public.guard_load_movement();

create or replace function public.guard_load_restock()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_name text;
begin
  if auth.uid() is null then return new; end if;
  if not public.can_load_stock(null) then
    select name into v_name from public.destinations where id = public.app_destination();
    raise exception 'Tu usuario no registra ingresos en Depósito Rosario: solo carga stock en %.', coalesce(v_name, 'tu depósito');
  end if;
  return new;
end; $function$;

drop trigger if exists restocks_guard_load on public.restocks;
create trigger restocks_guard_load before insert on public.restocks
  for each row execute function public.guard_load_restock();

grant execute on function public.can_load_stock(uuid) to authenticated;
