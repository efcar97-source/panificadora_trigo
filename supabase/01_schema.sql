-- ============================================================
-- PANIFICADORA TRIGO — Esquema Supabase (PostgreSQL)
-- Pégalo completo en Supabase > SQL Editor > New query > Run
-- ============================================================

-- ------------------------------------------------------------
-- 1. TABLAS
-- ------------------------------------------------------------

-- Configuración de la tienda (reemplaza la hoja Config)
create table if not exists public.config (
  key        text primary key,
  value      text not null default '',
  is_public  boolean not null default true      -- false = solo visible para admins
);

-- Catálogo (reemplaza la hoja Products)
create table if not exists public.products (
  key              text primary key,            -- código de artículo (columna Key)
  name             text not null,
  category         text not null default 'Otros',
  price            numeric(10,2) not null check (price >= 0),
  discounted_price numeric(10,2) check (discounted_price >= 0),
  stock            numeric,
  image_url        text not null default '',
  size             text not null default '',    -- Tamaño / Weight
  tag              text not null default '',    -- Etiqueta / Tag
  available        boolean not null default true,  -- Availability = 'Show'
  sort_order       int not null default 0,
  updated_at       timestamptz not null default now()
);

-- Clientes (reemplaza la hoja Customers). ID = últimos 10 dígitos del teléfono
create table if not exists public.customers (
  phone           text primary key,
  name            text not null default '',
  email           text not null default '',
  address         text not null default '',
  total_orders    int not null default 0,
  total_spent     numeric(12,2) not null default 0,
  last_order_date date,
  created_at      timestamptz not null default now()
);

-- Folios: el siguiente pedido será nextval(). Después de migrar, ajústalo con:
--   select setval('public.order_no_seq', <SiguienteOrderNo - 1>);
create sequence if not exists public.order_no_seq start with 10001;

-- Pedidos (reemplaza Orders). Una fila por pedido
create table if not exists public.orders (
  order_no        bigint primary key,
  created_at      timestamptz not null default now(),
  order_date      date not null default ((now() at time zone 'America/Mexico_City')::date),
  customer_phone  text references public.customers(phone) on update cascade,
  customer_name   text not null default '',
  email           text not null default '',
  phone_raw       text not null default '',
  address         text not null default '',
  zip_code        text not null default '',
  payment_method  text not null default '',
  shipping_method text not null default '',
  total           numeric(12,2) not null check (total >= 0),
  status          text not null default 'nuevo'
                  check (status in ('nuevo','preparando','listo','entregado','cancelado')),
  notes           text not null default '',
  legacy_no       text                          -- folio original si era no numérico
);
create index if not exists orders_date_idx  on public.orders (order_date desc);
create index if not exists orders_phone_idx on public.orders (customer_phone);
create index if not exists orders_status_idx on public.orders (status);

-- Líneas de cada pedido (reemplaza Detalle / Consulta). Folio de línea = order_no || '-' || line_no
create table if not exists public.order_items (
  id            bigint generated always as identity primary key,
  order_no      bigint not null references public.orders(order_no) on delete cascade,
  line_no       int not null,
  product_key   text,                           -- sin FK: los históricos pueden no existir ya
  product_name  text not null,
  qty           int not null check (qty > 0),
  unit_price    numeric(10,2) not null check (unit_price >= 0),
  subtotal      numeric(12,2) generated always as (qty * unit_price) stored,
  unique (order_no, line_no)
);
create index if not exists order_items_product_idx on public.order_items (product_key);

-- Correos con acceso al panel de administración (en minúsculas)
create table if not exists public.admins (
  email text primary key
);

-- ------------------------------------------------------------
-- 2. SEGURIDAD (RLS)
-- ------------------------------------------------------------

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.admins a
    where a.email = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

alter table public.config      enable row level security;
alter table public.products    enable row level security;
alter table public.customers   enable row level security;
alter table public.orders      enable row level security;
alter table public.order_items enable row level security;
alter table public.admins      enable row level security;

-- Público (la tienda): solo leer productos disponibles y config pública
drop policy if exists products_public_read on public.products;
create policy products_public_read on public.products
  for select to anon, authenticated using (available);

drop policy if exists config_public_read on public.config;
create policy config_public_read on public.config
  for select to anon, authenticated using (is_public);

-- Admins: todo
drop policy if exists products_admin_all on public.products;
create policy products_admin_all on public.products
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists config_admin_all on public.config;
create policy config_admin_all on public.config
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists customers_admin_all on public.customers;
create policy customers_admin_all on public.customers
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists orders_admin_all on public.orders;
create policy orders_admin_all on public.orders
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists order_items_admin_all on public.order_items;
create policy order_items_admin_all on public.order_items
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists admins_admin_all on public.admins;
create policy admins_admin_all on public.admins
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Refuerzo: el visitante anónimo no toca datos sensibles ni escribe nada
revoke all on public.customers, public.orders, public.order_items, public.admins from anon;
revoke insert, update, delete, truncate on public.products, public.config from anon;

-- ------------------------------------------------------------
-- 3. CREAR PEDIDO (la tienda llama a esta función)
--    - Nombre y precio salen SIEMPRE de public.products
--    - El folio es atómico (secuencia): no hay choques entre pedidos simultáneos
--    - Actualiza el cliente en la misma transacción
-- ------------------------------------------------------------

create or replace function public.place_order(p_order jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name      text := left(trim(coalesce(p_order->>'name', '')), 120);
  v_email     text := left(trim(coalesce(p_order->>'email', '')), 160);
  v_address   text := left(trim(coalesce(p_order->>'address', '')), 400);
  v_zip       text := left(trim(coalesce(p_order->>'zipCode', '')), 12);
  v_payment   text := left(trim(coalesce(p_order->>'paymentMethod', '')), 40);
  v_shipping  text := left(trim(coalesce(p_order->>'shippingMethod', '')), 40);
  v_phone_raw text := left(trim(coalesce(p_order->>'phone', '')), 30);
  v_phone     text;
  v_today     date := ((now() at time zone 'America/Mexico_City')::date);
  v_item      jsonb;
  v_prod      public.products%rowtype;
  v_qty       int;
  v_price     numeric(10,2);
  v_line      int := 0;
  v_items     jsonb := '[]'::jsonb;
  v_total     numeric(12,2) := 0;
  v_order_no  bigint;
begin
  if v_name = '' then
    raise exception 'El nombre es obligatorio.';
  end if;

  v_phone := right(regexp_replace(v_phone_raw, '\D', '', 'g'), 10);
  if length(v_phone) < 10 then
    raise exception 'Escribe un teléfono de 10 dígitos.';
  end if;

  if jsonb_typeof(p_order->'items') is distinct from 'array'
     or jsonb_array_length(p_order->'items') = 0 then
    raise exception 'El pedido no tiene productos.';
  end if;
  if jsonb_array_length(p_order->'items') > 100 then
    raise exception 'El pedido tiene demasiados productos.';
  end if;

  -- Freno básico contra abuso: máximo 3 pedidos por minuto por teléfono
  if (select count(*) from public.orders
       where customer_phone = v_phone
         and created_at > now() - interval '1 minute') >= 3 then
    raise exception 'Demasiados pedidos seguidos. Intenta de nuevo en un minuto.';
  end if;

  -- Validar productos y calcular total con precios de la base de datos
  for v_item in select * from jsonb_array_elements(p_order->'items') loop
    v_qty := floor((v_item->>'qty')::numeric)::int;
    if v_qty is null or v_qty < 1 or v_qty > 500 then
      raise exception 'Cantidad inválida para %', coalesce(v_item->>'name', v_item->>'key');
    end if;

    select * into v_prod
      from public.products
     where key = (v_item->>'key') and available;
    if not found then
      raise exception 'Producto no disponible: %', coalesce(v_item->>'name', v_item->>'key');
    end if;

    v_price := coalesce(nullif(v_prod.discounted_price, 0), v_prod.price);
    v_line  := v_line + 1;
    v_total := v_total + v_qty * v_price;
    v_items := v_items || jsonb_build_object(
      'line', v_line, 'key', v_prod.key, 'name', v_prod.name,
      'qty', v_qty, 'price', v_price
    );
  end loop;

  v_order_no := nextval('public.order_no_seq');

  -- Cliente (una sola fila por teléfono)
  insert into public.customers as c
    (phone, name, email, address, total_orders, total_spent, last_order_date)
  values (v_phone, v_name, v_email, v_address, 1, v_total, v_today)
  on conflict (phone) do update set
    name            = coalesce(nullif(excluded.name, ''),    c.name),
    email           = coalesce(nullif(excluded.email, ''),   c.email),
    address         = coalesce(nullif(excluded.address, ''), c.address),
    total_orders    = c.total_orders + 1,
    total_spent     = c.total_spent + excluded.total_spent,
    last_order_date = excluded.last_order_date;

  insert into public.orders
    (order_no, order_date, customer_phone, customer_name, email, phone_raw,
     address, zip_code, payment_method, shipping_method, total)
  values
    (v_order_no, v_today, v_phone, v_name, v_email, v_phone_raw,
     v_address, v_zip, v_payment, v_shipping, v_total);

  insert into public.order_items (order_no, line_no, product_key, product_name, qty, unit_price)
  select v_order_no, (x->>'line')::int, x->>'key', x->>'name',
         (x->>'qty')::int, (x->>'price')::numeric
    from jsonb_array_elements(v_items) x;

  -- Misma forma de respuesta que usaba Apps Script, para que el ticket y WhatsApp funcionen igual
  return jsonb_build_object(
    'orderNo',       v_order_no,
    'date',          to_char(v_today, 'DD-MM-YYYY'),
    'items',         (select jsonb_agg(
                        jsonb_build_object('name', x->>'name',
                                           'qty', (x->>'qty')::int,
                                           'price', (x->>'price')::numeric)
                        order by (x->>'line')::int)
                       from jsonb_array_elements(v_items) x),
    'total',         v_total,
    'name',          v_name,
    'phone',         v_phone_raw,
    'address',       v_address,
    'paymentMethod', v_payment
  );
end;
$$;

revoke all on function public.place_order(jsonb) from public;
grant execute on function public.place_order(jsonb) to anon, authenticated;

-- ------------------------------------------------------------
-- 4. REPORTES PARA LOOKER STUDIO
--    Viven en el esquema "reporting", que la API pública NO expone.
--    Nombres de columna sin acentos (Looker solo admite ASCII).
--    Los pedidos cancelados no se cuentan.
-- ------------------------------------------------------------

create schema if not exists reporting;

-- Una fila por producto vendido (detalle completo)
create or replace view reporting.ventas_detalle as
select o.order_no                              as pedido,
       o.order_no::text || '-' || i.line_no    as folio,
       o.order_date                            as fecha,
       o.customer_name                         as cliente,
       o.payment_method                        as metodo_pago,
       o.shipping_method                       as entrega,
       o.status                                as estado,
       i.product_key                           as clave,
       i.product_name                          as producto,
       coalesce(p.category, 'Otros')           as categoria,
       i.qty                                   as piezas,
       i.unit_price                            as precio,
       i.subtotal                              as importe
  from public.orders o
  join public.order_items i on i.order_no = o.order_no
  left join public.products p on p.key = i.product_key
 where o.status <> 'cancelado';

-- Resumen por día y producto (úsalo en Looker: es mucho más ligero)
create or replace view reporting.ventas_producto_dia as
select o.order_date                  as fecha,
       i.product_key                 as clave,
       i.product_name                as producto,
       coalesce(p.category, 'Otros') as categoria,
       sum(i.qty)                    as piezas,
       sum(i.subtotal)               as importe,
       count(distinct o.order_no)    as pedidos
  from public.orders o
  join public.order_items i on i.order_no = o.order_no
  left join public.products p on p.key = i.product_key
 where o.status <> 'cancelado'
 group by o.order_date, i.product_key, i.product_name, coalesce(p.category, 'Otros');

-- Una fila por pedido
create or replace view reporting.pedidos as
select o.order_no          as pedido,
       o.order_date        as fecha,
       o.customer_name     as cliente,
       o.payment_method    as metodo_pago,
       o.shipping_method   as entrega,
       o.status            as estado,
       o.total             as total
  from public.orders o
 where o.status <> 'cancelado';

-- Usuario de solo lectura para Looker Studio.
-- Después de ejecutar este archivo, asígnale contraseña con:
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
-- 5. DATOS INICIALES
-- ------------------------------------------------------------

insert into public.config (key, value, is_public) values
  ('NombreTienda',   'Panificadora Trigo', true),
  ('WhatsApp',       '',                   true),
  ('PromoActivo',    'false',              true),
  ('PromoKeys',      '',                   true),
  ('PromoTitulo',    '',                   true),
  ('PromoSubtitulo', '',                   true)
on conflict (key) do nothing;

-- Tu correo de administrador (cámbialo por el tuyo, en minúsculas):
-- insert into public.admins (email) values ('tucorreo@gmail.com');
