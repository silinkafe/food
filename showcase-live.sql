-- إصلاح 2026-12-30: منتج يُضاف في إدارة العرض (SILIN / 123456789)
-- لم يكن يظهر في واجهة العميل، لأن جلسة العرض كانت تكتب في بيانات
-- محلية على الجهاز فقط، بينما قائمة العميل تُقرأ من قاعدة البيانات الحية.
--
-- بعد هذا الملف: دخول العرض للإدارة يفتح جلسة حقيقية بدور «showcase»
-- تستطيع إدارة القائمة الحية فقط (تصنيفات/منتجات/مخزون/إخفاء/حذف)،
-- فتظهر إضافاتها فوراً في واجهة العميل. لا ترى طلبات العملاء الحقيقية
-- ولا أرقام هواتفهم (الطلبات المعروضة في العرض تجريبية محلية)،
-- ولا تستطيع تغيير حالة طلب أو قيمة توصيل.
--
-- ⚠️ كلمة سر العرض معروفة ومعلنة في شاشة الدخول، فأي شخص يستطيع
-- تعديل قائمة نموذج العرض. هذا مقبول في نموذج SILIN التجريبي فقط.
-- قبل تسليم أي كافيه حقيقي يجب إيقافه من القاعدة نفسها:
--   update public.cafes set showcase_enabled = false where slug = 'dar-cafe';
-- (مع SHOWCASE_LOGIN: false في config.js المنشور.)
--
-- يُشغَّل مرة واحدة في مشروع Supabase ‏silinkafe-cafe فقط (SQL Editor).
-- آمن لإعادة التشغيل.

alter table public.cafes
  add column if not exists showcase_enabled boolean not null default true;
alter table public.cafes
  add column if not exists showcase_password_hash text;

update public.cafes
   set showcase_password_hash = extensions.crypt('123456789', extensions.gen_salt('bf', 10))
 where slug = 'dar-cafe' and showcase_password_hash is null;

-- دور جلسة العرض في staff_sessions
alter table public.staff_sessions drop constraint if exists staff_sessions_role_check;
alter table public.staff_sessions add constraint staff_sessions_role_check
  check (role in ('admin', 'delivery', 'showcase'));

-- دخول العرض للإدارة: جلسة قائمة حية فقط، 12 ساعة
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
revoke all on function public.cafe_showcase_login(text,text) from public;
grant execute on function public.cafe_showcase_login(text,text) to anon;

-- إدارة القائمة: المدير الحقيقي أو جلسة العرض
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

-- جلسة العرض ترى القائمة الحية (تصنيفات ومنتجات) ولا ترى أي طلب حقيقي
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
