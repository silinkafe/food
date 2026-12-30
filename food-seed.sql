-- بذرة قائمة الأكل الليبية لمشروع silinkafe-food فقط.
-- يحذف منتجات وتصنيفات مقهى slug = 'silin-food' الحالية (بذرة الكافيه)
-- ويزرع التصنيفات الأربعة والأصناف الـ28 نفسها في cafe.js التجريبية.
-- بلا حلويات (طلب أسوم 2026-12-31)، والمشروبات بأنواعها المتعارف عليها في ليبيا.
-- آمن لإعادة التشغيل: كل تشغيل يعيد القائمة إلى هذه البذرة.
-- لا يمس الطلبات ولا حسابات المدير/التوصيل/العرض.

do $$
declare
  v_cafe_id uuid;
  v_pizza uuid; v_sandwich uuid; v_sides uuid; v_drinks uuid;
begin
  select id into v_cafe_id from public.cafes where slug = 'silin-food';
  if v_cafe_id is null then
    raise exception 'لا يوجد مقهى بـ slug silin-food — شغّل schema.sql أولاً';
  end if;

  update public.cafes set name = 'SILIN' where id = v_cafe_id;

  delete from public.products where cafe_id = v_cafe_id;
  delete from public.categories where cafe_id = v_cafe_id;

  insert into public.categories(cafe_id, name, sort_order) values (v_cafe_id, 'بيتزا', 1) returning id into v_pizza;
  insert into public.categories(cafe_id, name, sort_order) values (v_cafe_id, 'ساندويتشات', 2) returning id into v_sandwich;
  insert into public.categories(cafe_id, name, sort_order) values (v_cafe_id, 'مقبلات', 3) returning id into v_sides;
  insert into public.categories(cafe_id, name, sort_order) values (v_cafe_id, 'مشروبات', 4) returning id into v_drinks;

  insert into public.products(cafe_id, category_id, name, description, price, stock, image_url, is_active) values
    (v_cafe_id, v_pizza, 'بيتزا مارغريتا', 'صلصة طماطم وموزاريلا وريحان', 25, 20, 'images/pizza-margherita-3d.png', true),
    (v_cafe_id, v_pizza, 'بيتزا خضار', 'فلفل وزيتون وفطر وبصل', 30, 18, 'images/pizza-veggie-3d.png', true),
    (v_cafe_id, v_pizza, 'بيتزا دجاج', 'قطع دجاج متبلة وموزاريلا', 35, 18, 'images/pizza-chicken-3d.png', true),
    (v_cafe_id, v_pizza, 'بيتزا لحم', 'لحم مفروم وموزاريلا', 38, 15, 'images/pizza-meat-3d.png', true),
    (v_cafe_id, v_pizza, 'بيتزا سكالوب', 'سكالوب دجاج مقرمش وصوص خاص', 40, 15, 'images/pizza-scaloppine-3d.png', true),
    (v_cafe_id, v_pizza, 'بيتزا مكسيكية', 'حارة بالهالبينو واللحم', 40, 12, 'images/pizza-mexican-3d.png', true),
    (v_cafe_id, v_sandwich, 'ساندويتش سكالوب', 'دجاج مقرمش وبطاطس وصوص', 15, 30, 'images/scaloppine-3d.png', true),
    (v_cafe_id, v_sandwich, 'برجر لحم', 'لحم بقري وجبن وخس', 18, 25, 'images/burger-beef-3d.png', true),
    (v_cafe_id, v_sandwich, 'برجر دجاج', 'دجاج مقرمش وصوص', 16, 25, 'images/burger-chicken-3d.png', true),
    (v_cafe_id, v_sandwich, 'شاورما دجاج', 'ثومية ومخلل وبطاطس', 12, 30, 'images/shawarma-3d.png', true),
    (v_cafe_id, v_sandwich, 'ساندويتش كبدة', 'كبدة متبلة على الطريقة الليبية', 14, 20, 'images/liver-3d.png', true),
    (v_cafe_id, v_sandwich, 'ساندويتش تن', 'تونة وزيتون وبيض', 10, 20, 'images/tuna-3d.png', true),
    (v_cafe_id, v_sandwich, 'ساندويتش مفروم', 'لحم مفروم متبل', 13, 20, 'images/minced-3d.png', true),
    (v_cafe_id, v_sandwich, 'ساندويتش دجاج مشوي', 'دجاج مشوي وصوص خفيف', 15, 20, 'images/grilled-chicken-3d.png', true),
    (v_cafe_id, v_sides, 'بطاطس مقلية', 'مقرمشة بملح البحر', 8, 40, 'images/fries-3d.png', true),
    (v_cafe_id, v_sides, 'أصابع موزاريلا', 'مقرمشة من الخارج وذائبة من الداخل', 14, 20, 'images/mozzarella-3d.png', true),
    (v_cafe_id, v_sides, 'أجنحة دجاج', 'متبلة ومقرمشة', 16, 20, 'images/wings-3d.png', true),
    (v_cafe_id, v_sides, 'حلقات بصل', 'ذهبية ومقرمشة', 9, 20, 'images/onion-rings-3d.png', true),
    (v_cafe_id, v_drinks, 'بيبسي', 'علبة مثلجة', 3, 60, 'images/pepsi-3d.png', true),
    (v_cafe_id, v_drinks, 'كوكاكولا', 'علبة مثلجة', 3, 60, 'images/cocacola-3d.png', true),
    (v_cafe_id, v_drinks, 'سفن أب', 'ليمون ونعناع، علبة مثلجة', 3, 60, 'images/sevenup-3d.png', true),
    (v_cafe_id, v_drinks, 'ميراندا', 'برتقال، علبة مثلجة', 3, 60, 'images/mirinda-3d.png', true),
    (v_cafe_id, v_drinks, 'شاني', 'مشروب فواكه، علبة مثلجة', 3, 60, 'images/shani-3d.png', true),
    (v_cafe_id, v_drinks, 'راني', 'عصير برتقال بحبيبات الفاكهة', 4, 40, 'images/rani-3d.png', true),
    (v_cafe_id, v_drinks, 'عصير مانجو', 'طازج وكثيف', 10, 25, 'images/mango-3d.png', true),
    (v_cafe_id, v_drinks, 'ليموناضة بالنعناع', 'منعشة', 8, 25, 'images/lemonade-3d.png', true),
    (v_cafe_id, v_drinks, 'عصير برتقال طازج', 'يُعصر عند الطلب', 10, 20, 'images/orange-3d.png', true),
    (v_cafe_id, v_drinks, 'ماء معدني', 'زجاجة صغيرة', 1, 80, 'images/water-3d.png', true);
end $$;
