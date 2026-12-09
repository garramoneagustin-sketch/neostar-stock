-- 020 — Usuarios de depósito (Cañada): cargar stock y dar de alta materiales en SU depósito
-- Pedido de Agustín (09/12/2026): habilitar las cargas completas a Noe (Cañada).
-- Santi (editor, Santa Fe) ya tenía todo como equipo de Marketing.
-- Solo crea/reemplaza funciones. No borra nada.

-- 1) «+ Cargar stock»: antes solo staff; ahora también el usuario de depósito sobre su propio depósito.
--    Lo que carga un usuario de depósito queda marcado para revisión de Marketing (needs_review).
create or replace function public.register_point_stock_in(p_destination_id uuid, p_item_id uuid, p_qty integer, p_notes text default null)
 returns public.movements
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare r public.movements; d public.destinations;
begin
  if not public.can_use_destination(p_destination_id) then raise exception 'No tenés permiso sobre este depósito'; end if;
  if p_qty is null or p_qty <= 0 then raise exception 'La cantidad debe ser mayor a cero'; end if;
  if coalesce(trim(p_notes),'') = '' then
    raise exception 'Contá el motivo de la carga (no es para envíos de Rosario: esos se reciben desde "En camino")';
  end if;
  select * into d from public.destinations where id = p_destination_id;
  if not found then raise exception 'Destino inexistente'; end if;
  if not public.is_staff() and not coalesce(d.is_depot, false) then raise exception 'Solo se puede cargar stock en un depósito'; end if;
  if not exists (select 1 from public.items where id = p_item_id and active) then raise exception 'Material inexistente'; end if;
  insert into public.destination_stock(destination_id, item_id, qty) values (p_destination_id, p_item_id, p_qty)
  on conflict (destination_id, item_id) do update set qty = public.destination_stock.qty + excluded.qty, updated_at = now();
  insert into public.movements(item_id, type, qty, fecha, destino_id, destination, estado, person, created_by, notes, needs_review)
  values (p_item_id, 'ingreso_punto', p_qty, current_date, p_destination_id, d.name, 'recibido', public.app_person(), auth.uid(), trim(p_notes),
          not public.is_staff())
  returning * into r;
  return r;
end; $function$;

-- 2) Material nuevo desde un depósito: el usuario de depósito da de alta el material
--    (Depósito Rosario queda en 0) y, si pone cantidad, se suma a SU depósito.
create or replace function public.create_point_item(p_name text, p_kind text, p_category text, p_brand text,
                                                    p_qty integer default 0, p_notes text default null)
 returns public.items
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare it public.items; v_dest uuid;
begin
  if public.app_role() <> 'punto' then raise exception 'Esta opción es para usuarios de depósito'; end if;
  v_dest := public.app_destination();
  if v_dest is null then raise exception 'Tu usuario no tiene un depósito asignado'; end if;
  if coalesce(trim(p_name),'') = '' then raise exception 'Nombre obligatorio'; end if;
  if coalesce(trim(p_category),'') = '' then raise exception 'Elegí la categoría del material'; end if;
  if p_qty is not null and p_qty < 0 then raise exception 'La cantidad no puede ser negativa'; end if;
  insert into public.items(name, kind, category, brand, stock_nucleo, reorder_nucleo, lead_time_days)
  values (trim(p_name), coalesce(nullif(p_kind,''),'consumible'), p_category, coalesce(nullif(p_brand,''),'Genérico'), 0, 0, 0)
  returning * into it;
  if coalesce(p_qty,0) > 0 then
    perform public.register_point_stock_in(v_dest, it.id, p_qty,
      coalesce(nullif(trim(p_notes),''), 'Stock inicial al dar de alta el material'));
  end if;
  return it;
end; $function$;

revoke all on function public.create_point_item(text, text, text, text, integer, text) from public, anon;
grant execute on function public.create_point_item(text, text, text, text, integer, text) to authenticated;
