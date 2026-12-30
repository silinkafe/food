-- =====================================================================
-- قاعدة بيانات مواقع المقاهي (SILIN Kafe) — مشروع Supabase جديد منفصل تماماً
-- لا يُشغَّل هذا الملف على مشاريع المُنّعَم أبداً.
--
-- قبل التشغيل: استبدل كل ظهور لعبارتي CHANGE_ME_... أدناه بـ:
--   * رقم دخول أولي قوي نعطيه للمدير مرة واحدة لينشئ حسابه ببريده
--     وكلمة سر يحددها هو؛ يُلغى الرقم فور إنشاء الحساب ولا يعمل ثانية.
--   * كلمة مرور توصيل قوية لموظف التوصيل.
-- لا تحفظ النسخة المعدّلة في أي مستودع (repo)؛ شغّلها في SQL Editor ثم احذفها.
-- إن لم تُستبدل العبارتان يتوقف التنفيذ فوراً ولا يُنشأ شيء.
-- =====================================================================

do $$
begin
  if 'CHANGE_ME_MANAGER_SETUP_CODE' like 'CHANGE_ME%'
     or 'CHANGE_ME_DELIVERY_PASSWORD' like 'CHANGE_ME%' then
    raise exception 'استبدل عبارتي CHANGE_ME برقم دخول المدير وكلمة مرور التوصيل قبل التشغيل';
  end if;
end $$;

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- الجداول
-- ---------------------------------------------------------------------
create table if not exists public.cafes (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,60}$'),
  name text not null check (char_length(name) between 2 and 80),
  delivery_password_hash text not null,
  showcase_enabled boolean not null default true,
  showcase_password_hash text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- لقواعد أُنشئت قبل حساب المدير بالبريد: كلمة مرور الإدارة القديمة لم تعد لازمة
do $$ begin
  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='cafes'
               and column_name='admin_password_hash') then
    alter table public.cafes alter column admin_password_hash drop not null;
  end if;
end $$;

-- حساب مدير المقهى: ينشئه المدير بنفسه ببريده وكلمة سر يحددها هو
create table if not exists public.cafe_managers (
  id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null unique references public.cafes(id) on delete cascade,
  email text not null check (email = lower(email)
    and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$'),
  password_hash text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists idx_cafe_managers_email
  on public.cafe_managers (lower(email));

-- رقم الدخول الأولي: مشفّر bcrypt، أحادي الاستعمال، يُمحى عند إنشاء الحساب
create table if not exists public.cafe_manager_setup (
  cafe_id uuid primary key references public.cafes(id) on delete cascade,
  code_hash text,
  used_at timestamptz,
  created_at timestamptz not null default now(),
  check (code_hash is not null or used_at is not null)
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null references public.cafes(id) on delete cascade,
  name text not null check (char_length(name) between 2 and 60),
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null references public.cafes(id) on delete cascade,
  category_id uuid not null references public.categories(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 80),
  description text not null default '' check (char_length(description) <= 300),
  price numeric(10,2) not null check (price >= 0 and price <= 100000),
  stock int not null default 0 check (stock >= 0 and stock <= 100000),
  image_url text not null default '' check (char_length(image_url) <= 700000),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null references public.cafes(id) on delete cascade,
  public_code text not null,
  tracking_token_hash text not null unique,
  customer_name text not null check (char_length(customer_name) between 2 and 80),
  phone text not null check (phone ~ '^[0-9+ -]{7,20}$'),
  receiver_name text not null default '' check (char_length(receiver_name) <= 80),
  fulfilment text not null check (fulfilment in ('pickup','dine_in','delivery')),
  table_number text check (table_number is null or char_length(table_number) between 1 and 20),
  location_url text check (location_url is null or char_length(location_url) <= 500),
  note text not null default '' check (char_length(note) <= 300),
  items jsonb not null,
  subtotal numeric(10,2) not null check (subtotal >= 0),
  delivery_fee numeric(10,2) check (delivery_fee is null or (delivery_fee >= 0 and delivery_fee <= 100000)),
  total numeric(12,2) generated always as (subtotal + coalesce(delivery_fee, 0)) stored,
  status text not null default 'new' check (status in ('new','prep','ready')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (fulfilment <> 'dine_in' or table_number is not null),
  check (fulfilment <> 'delivery' or location_url is not null)
);

create table if not exists public.staff_sessions (
  id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null references public.cafes(id) on delete cascade,
  manager_id uuid references public.cafe_managers(id) on delete cascade,
  role text not null check (role in ('admin','delivery','showcase')),
  token_hash text not null unique,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

alter table public.staff_sessions add column if not exists manager_id uuid
  references public.cafe_managers(id) on delete cascade;

-- لقواعد أُنشئت قبل إضافة المخزون:
alter table public.products add column if not exists stock int not null default 0 check (stock >= 0 and stock <= 100000);

create index if not exists idx_categories_cafe on public.categories(cafe_id, sort_order);
create index if not exists idx_products_cafe on public.products(cafe_id, is_active);
create index if not exists idx_orders_cafe_created on public.orders(cafe_id, created_at desc);
create index if not exists idx_sessions_token on public.staff_sessions(token_hash);

-- RLS مفعّل وبلا أي سياسة عامة: لا وصول مباشر للجداول إطلاقاً.
-- الوصول الوحيد عبر دوال RPC أدناه (security definer).
alter table public.cafes enable row level security;
alter table public.cafe_managers enable row level security;
alter table public.cafe_manager_setup enable row level security;
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.staff_sessions enable row level security;
revoke all on public.cafes, public.cafe_managers, public.cafe_manager_setup,
  public.categories, public.products, public.orders, public.staff_sessions
  from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- دوال داخلية (لا تُمنح لأي دور عام)
-- ---------------------------------------------------------------------
create or replace function public.cafe_cleanup_old_orders()
returns void language sql security definer set search_path = public, extensions as $$
  delete from public.orders where created_at < now() - interval '24 hours';
  delete from public.staff_sessions where expires_at < now();
$$;
revoke all on function public.cafe_cleanup_old_orders() from public, anon, authenticated;

create or replace function public.cafe_hash_token(p_token text)
returns text language sql immutable security definer set search_path = public, extensions as $$
  select encode(extensions.digest(p_token, 'sha256'), 'hex');
$$;
revoke all on function public.cafe_hash_token(text) from public, anon, authenticated;

create or replace function public.cafe_require_session(p_slug text, p_session_token text, p_roles text[])
returns table(cafe_id uuid, cafe_name text, role text)
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.cafe_cleanup_old_orders();
  return query
    select c.id, c.name, s.role
    from public.staff_sessions s
    join public.cafes c on c.id = s.cafe_id
    where c.slug = p_slug and c.is_active
      and s.token_hash = public.cafe_hash_token(coalesce(p_session_token,''))
      and s.expires_at > now()
      and (p_roles is null or s.role = any(p_roles));
  if not found then
    raise exception 'انتهت الجلسة، سجّل الدخول من جديد';
  end if;
end $$;
revoke all on function public.cafe_require_session(text, text, text[]) from public, anon, authenticated;

create or replace function public.cafe_order_json(o public.orders)
returns jsonb language sql immutable security definer set search_path = public, extensions as $$
  select jsonb_build_object(
    'id', o.id, 'public_code', o.public_code,
    'customer_name', o.customer_name, 'phone', o.phone,
    'receiver_name', o.receiver_name, 'fulfilment', o.fulfilment,
    'table_number', o.table_number, 'location_url', o.location_url,
    'note', o.note, 'items', o.items, 'subtotal', o.subtotal,
    'delivery_fee', o.delivery_fee, 'total', o.total,
    'status', o.status, 'created_at', o.created_at);
$$;
revoke all on function public.cafe_order_json(public.orders) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- RPCs العامة (anon) — كلها security definer مع تحقق كامل من المدخلات
-- ---------------------------------------------------------------------
create or replace function public.cafe_get_menu(p_slug text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_cafe public.cafes;
begin
  perform public.cafe_cleanup_old_orders();
  select * into v_cafe from public.cafes where slug = p_slug and is_active;
  if not found then raise exception 'المقهى غير موجود'; end if;
  return jsonb_build_object(
    'cafe', jsonb_build_object('name', v_cafe.name, 'slug', v_cafe.slug),
    'categories', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'sort_order', sort_order)
                              order by sort_order, created_at)
                            from public.categories where cafe_id = v_cafe.id), '[]'::jsonb),
    'products', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'category_id', category_id, 'name', name,
                              'description', description, 'price', price, 'stock', stock, 'image_url', image_url, 'is_active', is_active)
                              order by created_at)
                          from public.products where cafe_id = v_cafe.id and is_active), '[]'::jsonb));
end $$;

create or replace function public.cafe_create_order(
  p_slug text, p_customer_name text, p_phone text, p_receiver_name text,
  p_fulfilment text, p_table_number text, p_location_url text, p_note text, p_items jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_cafe public.cafes;
  v_item jsonb; v_product public.products; v_qty int;
  v_lines jsonb := '[]'::jsonb; v_subtotal numeric := 0;
  v_token text; v_order public.orders; v_count int;
begin
  perform public.cafe_cleanup_old_orders();
  select * into v_cafe from public.cafes where slug = p_slug and is_active;
  if not found then raise exception 'المقهى غير موجود'; end if;

  if char_length(trim(coalesce(p_customer_name,''))) < 2 or char_length(p_customer_name) > 80 then
    raise exception 'اكتب اسم العميل'; end if;
  if trim(coalesce(p_phone,'')) !~ '^[0-9+ -]{7,20}$' then
    raise exception 'اكتب رقم هاتف صحيحاً'; end if;
  if p_fulfilment not in ('pickup','dine_in','delivery') then
    raise exception 'اختر طريقة الاستلام'; end if;
  if p_fulfilment = 'dine_in' and char_length(trim(coalesce(p_table_number,''))) not between 1 and 20 then
    raise exception 'رقم الطاولة إلزامي للطلب داخل الكافيه'; end if;
  if p_fulfilment = 'delivery' and trim(coalesce(p_location_url,'')) !~ '^https?://.+' then
    raise exception 'أضف رابط موقعك على الخريطة لطلب التوصيل'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) not between 1 and 50 then
    raise exception 'اختر منتجاً واحداً على الأقل'; end if;

  -- الأسعار تُحسب هنا من جدول products فقط؛ أي سعر يرسله العميل يُتجاهل.
  for v_item in select * from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'qty')::int;
    if v_qty is null or v_qty not between 1 and 20 then
      raise exception 'كمية غير صحيحة'; end if;
    -- خصم آمن وذري من المخزون: لا يُقبل طلب يتجاوز المتبقي،
    -- والتحديث المشروط يمنع البيع الزائد عند تزامن الطلبات.
    update public.products set stock = stock - v_qty
      where id = (v_item->>'product_id')::uuid and cafe_id = v_cafe.id and is_active
        and stock >= v_qty
      returning * into v_product;
    if not found then
      select * into v_product from public.products
        where id = (v_item->>'product_id')::uuid and cafe_id = v_cafe.id and is_active;
      if not found then raise exception 'أحد المنتجات لم يعد متاحاً، حدّث القائمة'; end if;
      if v_product.stock <= 0 then raise exception 'انتهت كمية «%»', v_product.name; end if;
      raise exception 'المتبقي من «%» هو % فقط', v_product.name, v_product.stock;
    end if;
    v_lines := v_lines || jsonb_build_object('product_id', v_product.id, 'name', v_product.name,
      'price', v_product.price, 'qty', v_qty, 'line_total', v_product.price * v_qty);
    v_subtotal := v_subtotal + v_product.price * v_qty;
  end loop;

  -- حد بسيط ضد الإغراق: 30 طلباً في الساعة من نفس رقم الهاتف لنفس المقهى
  select count(*) into v_count from public.orders
    where cafe_id = v_cafe.id and phone = trim(p_phone)
      and created_at > now() - interval '1 hour';
  if v_count >= 30 then raise exception 'طلبات كثيرة من هذا الرقم، حاول بعد قليل'; end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.orders(cafe_id, public_code, tracking_token_hash, customer_name, phone,
      receiver_name, fulfilment, table_number, location_url, note, items, subtotal)
  values (v_cafe.id, upper(substr(encode(extensions.gen_random_bytes(4),'hex'), 1, 5)),
      public.cafe_hash_token(v_token), trim(p_customer_name), trim(p_phone),
      left(trim(coalesce(p_receiver_name,'')), 80), p_fulfilment,
      case when p_fulfilment='dine_in' then trim(p_table_number) end,
      case when p_fulfilment='delivery' then left(trim(p_location_url), 500) end,
      left(trim(coalesce(p_note,'')), 300), v_lines, v_subtotal)
  returning * into v_order;

  return public.cafe_order_json(v_order) || jsonb_build_object('tracking_token', v_token);
end $$;

create or replace function public.cafe_track_order(p_slug text, p_tracking_token text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_order public.orders;
begin
  perform public.cafe_cleanup_old_orders();
  select o.* into v_order from public.orders o
    join public.cafes c on c.id = o.cafe_id
    where c.slug = p_slug and c.is_active
      and o.tracking_token_hash = public.cafe_hash_token(coalesce(p_tracking_token,''));
  if not found then return null; end if;
  return public.cafe_order_json(v_order);
end $$;

create or replace function public.cafe_admin_status(p_slug text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_cafe public.cafes;
begin
  select * into v_cafe from public.cafes where slug = p_slug and is_active;
  if not found then raise exception 'المقهى غير موجود'; end if;
  return jsonb_build_object('cafe_name', v_cafe.name,
    'has_account', exists (select 1 from public.cafe_managers where cafe_id = v_cafe.id));
end $$;

-- أول مرة فقط: رقم الدخول الذي أعطيناه للمدير + بريده + كلمة سر يحددها هو.
-- عند النجاح يُمحى رقم الدخول نهائياً فلا يعمل ثانية، ويُفتح حسابه وحده.
create or replace function public.cafe_admin_setup(
  p_slug text, p_setup_code text, p_email text, p_password text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_cafe public.cafes; v_setup public.cafe_manager_setup;
  v_email text := lower(trim(coalesce(p_email,'')));
  v_manager public.cafe_managers; v_token text; v_expires timestamptz;
begin
  perform public.cafe_cleanup_old_orders();
  select * into v_cafe from public.cafes where slug = p_slug and is_active for update;
  if not found then raise exception 'المقهى غير موجود'; end if;
  if exists (select 1 from public.cafe_managers where cafe_id = v_cafe.id) then
    raise exception 'حساب المدير منشأ من قبل، سجّل الدخول ببريدك وكلمة سرك';
  end if;
  if v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$' then
    raise exception 'اكتب بريداً إلكترونياً صحيحاً'; end if;
  if char_length(coalesce(p_password,'')) < 8 then
    raise exception 'كلمة السر يجب أن تكون 8 أحرف على الأقل'; end if;
  select * into v_setup from public.cafe_manager_setup
    where cafe_id = v_cafe.id for update;
  if not found or v_setup.code_hash is null or v_setup.used_at is not null
     or extensions.crypt(coalesce(p_setup_code,''), v_setup.code_hash) <> v_setup.code_hash then
    raise exception 'رقم الدخول غير صحيح';
  end if;
  insert into public.cafe_managers(cafe_id, email, password_hash)
  values (v_cafe.id, v_email, extensions.crypt(p_password, extensions.gen_salt('bf', 10)))
  returning * into v_manager;
  update public.cafe_manager_setup set code_hash = null, used_at = now()
    where cafe_id = v_cafe.id;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_expires := now() + interval '12 hours';
  insert into public.staff_sessions(cafe_id, manager_id, role, token_hash, expires_at)
  values (v_cafe.id, v_manager.id, 'admin', public.cafe_hash_token(v_token), v_expires);
  return jsonb_build_object('session_token', v_token, 'role', 'admin',
    'email', v_manager.email, 'expires_at', v_expires, 'cafe_name', v_cafe.name);
exception when unique_violation then
  raise exception 'هذا البريد الإلكتروني مستعمل في حساب مدير آخر';
end $$;

-- بعد إنشاء الحساب: الدخول بالبريد الإلكتروني وكلمة سر المدير فقط
create or replace function public.cafe_admin_login(
  p_slug text, p_email text, p_password text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_cafe public.cafes; v_manager public.cafe_managers;
  v_token text; v_expires timestamptz;
begin
  perform public.cafe_cleanup_old_orders();
  select * into v_cafe from public.cafes where slug = p_slug and is_active;
  if not found then raise exception 'المقهى غير موجود'; end if;
  select * into v_manager from public.cafe_managers where cafe_id = v_cafe.id;
  if not found then raise exception 'أنشئ حساب المدير أولاً برقم الدخول'; end if;
  if lower(trim(coalesce(p_email,''))) <> v_manager.email
     or extensions.crypt(coalesce(p_password,''), v_manager.password_hash) <> v_manager.password_hash then
    raise exception 'البريد الإلكتروني أو كلمة السر غير صحيحة';
  end if;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_expires := now() + interval '12 hours';
  insert into public.staff_sessions(cafe_id, manager_id, role, token_hash, expires_at)
  values (v_cafe.id, v_manager.id, 'admin', public.cafe_hash_token(v_token), v_expires);
  return jsonb_build_object('session_token', v_token, 'role', 'admin',
    'email', v_manager.email, 'expires_at', v_expires, 'cafe_name', v_cafe.name);
end $$;

-- دخول التوصيل وحده بكلمة مروره؛ الإدارة بالبريد وكلمة سر المدير أعلاه
create or replace function public.cafe_staff_login(p_slug text, p_role text, p_password text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_cafe public.cafes; v_hash text; v_token text; v_expires timestamptz;
begin
  perform public.cafe_cleanup_old_orders();
  if p_role = 'admin' then
    raise exception 'دخول الإدارة بالبريد الإلكتروني وكلمة سر المدير';
  end if;
  if p_role <> 'delivery' then raise exception 'دخول غير صحيح'; end if;
  select * into v_cafe from public.cafes where slug = p_slug and is_active;
  if not found then raise exception 'المقهى غير موجود'; end if;
  v_hash := v_cafe.delivery_password_hash;
  if v_hash is null or extensions.crypt(coalesce(p_password,''), v_hash) <> v_hash then
    raise exception 'كلمة المرور غير صحيحة';
  end if;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_expires := now() + interval '12 hours';
  insert into public.staff_sessions(cafe_id, role, token_hash, expires_at)
  values (v_cafe.id, p_role, public.cafe_hash_token(v_token), v_expires);
  return jsonb_build_object('session_token', v_token, 'role', p_role,
    'expires_at', v_expires, 'cafe_name', v_cafe.name);
end $$;

create or replace function public.cafe_staff_logout(p_slug text, p_session_token text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  delete from public.staff_sessions s using public.cafes c
    where c.id = s.cafe_id and c.slug = p_slug
      and s.token_hash = public.cafe_hash_token(coalesce(p_session_token,''));
  return true;
end $$;

create or replace function public.cafe_staff_orders(p_slug text, p_session_token text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_sess record;
begin
  select * into v_sess from public.cafe_require_session(p_slug, p_session_token, null);
  return jsonb_build_object(
    'role', v_sess.role, 'cafe_name', v_sess.cafe_name,
    'orders', case when v_sess.role = 'showcase' then '[]'::jsonb
                   else coalesce((select jsonb_agg(public.cafe_order_json(o) order by o.created_at desc)
                        from public.orders o
                        where o.cafe_id = v_sess.cafe_id
                          and o.created_at > now() - interval '24 hours'
                          and (v_sess.role <> 'delivery' or o.fulfilment = 'delivery')), '[]'::jsonb) end,
    'categories', case when v_sess.role in ('admin','showcase') then coalesce(
                        (select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'sort_order', sort_order)
                                            order by sort_order, created_at)
                         from public.categories where cafe_id = v_sess.cafe_id), '[]'::jsonb)
                       else '[]'::jsonb end,
    'products', case when v_sess.role in ('admin','showcase') then coalesce(
                      (select jsonb_agg(jsonb_build_object('id', id, 'category_id', category_id, 'name', name,
                                            'description', description, 'price', price, 'stock', stock, 'image_url', image_url,
                                            'is_active', is_active) order by created_at)
                       from public.products where cafe_id = v_sess.cafe_id), '[]'::jsonb)
                     else '[]'::jsonb end);
end $$;

create or replace function public.cafe_staff_set_status(
  p_slug text, p_session_token text, p_order_id uuid, p_status text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_sess record; v_order public.orders;
begin
  select * into v_sess from public.cafe_require_session(p_slug, p_session_token, array['admin']);
  if p_status not in ('new','prep','ready') then raise exception 'حالة غير صحيحة'; end if;
  update public.orders set status = p_status, updated_at = now()
    where id = p_order_id and cafe_id = v_sess.cafe_id
    returning * into v_order;
  if not found then raise exception 'الطلب غير موجود أو حُذف'; end if;
  return public.cafe_order_json(v_order);
end $$;

create or replace function public.cafe_add_category(p_slug text, p_session_token text, p_name text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_sess record; v_cat public.categories;
begin
  select * into v_sess from public.cafe_require_session(p_slug, p_session_token, array['admin','showcase']);
  if char_length(trim(coalesce(p_name,''))) not between 2 and 60 then
    raise exception 'اكتب اسم التصنيف'; end if;
  insert into public.categories(cafe_id, name, sort_order)
  values (v_sess.cafe_id, trim(p_name),
          coalesce((select max(sort_order) + 1 from public.categories where cafe_id = v_sess.cafe_id), 1))
  returning * into v_cat;
  return jsonb_build_object('id', v_cat.id, 'name', v_cat.name, 'sort_order', v_cat.sort_order);
end $$;

create or replace function public.cafe_add_product(
  p_slug text, p_session_token text, p_category_id uuid, p_name text,
  p_description text, p_price numeric, p_image_url text, p_stock int default 0)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_sess record; v_prod public.products;
begin
  select * into v_sess from public.cafe_require_session(p_slug, p_session_token, array['admin','showcase']);
  if not exists (select 1 from public.categories where id = p_category_id and cafe_id = v_sess.cafe_id) then
    raise exception 'اختر تصنيفاً صحيحاً'; end if;
  if char_length(trim(coalesce(p_name,''))) not between 1 and 80 then
    raise exception 'اكتب اسم المنتج'; end if;
  if p_price is null or p_price < 0 or p_price > 100000 then
    raise exception 'اكتب سعراً صحيحاً'; end if;
  if p_stock is null or p_stock < 0 or p_stock > 100000 then
    raise exception 'اكتب العدد المتبقي صحيحاً'; end if;
  if coalesce(p_image_url,'') <> '' and p_image_url !~ '^(data:image/|https://)'
     or char_length(coalesce(p_image_url,'')) > 700000 then
    raise exception 'صورة المنتج غير صحيحة أو كبيرة جداً'; end if;
  insert into public.products(cafe_id, category_id, name, description, price, stock, image_url)
  values (v_sess.cafe_id, p_category_id, trim(p_name),
          left(trim(coalesce(p_description,'')), 300), p_price, p_stock, coalesce(p_image_url,''))
  returning * into v_prod;
  return jsonb_build_object('id', v_prod.id, 'category_id', v_prod.category_id, 'name', v_prod.name,
    'description', v_prod.description, 'price', v_prod.price, 'stock', v_prod.stock,
    'image_url', v_prod.image_url, 'is_active', v_prod.is_active);
end $$;

create or replace function public.cafe_set_product_active(
  p_slug text, p_session_token text, p_product_id uuid, p_is_active boolean)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_sess record; v_prod public.products;
begin
  select * into v_sess from public.cafe_require_session(p_slug, p_session_token, array['admin','showcase']);
  update public.products set is_active = coalesce(p_is_active, true)
    where id = p_product_id and cafe_id = v_sess.cafe_id
    returning * into v_prod;
  if not found then raise exception 'المنتج غير موجود'; end if;
  return jsonb_build_object('id', v_prod.id, 'is_active', v_prod.is_active);
end $$;

create or replace function public.cafe_set_product_stock(
  p_slug text, p_session_token text, p_product_id uuid, p_stock int)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_sess record; v_prod public.products;
begin
  select * into v_sess from public.cafe_require_session(p_slug, p_session_token, array['admin','showcase']);
  if p_stock is null or p_stock < 0 or p_stock > 100000 then
    raise exception 'اكتب العدد المتبقي صحيحاً'; end if;
  update public.products set stock = p_stock
    where id = p_product_id and cafe_id = v_sess.cafe_id
    returning * into v_prod;
  if not found then raise exception 'المنتج غير موجود'; end if;
  return jsonb_build_object('id', v_prod.id, 'stock', v_prod.stock);
end $$;

create or replace function public.cafe_delete_product(
  p_slug text, p_session_token text, p_product_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
declare v_sess record;
begin
  select * into v_sess from public.cafe_require_session(p_slug, p_session_token, array['admin','showcase']);
  delete from public.products where id = p_product_id and cafe_id = v_sess.cafe_id;
  if not found then raise exception 'المنتج غير موجود'; end if;
  return true;
end $$;

-- قيمة التوصيل يثبّتها موظف التوصيل وحده، وتظهر فوراً للعميل في «طلباتي».
create or replace function public.cafe_set_delivery_fee(
  p_slug text, p_session_token text, p_order_id uuid, p_fee numeric)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_sess record; v_order public.orders;
begin
  select * into v_sess from public.cafe_require_session(p_slug, p_session_token, array['delivery']);
  if p_fee is null or p_fee < 0 or p_fee > 100000 then
    raise exception 'اكتب قيمة توصيل صحيحة'; end if;
  update public.orders set delivery_fee = p_fee, updated_at = now()
    where id = p_order_id and cafe_id = v_sess.cafe_id and fulfilment = 'delivery'
    returning * into v_order;
  if not found then raise exception 'طلب التوصيل غير موجود'; end if;
  return public.cafe_order_json(v_order);
end $$;


-- دخول العرض للإدارة (SILIN / 123456789): جلسة قائمة حية فقط بدور
-- showcase، تدير المنتجات فتظهر للعميل فوراً، ولا ترى طلبات حقيقية.
-- ⚠️ قبل كافيه حقيقي: update public.cafes set showcase_enabled=false.
create or replace function public.cafe_showcase_login(p_slug text, p_password text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_cafe public.cafes; v_token text; v_expires timestamptz;
begin
  perform public.cafe_cleanup_old_orders();
  select * into v_cafe from public.cafes where slug = p_slug and is_active;
  if not found then raise exception 'المقهى غير موجود'; end if;
  if not v_cafe.showcase_enabled or v_cafe.showcase_password_hash is null
     or extensions.crypt(coalesce(p_password,''), v_cafe.showcase_password_hash)
        <> v_cafe.showcase_password_hash then
    raise exception 'كلمة السر غير صحيحة';
  end if;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_expires := now() + interval '12 hours';
  insert into public.staff_sessions(cafe_id, role, token_hash, expires_at)
  values (v_cafe.id, 'showcase', public.cafe_hash_token(v_token), v_expires);
  return jsonb_build_object('session_token', v_token, 'role', 'showcase',
    'expires_at', v_expires, 'cafe_name', v_cafe.name, 'showcase', true);
end $$;

-- منح التنفيذ لدور anon فقط (المفتاح العام)؛ الحماية داخل الدوال نفسها.
revoke all on function public.cafe_get_menu(text) from public;
revoke all on function public.cafe_create_order(text,text,text,text,text,text,text,text,jsonb) from public;
revoke all on function public.cafe_track_order(text,text) from public;
revoke all on function public.cafe_admin_status(text) from public;
revoke all on function public.cafe_admin_setup(text,text,text,text) from public;
revoke all on function public.cafe_admin_login(text,text,text) from public;
revoke all on function public.cafe_staff_login(text,text,text) from public;
revoke all on function public.cafe_showcase_login(text,text) from public;
revoke all on function public.cafe_staff_logout(text,text) from public;
revoke all on function public.cafe_staff_orders(text,text) from public;
revoke all on function public.cafe_staff_set_status(text,text,uuid,text) from public;
revoke all on function public.cafe_add_category(text,text,text) from public;
revoke all on function public.cafe_add_product(text,text,uuid,text,text,numeric,text,int) from public;
revoke all on function public.cafe_set_product_active(text,text,uuid,boolean) from public;
revoke all on function public.cafe_set_product_stock(text,text,uuid,int) from public;
revoke all on function public.cafe_delete_product(text,text,uuid) from public;
revoke all on function public.cafe_set_delivery_fee(text,text,uuid,numeric) from public;

grant execute on function public.cafe_get_menu(text) to anon;
grant execute on function public.cafe_create_order(text,text,text,text,text,text,text,text,jsonb) to anon;
grant execute on function public.cafe_track_order(text,text) to anon;
grant execute on function public.cafe_admin_status(text) to anon;
grant execute on function public.cafe_admin_setup(text,text,text,text) to anon;
grant execute on function public.cafe_admin_login(text,text,text) to anon;
grant execute on function public.cafe_staff_login(text,text,text) to anon;
grant execute on function public.cafe_showcase_login(text,text) to anon;
grant execute on function public.cafe_staff_logout(text,text) to anon;
grant execute on function public.cafe_staff_orders(text,text) to anon;
grant execute on function public.cafe_staff_set_status(text,text,uuid,text) to anon;
grant execute on function public.cafe_add_category(text,text,text) to anon;
grant execute on function public.cafe_add_product(text,text,uuid,text,text,numeric,text,int) to anon;
grant execute on function public.cafe_set_product_active(text,text,uuid,boolean) to anon;
grant execute on function public.cafe_set_product_stock(text,text,uuid,int) to anon;
grant execute on function public.cafe_delete_product(text,text,uuid) to anon;
grant execute on function public.cafe_set_delivery_fee(text,text,uuid,numeric) to anon;

-- ---------------------------------------------------------------------
-- مقهى تجريبي «SILIN» بأصنافه (slug يجب أن يطابق CAFE_SLUG في config.js)
-- رقم الدخول وكلمة مرور التوصيل هنا هما نفسهما اللذان استبدلتهما أعلى الملف.
-- ---------------------------------------------------------------------
do $$
declare
  v_setup_code text := 'CHANGE_ME_MANAGER_SETUP_CODE';
  v_delivery_password text := 'CHANGE_ME_DELIVERY_PASSWORD';
  v_cafe_id uuid; v_hot uuid; v_cold uuid; v_sweets uuid;
begin
  if v_setup_code like 'CHANGE_ME%' or v_delivery_password like 'CHANGE_ME%' then
    raise exception 'استبدل عبارتي CHANGE_ME برقم دخول المدير وكلمة مرور التوصيل قبل التشغيل';
  end if;
  if char_length(v_setup_code) < 8 or char_length(v_delivery_password) < 8 then
    raise exception 'رقم الدخول وكلمة مرور التوصيل يجب أن يكونا 8 أحرف على الأقل';
  end if;
  if v_setup_code = v_delivery_password then
    raise exception 'رقم دخول المدير يجب أن يختلف عن كلمة مرور التوصيل';
  end if;

  insert into public.cafes(slug, name, delivery_password_hash, showcase_password_hash)
  values ('dar-cafe', 'SILIN',
          extensions.crypt(v_delivery_password, extensions.gen_salt('bf', 10)),
          extensions.crypt('123456789', extensions.gen_salt('bf', 10)))
  on conflict (slug) do update
    set name = excluded.name,
        delivery_password_hash = excluded.delivery_password_hash
  returning id into v_cafe_id;

  -- رقم دخول المدير الأولي (يُعطى له مرة واحدة؛ يُلغى عند إنشاء حسابه).
  -- إعادة تشغيل الملف لا تُحيي رقماً مستعملاً ولا تمس حساب مدير منشأ.
  insert into public.cafe_manager_setup(cafe_id, code_hash)
  values (v_cafe_id, extensions.crypt(v_setup_code, extensions.gen_salt('bf', 10)))
  on conflict (cafe_id) do update
    set code_hash = excluded.code_hash, used_at = null
    where public.cafe_manager_setup.used_at is null
      and not exists (select 1 from public.cafe_managers m
                      where m.cafe_id = public.cafe_manager_setup.cafe_id);

  if not exists (select 1 from public.categories where cafe_id = v_cafe_id) then
    insert into public.categories(cafe_id, name, sort_order) values (v_cafe_id, 'مشروبات ساخنة', 1) returning id into v_hot;
    insert into public.categories(cafe_id, name, sort_order) values (v_cafe_id, 'مشروبات باردة', 2) returning id into v_cold;
    insert into public.categories(cafe_id, name, sort_order) values (v_cafe_id, 'حلويات', 3) returning id into v_sweets;
    insert into public.products(cafe_id, category_id, name, description, price, stock) values
      (v_cafe_id, v_hot, 'إسبريسو', 'قهوة مركزة غنية', 8, 20),
      (v_cafe_id, v_hot, 'كابتشينو', 'حليب مبخر ورغوة كثيفة', 12, 20),
      (v_cafe_id, v_hot, 'لاتيه بالكراميل', 'حليب وكراميل وقهوة', 14, 15),
      (v_cafe_id, v_cold, 'آيس لاتيه', 'قهوة باردة بالحليب والثلج', 13, 15),
      (v_cafe_id, v_cold, 'عصير برتقال طازج', 'يُعصر عند الطلب', 10, 12),
      (v_cafe_id, v_sweets, 'تشيز كيك', 'قطعة تشيز كيك بالتوت', 15, 8),
      (v_cafe_id, v_sweets, 'كرواسون بالزبدة', 'يُخبز يومياً', 7, 10);
  end if;
end $$;

-- ---------------------------------------------------------------------
-- اختياري: حذف مجدول كل ساعة عبر pg_cron (الحذف يعمل أصلاً داخل RPCs).
-- فعّل إضافة pg_cron من لوحة Supabase أولاً، ثم أزل التعليق:
-- create extension if not exists pg_cron;
-- select cron.schedule('cafe-cleanup', '0 * * * *',
--   $$delete from public.orders where created_at < now() - interval '24 hours';
--     delete from public.staff_sessions where expires_at < now();$$);
-- ---------------------------------------------------------------------
