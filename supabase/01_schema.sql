-- ============================================================
-- PANIFICADORA TRIGO — Esquema COMPLETO de Supabase (PostgreSQL)
-- Generado desde el proyecto real el 21/12/2026.
-- Reemplaza a 01_schema.sql (que solo tenía la versión inicial).
-- Sirve para reconstruir la base desde cero: SQL Editor > pegar > Run.
-- NO incluye datos (productos, clientes, pedidos); solo estructura y reglas.
-- ============================================================

set search_path = public;

-- ------------------------------------------------------------
-- 1. TABLAS (en orden de dependencia)
-- ------------------------------------------------------------

create table if not exists public.price_lists (
  id bigint generated always as identity,
  name text not null,
  description text default ''::text not null,
  default_discount_pct numeric(5,2) default 0 not null,
  active boolean default true not null,
  created_at timestamp with time zone default now() not null,
  constraint price_lists_pkey primary key (id),
  constraint price_lists_name_key unique (name),
  constraint price_lists_default_discount_pct_check check (default_discount_pct >= 0 and default_discount_pct < 100)
);

create table if not exists public.products (
  key text not null,
  name text not null,
  category text default 'Otros'::text not null,
  price numeric(10,2) not null,
  discounted_price numeric(10,2),
  stock numeric,
  image_url text default ''::text not null,
  size text default ''::text not null,
  tag text default ''::text not null,
  available boolean default true not null,
  sort_order integer default 0 not null,
  updated_at timestamp with time zone default now() not null,
  target_margin numeric(5,2),
  constraint products_pkey primary key (key),
  constraint products_price_check check (price >= 0),
  constraint products_discounted_price_check check (discounted_price >= 0),
  constraint products_target_margin_check check (target_margin >= 0 and target_margin < 100)
);

create table if not exists public.customers (
  phone text not null,                      -- últimos 10 dígitos
  name text default ''::text not null,
  email text default ''::text not null,
  address text default ''::text not null,
  total_orders integer default 0 not null,
  total_spent numeric(12,2) default 0 not null,
  last_order_date date,
  created_at timestamp with time zone default now() not null,
  price_list_id bigint,
  notes text default ''::text not null,
  login_email text,                         -- correo con el que el cliente inicia sesión (precios especiales)
  constraint customers_pkey primary key (phone),
  constraint customers_list_needs_email check (price_list_id is null or login_email is not null),
  constraint customers_price_list_id_fkey foreign key (price_list_id) references public.price_lists(id) on delete set null
);

-- Folios de pedido. Después de migrar pedidos históricos ajusta con:
--   select setval('public.order_no_seq', (select max(order_no) from public.orders));
create sequence if not exists public.order_no_seq start with 10001;

create table if not exists public.orders (
  order_no bigint not null,
  created_at timestamp with time zone default now() not null,
  order_date date default ((now() at time zone 'America/Mexico_City'))::date not null,
  customer_phone text,
  customer_name text default ''::text not null,
  email text default ''::text not null,
  phone_raw text default ''::text not null,
  address text default ''::text not null,
  zip_code text default ''::text not null,
  payment_method text default ''::text not null,
  shipping_method text default ''::text not null,
  total numeric(12,2) not null,
  status text default 'nuevo'::text not null,
  notes text default ''::text not null,
  legacy_no text,
  constraint orders_pkey primary key (order_no),
  constraint orders_status_check check (status = any (array['nuevo','preparando','listo','entregado','cancelado'])),
  constraint orders_total_check check (total >= 0),
  constraint orders_customer_phone_fkey foreign key (customer_phone) references public.customers(phone) on update cascade
);

create table if not exists public.order_items (
  id bigint generated always as identity,
  order_no bigint not null,
  line_no integer not null,
  product_key text,                          -- sin FK: los históricos pueden no existir ya
  product_name text not null,
  qty integer not null,
  unit_price numeric(10,2) not null,
  subtotal numeric(12,2) generated always as ((qty)::numeric * unit_price) stored,
  constraint order_items_pkey primary key (id),
  constraint order_items_order_no_line_no_key unique (order_no, line_no),
  constraint order_items_qty_check check (qty > 0),
  constraint order_items_unit_price_check check (unit_price >= 0),
  constraint order_items_order_no_fkey foreign key (order_no) references public.orders(order_no) on delete cascade
);

-- Historial de modificaciones de pedidos (antes / después)
create table if not exists public.order_edits (
  id bigint generated always as identity,
  order_no bigint not null,
  edited_by text not null,
  edited_at timestamp with time zone default now() not null,
  old_total numeric(12,2) not null,
  new_total numeric(12,2) not null,
  old_items jsonb not null,
  new_items jsonb not null,
  note text default ''::text not null,
  constraint order_edits_pkey primary key (id),
  constraint order_edits_order_no_fkey foreign key (order_no) references public.orders(order_no) on delete cascade
);

create table if not exists public.price_list_items (
  list_id bigint not null,
  product_key text not null,
  price numeric(10,2) not null,
  constraint price_list_items_pkey primary key (list_id, product_key),
  constraint price_list_items_price_check check (price >= 0),
  constraint price_list_items_list_id_fkey foreign key (list_id) references public.price_lists(id) on delete cascade,
  constraint price_list_items_product_key_fkey foreign key (product_key) references public.products(key) on update cascade on delete cascade
);

create table if not exists public.ingredients (
  id bigint generated always as identity,
  name text not null,
  base_unit text not null,
  active boolean default true not null,
  constraint ingredients_pkey primary key (id),
  constraint ingredients_name_key unique (name),
  constraint ingredients_base_unit_check check (base_unit = any (array['g','ml','pza']))
);

create table if not exists public.purchases (
  id bigint generated always as identity,
  ingredient_id bigint not null,
  purchase_date date default ((now() at time zone 'America/Mexico_City'))::date not null,
  supplier text default ''::text not null,
  qty numeric(14,3) not null,
  unit text not null,
  total_cost numeric(12,2) not null,
  qty_base numeric(16,3) generated always as (
    case unit when 'kg' then qty * 1000 when 'l' then qty * 1000 else qty end) stored,
  note text default ''::text not null,
  constraint purchases_pkey primary key (id),
  constraint purchases_qty_check check (qty > 0),
  constraint purchases_total_cost_check check (total_cost >= 0),
  constraint purchases_unit_check check (unit = any (array['g','kg','ml','l','pza'])),
  constraint purchases_ingredient_id_fkey foreign key (ingredient_id) references public.ingredients(id) on delete cascade
);

create table if not exists public.recipes (
  product_key text not null,
  yield_qty numeric(12,3) default 1 not null,   -- piezas que rinde una tanda
  notes text default ''::text not null,
  updated_at timestamp with time zone default now() not null,
  constraint recipes_pkey primary key (product_key),
  constraint recipes_yield_qty_check check (yield_qty > 0),
  constraint recipes_product_key_fkey foreign key (product_key) references public.products(key) on update cascade on delete cascade
);

create table if not exists public.recipe_items (
  id bigint generated always as identity,
  product_key text not null,
  ingredient_id bigint not null,
  qty_base numeric(14,3) not null,              -- por tanda, en unidad base
  waste_pct numeric(5,2) default 0 not null,
  constraint recipe_items_pkey primary key (id),
  constraint recipe_items_product_key_ingredient_id_key unique (product_key, ingredient_id),
  constraint recipe_items_qty_base_check check (qty_base > 0),
  constraint recipe_items_waste_pct_check check (waste_pct >= 0),
  constraint recipe_items_ingredient_id_fkey foreign key (ingredient_id) references public.ingredients(id),
  constraint recipe_items_product_key_fkey foreign key (product_key) references public.recipes(product_key) on update cascade on delete cascade
);

create table if not exists public.expenses (
  id bigint generated always as identity,
  expense_date date default ((now() at time zone 'America/Mexico_City'))::date not null,
  concept text not null,
  type text not null,
  category text default ''::text not null,
  amount numeric(12,2) not null,
  note text default ''::text not null,
  constraint expenses_pkey primary key (id),
  constraint expenses_amount_check check (amount >= 0),
  constraint expenses_type_check check (type = any (array['directo','indirecto']))
);

create table if not exists public.config (
  key text not null,
  value text default ''::text not null,
  is_public boolean default true not null,     -- false = solo visible para el personal
  constraint config_pkey primary key (key)
);

-- Personal con acceso al panel y sus secciones permitidas
create table if not exists public.admins (
  email text not null,                          -- en minúsculas
  name text default ''::text not null,
  modules text[] default array['pedidos','produccion'] not null,
  is_owner boolean default false not null,
  created_at timestamp with time zone default now() not null,
  constraint admins_pkey primary key (email)
);

create unique index if not exists customers_login_email_uq on public.customers using btree (login_email) where (login_email is not null);
create index if not exists expenses_date_idx on public.expenses using btree (expense_date desc);
create index if not exists order_edits_order_idx on public.order_edits using btree (order_no, edited_at desc);
create index if not exists order_items_product_idx on public.order_items using btree (product_key);
create index if not exists orders_phone_idx on public.orders using btree (customer_phone);
create index if not exists orders_date_idx on public.orders using btree (order_date desc);
create index if not exists orders_status_idx on public.orders using btree (status);
create index if not exists purchases_ing_idx on public.purchases using btree (ingredient_id, purchase_date desc);

-- ------------------------------------------------------------
-- 2. FUNCIONES
-- ------------------------------------------------------------

-- ¿La persona con sesión es personal del panel?
create or replace function public.is_admin()
 returns boolean language sql stable security definer set search_path to 'public'
as $function$
  select exists (
    select 1 from public.admins a
    where a.email = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$function$;

-- ¿Tiene permiso sobre una sección? (el propietario tiene todas)
create or replace function public.has_module(m text)
 returns boolean language sql stable security definer set search_path to 'public'
as $function$
  select exists (select 1 from public.admins a
                  where a.email = lower(coalesce(auth.jwt() ->> 'email', ''))
                    and (a.is_owner or m = any(a.modules)));
$function$;

-- Secciones que ve la persona con sesión (define las pestañas del panel)
create or replace function public.my_modules()
 returns text[] language sql stable security definer set search_path to 'public'
as $function$
  select case when a.is_owner
              then array['pedidos','produccion','productos','clientes','precios','costos','configuracion','usuarios']
              else a.modules end
    from public.admins a where a.email = lower(coalesce(auth.jwt() ->> 'email', ''));
$function$;

create or replace function public.customers_norm()
 returns trigger language plpgsql
as $function$
begin
  new.login_email := nullif(lower(trim(coalesce(new.login_email, ''))), '');
  return new;
end $function$;

create or replace function public.purchases_check_unit()
 returns trigger language plpgsql
as $function$
declare b text;
begin
  select base_unit into b from public.ingredients where id = new.ingredient_id;
  if not ((b = 'g' and new.unit in ('g','kg')) or (b = 'ml' and new.unit in ('ml','l')) or (b = 'pza' and new.unit = 'pza')) then
    raise exception 'La unidad % no corresponde al insumo (unidad base: %)', new.unit, b;
  end if;
  return new;
end $function$;

-- Crear pedido (la tienda lo llama sin iniciar sesión).
-- Precios SIEMPRE de la base de datos; aplica la lista de precios del cliente con sesión y correo verificado.
create or replace function public.place_order(p_order jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_name text := left(trim(coalesce(p_order->>'name', '')), 120);
  v_email text := left(trim(coalesce(p_order->>'email', '')), 160);
  v_address text := left(trim(coalesce(p_order->>'address', '')), 400);
  v_zip text := left(trim(coalesce(p_order->>'zipCode', '')), 12);
  v_payment text := left(trim(coalesce(p_order->>'paymentMethod', '')), 40);
  v_shipping text := left(trim(coalesce(p_order->>'shippingMethod', '')), 40);
  v_phone_raw text := left(trim(coalesce(p_order->>'phone', '')), 30);
  v_phone text; v_cphone text; v_cemail text;
  v_today date := ((now() at time zone 'America/Mexico_City')::date);
  v_item jsonb; v_prod public.products%rowtype;
  v_qty int; v_price numeric(10,2); v_lp numeric(10,2);
  v_list bigint; v_disc numeric := 0;
  v_line int := 0; v_items jsonb := '[]'::jsonb;
  v_total numeric(12,2) := 0; v_order_no bigint;
begin
  if v_name = '' then raise exception 'El nombre es obligatorio.'; end if;
  v_phone := right(regexp_replace(v_phone_raw, '\D', '', 'g'), 10);
  if length(v_phone) < 10 then raise exception 'Escribe un teléfono de 10 dígitos.'; end if;
  if jsonb_typeof(p_order->'items') is distinct from 'array' or jsonb_array_length(p_order->'items') = 0 then
    raise exception 'El pedido no tiene productos.'; end if;
  if jsonb_array_length(p_order->'items') > 100 then raise exception 'El pedido tiene demasiados productos.'; end if;

  if auth.uid() is not null then
    select lower(u.email) into v_cemail from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null;
    if v_cemail is not null then
      select c.phone, pl.id, pl.default_discount_pct into v_cphone, v_list, v_disc
        from public.customers c
        left join public.price_lists pl on pl.id = c.price_list_id and pl.active
       where c.login_email = v_cemail;
      if v_cphone is not null then v_phone := v_cphone; end if;
    end if;
  end if;

  if (select count(*) from public.orders where customer_phone = v_phone and created_at > now() - interval '1 minute') >= 3 then
    raise exception 'Demasiados pedidos seguidos. Intenta de nuevo en un minuto.'; end if;

  for v_item in select * from jsonb_array_elements(p_order->'items') loop
    v_qty := floor((v_item->>'qty')::numeric)::int;
    if v_qty is null or v_qty < 1 or v_qty > 5000 then
      raise exception 'Cantidad inválida para %', coalesce(v_item->>'name', v_item->>'key'); end if;
    select * into v_prod from public.products where key = (v_item->>'key') and available;
    if not found then raise exception 'Producto no disponible: %', coalesce(v_item->>'name', v_item->>'key'); end if;

    v_price := coalesce(nullif(v_prod.discounted_price, 0), v_prod.price);
    if v_list is not null then
      select pli.price into v_lp from public.price_list_items pli where pli.list_id = v_list and pli.product_key = v_prod.key;
      if v_lp is not null then v_price := v_lp;
      elsif coalesce(v_disc, 0) > 0 then v_price := round(v_price * (1 - v_disc / 100), 2); end if;
    end if;

    v_line := v_line + 1; v_total := v_total + v_qty * v_price;
    v_items := v_items || jsonb_build_object('line', v_line, 'key', v_prod.key, 'name', v_prod.name, 'qty', v_qty, 'price', v_price);
  end loop;

  v_order_no := nextval('public.order_no_seq');
  insert into public.customers as c (phone, name, email, address, total_orders, total_spent, last_order_date)
  values (v_phone, v_name, v_email, v_address, 1, v_total, v_today)
  on conflict (phone) do update set
    name = coalesce(nullif(excluded.name, ''), c.name), email = coalesce(nullif(excluded.email, ''), c.email),
    address = coalesce(nullif(excluded.address, ''), c.address), total_orders = c.total_orders + 1,
    total_spent = c.total_spent + excluded.total_spent, last_order_date = excluded.last_order_date;
  insert into public.orders (order_no, order_date, customer_phone, customer_name, email, phone_raw, address, zip_code, payment_method, shipping_method, total)
  values (v_order_no, v_today, v_phone, v_name, v_email, v_phone_raw, v_address, v_zip, v_payment, v_shipping, v_total);
  insert into public.order_items (order_no, line_no, product_key, product_name, qty, unit_price)
  select v_order_no, (x->>'line')::int, x->>'key', x->>'name', (x->>'qty')::int, (x->>'price')::numeric from jsonb_array_elements(v_items) x;

  return jsonb_build_object('orderNo', v_order_no, 'date', to_char(v_today, 'DD-MM-YYYY'),
    'items', (select jsonb_agg(jsonb_build_object('name', x->>'name', 'qty', (x->>'qty')::int, 'price', (x->>'price')::numeric) order by (x->>'line')::int) from jsonb_array_elements(v_items) x),
    'total', v_total, 'name', v_name, 'phone', v_phone_raw, 'address', v_address, 'paymentMethod', v_payment);
end $function$;

-- Precios y datos del cliente con sesión (la tienda los muestra al iniciar sesión)
create or replace function public.my_prices()
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare v_email text; c record; res jsonb;
begin
  if auth.uid() is null then return jsonb_build_object('list', null, 'prices', '{}'::jsonb); end if;
  select lower(u.email) into v_email from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null;
  select cu.name, cu.phone, cu.address, cu.email, pl.id as list_id, pl.name as list_name, pl.default_discount_pct as disc
    into c
    from public.customers cu left join public.price_lists pl on pl.id = cu.price_list_id and pl.active
   where cu.login_email = v_email;
  if not found then return jsonb_build_object('list', null, 'prices', '{}'::jsonb); end if;
  select coalesce(jsonb_object_agg(t.k, t.pr), '{}'::jsonb) into res from (
    select p.key as k,
           coalesce(pli.price, case when coalesce(c.disc, 0) > 0
                then round(coalesce(nullif(p.discounted_price, 0), p.price) * (1 - c.disc / 100), 2) end) as pr
      from public.products p
      left join public.price_list_items pli on pli.list_id = c.list_id and pli.product_key = p.key
     where p.available and c.list_id is not null) t
   where t.pr is not null;
  return jsonb_build_object('list', c.list_name, 'prices', res,
    'profile', jsonb_build_object('name', c.name, 'phone', c.phone, 'address', c.address, 'email', c.email));
end $function$;

-- Modificar un pedido: cantidades, precios, quitar o agregar productos. Recalcula totales y guarda auditoría.
create or replace function public.update_order(p_order_no bigint, p_items jsonb, p_note text default ''::text)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  o public.orders%rowtype; v_old jsonb; v_new jsonb; v_it jsonb; v_prod public.products%rowtype;
  v_line int; v_qty numeric; v_price numeric; v_max int; v_total numeric(12,2);
begin
  if not public.has_module('pedidos') then raise exception 'No tienes permiso para modificar pedidos.'; end if;
  select * into o from public.orders where order_no = p_order_no for update;
  if not found then raise exception 'El pedido no existe.'; end if;
  if o.status = 'cancelado' then raise exception 'No se puede modificar un pedido cancelado.'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' then raise exception 'Lista de productos inválida.'; end if;

  select coalesce(jsonb_agg(to_jsonb(i) - 'id' order by i.line_no), '[]'::jsonb) into v_old
    from public.order_items i where i.order_no = p_order_no;
  select coalesce(max(line_no), 0) into v_max from public.order_items where order_no = p_order_no;

  for v_it in select * from jsonb_array_elements(p_items) loop
    v_qty := (v_it->>'qty')::numeric;
    if v_qty is null or v_qty < 0 or v_qty > 5000 or v_qty <> floor(v_qty) then raise exception 'Cantidad inválida.'; end if;
    v_price := nullif(v_it->>'price', '')::numeric;
    if v_price is not null and (v_price < 0 or v_price > 100000) then raise exception 'Precio inválido.'; end if;

    if (v_it->>'line_no') is not null then
      v_line := (v_it->>'line_no')::int;
      if not exists (select 1 from public.order_items where order_no = p_order_no and line_no = v_line) then
        raise exception 'La línea % no existe en el pedido.', v_line; end if;
      if v_qty = 0 then
        delete from public.order_items where order_no = p_order_no and line_no = v_line;
      else
        update public.order_items set qty = v_qty::int, unit_price = coalesce(v_price, unit_price)
         where order_no = p_order_no and line_no = v_line;
      end if;
    else
      if v_qty = 0 then continue; end if;
      select * into v_prod from public.products where key = v_it->>'key';
      if not found then raise exception 'El producto % no existe.', v_it->>'key'; end if;
      v_max := v_max + 1;
      insert into public.order_items (order_no, line_no, product_key, product_name, qty, unit_price)
      values (p_order_no, v_max, v_prod.key, v_prod.name, v_qty::int,
              coalesce(v_price, nullif(v_prod.discounted_price, 0), v_prod.price));
    end if;
  end loop;

  if not exists (select 1 from public.order_items where order_no = p_order_no) then
    raise exception 'El pedido no puede quedar sin productos. Para anularlo, cámbialo a cancelado.'; end if;

  select coalesce(sum(subtotal), 0) into v_total from public.order_items where order_no = p_order_no;
  update public.orders set total = v_total where order_no = p_order_no;
  update public.customers set total_spent = greatest(0, total_spent + (v_total - o.total)) where phone = o.customer_phone;

  select coalesce(jsonb_agg(to_jsonb(i) - 'id' order by i.line_no), '[]'::jsonb) into v_new
    from public.order_items i where i.order_no = p_order_no;
  insert into public.order_edits (order_no, edited_by, old_total, new_total, old_items, new_items, note)
  values (p_order_no, lower(coalesce(auth.jwt() ->> 'email', '')), o.total, v_total, v_old, v_new, left(coalesce(p_note, ''), 300));

  return jsonb_build_object('orderNo', p_order_no, 'oldTotal', o.total, 'total', v_total);
end $function$;

-- ------------------------------------------------------------
-- 3. TRIGGERS
-- ------------------------------------------------------------
drop trigger if exists purchases_unit_chk on public.purchases;
create trigger purchases_unit_chk before insert or update on public.purchases
  for each row execute function public.purchases_check_unit();
drop trigger if exists customers_norm_trg on public.customers;
create trigger customers_norm_trg before insert or update on public.customers
  for each row execute function public.customers_norm();

-- ------------------------------------------------------------
-- 4. VISTAS DE CÁLCULO (respetan la seguridad de quien las consulta)
-- ------------------------------------------------------------
create or replace view public.ingredient_costs with (security_invoker = true) as
 with cfg as (
         select coalesce(( select nullif(config.value, '')::integer from config where config.key = 'CostoDiasPromedio'), 90) as dias
        ), win as (
         select p.ingredient_id, sum(p.total_cost) as tot, sum(p.qty_base) as qty
           from purchases p, cfg
          where p.purchase_date >= (current_date - cfg.dias)
          group by p.ingredient_id
        ), lastp as (
         select distinct on (purchases.ingredient_id) purchases.ingredient_id, purchases.purchase_date,
                purchases.total_cost / nullif(purchases.qty_base, 0) as unit_cost
           from purchases
          order by purchases.ingredient_id, purchases.purchase_date desc, purchases.id desc
        )
 select i.id, i.name, i.base_unit,
        coalesce(w.tot / nullif(w.qty, 0), l.unit_cost) as unit_cost,
        l.unit_cost as last_unit_cost, l.purchase_date as last_purchase
   from ingredients i
   left join win w on w.ingredient_id = i.id
   left join lastp l on l.ingredient_id = i.id;

create or replace view public.product_margins with (security_invoker = true) as
 with cfg as (
         select coalesce(( select nullif(config.value, '')::integer from config where config.key = 'CostoDiasGastos'), 30) as dias,
                coalesce(( select nullif(config.value, '')::numeric from config where config.key = 'MargenEsperadoPct'), 30::numeric) as margen,
                coalesce(( select nullif(config.value, '')::numeric from config where config.key = 'PiezasMesEstimadas'), 0::numeric) as piezas_est
        ), ventas as (
         select coalesce(sum(i.qty), 0::bigint) as pz
           from order_items i join orders o on o.order_no = i.order_no, cfg
          where o.status <> 'cancelado' and o.order_date >= (current_date - cfg.dias)
        ), gastos as (
         select coalesce(sum(expenses.amount) filter (where expenses.type = 'directo'), 0::numeric) as dir,
                coalesce(sum(expenses.amount) filter (where expenses.type = 'indirecto'), 0::numeric) as ind
           from expenses, cfg
          where expenses.expense_date >= (current_date - cfg.dias)
        ), base as (
         select cfg.margen, g.dir, g.ind,
                case when cfg.piezas_est > 0 then cfg.piezas_est else (( select ventas.pz from ventas))::numeric end as piezas
           from cfg, gastos g
        ), mp as (
         select r.product_key,
                sum(ri.qty_base * (1 + ri.waste_pct / 100) * ic.unit_cost) / r.yield_qty as cost_mp,
                bool_or(ic.unit_cost is null) as faltan_precios
           from recipes r
           join recipe_items ri on ri.product_key = r.product_key
           left join ingredient_costs ic on ic.id = ri.ingredient_id
          group by r.product_key, r.yield_qty
        ), calc as (
         select p.key, p.name, p.category, p.price,
                coalesce(nullif(p.discounted_price, 0), p.price) as sale_price,
                coalesce(p.target_margin, b.margen) as target_margin,
                mp.cost_mp, mp.faltan_precios,
                case when b.piezas > 0 then b.dir / b.piezas else null end as cost_directo,
                case when b.piezas > 0 then b.ind / b.piezas else null end as cost_indirecto
           from products p cross join base b left join mp on mp.product_key = p.key
        )
 select key, name, category, price, sale_price, target_margin, cost_mp, cost_directo, cost_indirecto,
        coalesce(cost_mp, 0) + coalesce(cost_directo, 0) + coalesce(cost_indirecto, 0) as cost_total,
        case when cost_mp is not null and sale_price > 0
             then round((sale_price - (cost_mp + coalesce(cost_directo, 0) + coalesce(cost_indirecto, 0))) / sale_price * 100, 1) else null end as margin_pct,
        case when cost_mp is not null
             then round((cost_mp + coalesce(cost_directo, 0) + coalesce(cost_indirecto, 0)) / (1 - target_margin / 100), 2) else null end as suggested_price,
        case when cost_mp is null then 'sin_receta'
             when faltan_precios then 'incompleto'
             when sale_price <= 0 then 'sin_precio'
             when (sale_price - (cost_mp + coalesce(cost_directo, 0) + coalesce(cost_indirecto, 0))) / sale_price * 100 < target_margin then 'bajo'
             else 'ok' end as status
   from calc;

-- ------------------------------------------------------------
-- 5. REPORTES PARA LOOKER STUDIO (esquema "reporting", no expuesto por la API pública)
-- ------------------------------------------------------------
create schema if not exists reporting;

create or replace view reporting.pedidos as
 select order_no as pedido, order_date as fecha, customer_name as cliente, payment_method as metodo_pago,
        shipping_method as entrega, status as estado, total
   from orders o
  where status <> 'cancelado';

create or replace view reporting.ventas_detalle as
 select o.order_no as pedido, o.order_no::text || '-' || i.line_no as folio, o.order_date as fecha,
        o.customer_name as cliente, o.payment_method as metodo_pago, o.shipping_method as entrega, o.status as estado,
        i.product_key as clave, i.product_name as producto, coalesce(p.category, 'Otros') as categoria,
        i.qty as piezas, i.unit_price as precio, i.subtotal as importe
   from orders o
   join order_items i on i.order_no = o.order_no
   left join products p on p.key = i.product_key
  where o.status <> 'cancelado';

create or replace view reporting.ventas_producto_dia as
 select o.order_date as fecha, i.product_key as clave, i.product_name as producto,
        coalesce(p.category, 'Otros') as categoria, sum(i.qty) as piezas, sum(i.subtotal) as importe,
        count(distinct o.order_no) as pedidos
   from orders o
   join order_items i on i.order_no = o.order_no
   left join products p on p.key = i.product_key
  where o.status <> 'cancelado'
  group by o.order_date, i.product_key, i.product_name, coalesce(p.category, 'Otros');

-- Usuario de solo lectura para Looker Studio. Después de ejecutar este archivo asígnale contraseña:
--   alter role looker_ro with password 'UNA_CLAVE_LARGA_Y_UNICA';
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'looker_ro') then
    create role looker_ro login;
  end if;
end
$$;
alter role looker_ro set statement_timeout = '60s';
grant usage on schema reporting to looker_ro;
grant select on all tables in schema reporting to looker_ro;
alter default privileges in schema reporting grant select on tables to looker_ro;

-- ------------------------------------------------------------
-- 6. SEGURIDAD: RLS y políticas
--    Público: solo lee productos visibles y config pública, y crea pedidos con place_order.
--    Personal: cada sección se controla con has_module().
-- ------------------------------------------------------------
alter table public.admins           enable row level security;
alter table public.config           enable row level security;
alter table public.customers        enable row level security;
alter table public.expenses         enable row level security;
alter table public.ingredients      enable row level security;
alter table public.order_edits      enable row level security;
alter table public.order_items      enable row level security;
alter table public.orders           enable row level security;
alter table public.price_list_items enable row level security;
alter table public.price_lists      enable row level security;
alter table public.products         enable row level security;
alter table public.purchases        enable row level security;
alter table public.recipe_items     enable row level security;
alter table public.recipes          enable row level security;

-- Público
drop policy if exists products_public_read on public.products;
create policy products_public_read on public.products for select to anon, authenticated using (available);
drop policy if exists config_public_read on public.config;
create policy config_public_read on public.config for select to anon, authenticated using (is_public);

-- Lectura general del personal
drop policy if exists products_staff_read on public.products;
create policy products_staff_read on public.products for select to authenticated using (is_admin());
drop policy if exists config_staff_read on public.config;
create policy config_staff_read on public.config for select to authenticated using (is_admin());

-- Pedidos y producción
drop policy if exists orders_read on public.orders;
create policy orders_read on public.orders for select to authenticated using (has_module('pedidos') or has_module('produccion'));
drop policy if exists orders_write on public.orders;
create policy orders_write on public.orders for update to authenticated using (has_module('pedidos')) with check (has_module('pedidos'));
drop policy if exists orders_delete on public.orders;
create policy orders_delete on public.orders for delete to authenticated using (has_module('pedidos'));
drop policy if exists items_read on public.order_items;
create policy items_read on public.order_items for select to authenticated using (has_module('pedidos') or has_module('produccion'));
drop policy if exists items_write on public.order_items;
create policy items_write on public.order_items for update to authenticated using (has_module('pedidos')) with check (has_module('pedidos'));
drop policy if exists items_delete on public.order_items;
create policy items_delete on public.order_items for delete to authenticated using (has_module('pedidos'));
drop policy if exists order_edits_read on public.order_edits;
create policy order_edits_read on public.order_edits for select to authenticated using (has_module('pedidos'));

-- Productos
drop policy if exists products_insert on public.products;
create policy products_insert on public.products for insert to authenticated with check (has_module('productos'));
drop policy if exists products_update on public.products;
create policy products_update on public.products for update to authenticated using (has_module('productos')) with check (has_module('productos'));
drop policy if exists products_delete on public.products;
create policy products_delete on public.products for delete to authenticated using (has_module('productos'));

-- Clientes y listas de precios
drop policy if exists customers_all on public.customers;
create policy customers_all on public.customers for all to authenticated using (has_module('clientes')) with check (has_module('clientes'));
drop policy if exists price_lists_staff on public.price_lists;
create policy price_lists_staff on public.price_lists for all to authenticated using (has_module('precios')) with check (has_module('precios'));
drop policy if exists price_lists_read_clientes on public.price_lists;
create policy price_lists_read_clientes on public.price_lists for select to authenticated using (has_module('clientes'));
drop policy if exists price_list_items_staff on public.price_list_items;
create policy price_list_items_staff on public.price_list_items for all to authenticated using (has_module('precios')) with check (has_module('precios'));

-- Costos
drop policy if exists ingredients_staff on public.ingredients;
create policy ingredients_staff on public.ingredients for all to authenticated using (has_module('costos')) with check (has_module('costos'));
drop policy if exists purchases_staff on public.purchases;
create policy purchases_staff on public.purchases for all to authenticated using (has_module('costos')) with check (has_module('costos'));
drop policy if exists recipes_staff on public.recipes;
create policy recipes_staff on public.recipes for all to authenticated using (has_module('costos')) with check (has_module('costos'));
drop policy if exists recipe_items_staff on public.recipe_items;
create policy recipe_items_staff on public.recipe_items for all to authenticated using (has_module('costos')) with check (has_module('costos'));
drop policy if exists expenses_staff on public.expenses;
create policy expenses_staff on public.expenses for all to authenticated using (has_module('costos')) with check (has_module('costos'));

-- Configuración y usuarios (el propietario no se puede modificar desde el panel)
drop policy if exists config_write on public.config;
create policy config_write on public.config for all to authenticated using (has_module('configuracion')) with check (has_module('configuracion'));
drop policy if exists admins_read on public.admins;
create policy admins_read on public.admins for select to authenticated
  using (has_module('usuarios') or email = lower(coalesce(auth.jwt() ->> 'email', '')));
drop policy if exists admins_insert on public.admins;
create policy admins_insert on public.admins for insert to authenticated with check (has_module('usuarios') and not is_owner);
drop policy if exists admins_update on public.admins;
create policy admins_update on public.admins for update to authenticated
  using (has_module('usuarios') and not is_owner) with check (has_module('usuarios') and not is_owner);
drop policy if exists admins_delete on public.admins;
create policy admins_delete on public.admins for delete to authenticated using (has_module('usuarios') and not is_owner);

-- ------------------------------------------------------------
-- 7. PERMISOS DE TABLA Y FUNCIÓN (en proyectos nuevos de Supabase hay que concederlos de forma explícita)
-- ------------------------------------------------------------
grant usage on schema public to anon, authenticated;
revoke all on all tables in schema public from anon, authenticated;
grant select on public.products, public.config to anon, authenticated;
grant select, insert, update, delete on
  public.admins, public.config, public.customers, public.expenses, public.ingredients, public.order_items,
  public.orders, public.price_list_items, public.price_lists, public.products, public.purchases,
  public.recipe_items, public.recipes
  to authenticated;
grant select on public.order_edits, public.ingredient_costs, public.product_margins to authenticated;
grant usage, select on sequence public.price_lists_id_seq, public.ingredients_id_seq, public.purchases_id_seq,
  public.recipe_items_id_seq, public.expenses_id_seq to authenticated;

revoke all on function public.place_order(jsonb) from public;
grant execute on function public.place_order(jsonb) to anon, authenticated;
revoke all on function public.my_prices() from public;
grant execute on function public.my_prices() to authenticated;
revoke all on function public.update_order(bigint, jsonb, text) from public;
grant execute on function public.update_order(bigint, jsonb, text) to authenticated;

-- ------------------------------------------------------------
-- 8. FOTOS DE PRODUCTOS (Storage)
-- ------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('productos', 'productos', true, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = 2097152,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists productos_admin_escribe on storage.objects;
create policy productos_admin_escribe on storage.objects for all to authenticated
  using (bucket_id = 'productos' and public.has_module('productos'))
  with check (bucket_id = 'productos' and public.has_module('productos'));

-- ------------------------------------------------------------
-- 9. DATOS INICIALES MÍNIMOS
-- ------------------------------------------------------------
insert into public.config (key, value, is_public) values
  ('NombreTienda',      'Panificadora Trigo', true),
  ('WhatsApp',          '',                   true),
  ('Moneda',            'MXN',                true),
  ('MensajeBienvenida', '',                   true),
  ('PromoActivo',       'false',              true),
  ('PromoKeys',         '',                   true),
  ('PromoTitulo',       '',                   true),
  ('PromoSubtitulo',    '',                   true),
  ('CostoDiasPromedio', '90',                 false),
  ('CostoDiasGastos',   '30',                 false),
  ('MargenEsperadoPct', '30',                 false),
  ('PiezasMesEstimadas','0',                  false)
on conflict (key) do nothing;

-- Propietario del panel (cambia el correo, en minúsculas):
-- insert into public.admins (email, name, is_owner, modules)
-- values ('tucorreo@gmail.com', 'Propietario', true,
--   array['pedidos','produccion','productos','clientes','precios','costos','configuracion','usuarios']);

