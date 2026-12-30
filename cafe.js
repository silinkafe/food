/* طبقة بيانات المقهى.
   - config ممتلئ: Supabase PostgREST RPC عبر fetch (anon/publishable فقط).
   - config فارغ: وضع تجريبي محلي (localStorage) موسوم بوضوح في الواجهات.
   الأسعار في الوضع الحي تُحسب خادمياً؛ لا يُرسل أي سعر من العميل. */
(function (global) {
  "use strict";
  var cfg = global.CAFE_CONFIG || {};
  var SLUG = cfg.CAFE_SLUG || "dar-cafe";
  var DEMO = !(cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY);
  /* دخول عرض مؤقت (طلب أسوم 2026-12-30) حتى يرى أصحاب الكافيهات الواجهات
     بسهولة: البريد SILIN وكلمة السر 123456789 للإدارة والتوصيل.
     ⚠️ يجب إلغاؤه قبل تسليم أي كافيه حقيقي: ضع SHOWCASE_LOGIN: false
     في config.js فيختفي التلميح ويُرفض هذا الدخول، ويبقى حساب المدير
     الحقيقي (بريده وكلمة سره) وكلمة مرور التوصيل الحقيقية كما هما.
     جلسة عرض الإدارة تدير القائمة الحية (منتجات/تصنيفات/مخزون) عبر
     cafe_showcase_login حتى تظهر إضافتها فوراً في واجهة العميل، لكنها
     لا ترى طلبات العملاء الحقيقية؛ طلباتها المعروضة تجريبية محلية.
     إيقافها قبل كافيه حقيقي: SHOWCASE_LOGIN: false هنا و
     showcase_enabled = false في القاعدة (showcase-live.sql). */
  var SHOWCASE = cfg.SHOWCASE_LOGIN !== false;
  var SHOWCASE_EMAIL = "silin";
  var SHOWCASE_PASSWORD = "123456789";
  var DAY = 24 * 60 * 60 * 1000;
  var LS_KEY = "silin_food_demo_v2"; /* بيانات تجريبية محلية خاصة بنسخة معجنات وحدها */
  /* الوضع التجريبي غير المرتبط: الإدارة مفتوحة مباشرة لأسوم دون رمز/بريد/
     كلمة سر حتى انتهاء البرمجة والمراجعة (طلبها 2026-12-30). عند ملء
     config والربط الحي يعود إنشاء حساب المدير بالرمز والبريد وكلمة السر،
     والرمز الحقيقي مشفّر في قاعدة البيانات ولا يظهر في أي صفحة. */
  var DEMO_SETUP_CODE = "135790";

  function esc(s) {
    return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }
  function money(n) {
    var v = Number(n || 0);
    return (Math.round(v * 100) / 100).toLocaleString("ar-LY", { maximumFractionDigits: 2 }) + " د.ل";
  }
  function toast(msg) {
    var t = typeof document !== "undefined" && document.getElementById("toast");
    if (!t) return;
    t.textContent = msg; t.classList.add("show");
    clearTimeout(t._h); t._h = setTimeout(function () { t.classList.remove("show"); }, 3200);
  }
  var STATUS = {
    new: { label: "جديد", cls: "st-new", next: "prep", nextLabel: "بدء التحضير" },
    prep: { label: "قيد التحضير", cls: "st-prep", next: "ready", nextLabel: "جاهز للاستلام" },
    ready: { label: "جاهز", cls: "st-ready", next: null, nextLabel: "" }
  };
  var FULFIL = { pickup: "استلام من المحل", dine_in: "داخل الكافيه", delivery: "توصيل" };

  /* صورة المنتج: صورة الإدارة إن وُجدت، وإلا مطابقة بالاسم/الكلمات
     حتى تظهر صورة لكل منتج حي مهما اختلف اسمه عن النموذج. */
  function productImage(p) {
    if (!p) return "";
    var n = String(p.name || "") + " " + String(p.description || "");
    n = n.replace(/[إأآ]/g, "ا").replace(/ة/g, "ه").replace(/ى/g, "ي").replace(/ؤ/g, "و").toLowerCase();
    if (/شاي|tea/.test(n)) return "images/tea-3d.png"; /* صورة الشاي المجسّمة تستبدل أي صورة عادية مرفوعة من الإدارة */
    if (p.image_url && !/^images\//.test(p.image_url)) return p.image_url; /* صور مرفوعة من الإدارة تبقى، والمدمجة تُستبدل بالمجسّمة */
    var rules = [
      [/بيتزا.*سكالوب|سكالوب.*بيتزا/, "images/pizza-scaloppine-3d.png"],
      [/بيتزا.*مكسيك|مكسيكيه/, "images/pizza-mexican-3d.png"],
      [/بيتزا.*لحم|بيتزا.*مفروم/, "images/pizza-meat-3d.png"],
      [/بيتزا.*دجاج/, "images/pizza-chicken-3d.png"],
      [/بيتزا.*خضار/, "images/pizza-veggie-3d.png"],
      [/بيتزا|مارغريتا|pizza/, "images/pizza-margherita-3d.png"],
      [/برجر.*دجاج|تشيكن برجر/, "images/burger-chicken-3d.png"],
      [/برجر|burger/, "images/burger-beef-3d.png"],
      [/سكالوب/, "images/scaloppine-3d.png"],
      [/شاورما/, "images/shawarma-3d.png"],
      [/كبده/, "images/liver-3d.png"],
      [/تن|تونه/, "images/tuna-3d.png"],
      [/مفروم/, "images/minced-3d.png"],
      [/مشوي/, "images/grilled-chicken-3d.png"],
      [/بطاطس|فرايز|fries/, "images/fries-3d.png"],
      [/موزاريلا|اصابع/, "images/mozzarella-3d.png"],
      [/اجنحه|اجنحة/, "images/wings-3d.png"],
      [/حلقات بصل|بصل/, "images/onion-rings-3d.png"],
      [/بيبسي|pepsi/, "images/pepsi-3d.png"],
      [/كوكاكولا|كوكا كولا|coca/, "images/cocacola-3d.png"],
      [/سفن|7up|7 up/, "images/sevenup-3d.png"],
      [/ميراندا|ميرندا|mirinda/, "images/mirinda-3d.png"],
      [/شاني|shani/, "images/shani-3d.png"],
      [/راني|rani/, "images/rani-3d.png"],
      [/غازي|كولا|cola/, "images/cola-3d.png"],
      [/مانجو/, "images/mango-3d.png"],
      [/ليموناضه|ليمون/, "images/lemonade-3d.png"],
      [/ماء|مياه/, "images/water-3d.png"],
      [/موهيتو|mojito/, "images/mojito-3d.png"],
      [/عصير|برتقال|فراوله|سموذي|juice/, "images/orange-3d.png"],
      [/ساندويتش|sandwich/, "images/scaloppine-3d.png"]
    ];
    for (var i = 0; i < rules.length; i++) if (rules[i][0].test(n)) return rules[i][1];
    return "images/burger-beef-3d.png";
  }

  /* ---------- صوت التنبيه (يحتاج ضغطة أولى من المستخدم) ---------- */
  var Sound = {
    ctx: null, on: false,
    toggle: function (btn) {
      if (!this.on) {
        try {
          var AC = global.AudioContext || global.webkitAudioContext;
          this.ctx = this.ctx || new AC();
          if (this.ctx.state === "suspended") this.ctx.resume();
          this.on = true; this.beep();
        } catch (e) { toast("تعذر تشغيل الصوت في هذا المتصفح"); return; }
      } else { this.on = false; }
      if (btn) {
        btn.classList.toggle("on", this.on);
        btn.textContent = this.on ? "🔔 صوت التنبيه يعمل — اضغط للإيقاف" : "🔔 تفعيل صوت التنبيه";
      }
    },
    beep: function () {
      if (!this.on || !this.ctx) return;
      var ctx = this.ctx, t0 = ctx.currentTime;
      [0, 0.35, 0.7].forEach(function (off) {
        var o = ctx.createOscillator(), g = ctx.createGain();
        o.type = "sine"; o.frequency.value = 880;
        g.gain.setValueAtTime(0.0001, t0 + off);
        g.gain.exponentialRampToValueAtTime(0.35, t0 + off + 0.03);
        g.gain.exponentialRampToValueAtTime(0.0001, t0 + off + 0.3);
        o.connect(g); g.connect(ctx.destination);
        o.start(t0 + off); o.stop(t0 + off + 0.32);
      });
    }
  };

  /* ---------- الوضع التجريبي المحلي ---------- */
  function seedState() {
    return {
      cafe: { name: "SILIN", slug: SLUG },
      categories: [
        { id: "pizza", name: "بيتزا", sort_order: 1 },
        { id: "sandwich", name: "ساندويتشات", sort_order: 2 },
        { id: "sides", name: "مقبلات", sort_order: 3 },
        { id: "drinks", name: "مشروبات", sort_order: 4 }
      ],
      products: [
        { id: "p1", category_id: "pizza", name: "بيتزا مارغريتا", description: "صلصة طماطم وموزاريلا وريحان", price: 25, stock: 20, image_url: "images/pizza-margherita-3d.png", is_active: true },
        { id: "p2", category_id: "pizza", name: "بيتزا خضار", description: "فلفل وزيتون وفطر وبصل", price: 30, stock: 18, image_url: "images/pizza-veggie-3d.png", is_active: true },
        { id: "p3", category_id: "pizza", name: "بيتزا دجاج", description: "قطع دجاج متبلة وموزاريلا", price: 35, stock: 18, image_url: "images/pizza-chicken-3d.png", is_active: true },
        { id: "p4", category_id: "pizza", name: "بيتزا لحم", description: "لحم مفروم وموزاريلا", price: 38, stock: 15, image_url: "images/pizza-meat-3d.png", is_active: true },
        { id: "p5", category_id: "pizza", name: "بيتزا سكالوب", description: "سكالوب دجاج مقرمش وصوص خاص", price: 40, stock: 15, image_url: "images/pizza-scaloppine-3d.png", is_active: true },
        { id: "p6", category_id: "pizza", name: "بيتزا مكسيكية", description: "حارة بالهالبينو واللحم", price: 40, stock: 12, image_url: "images/pizza-mexican-3d.png", is_active: true },
        { id: "p7", category_id: "sandwich", name: "ساندويتش سكالوب", description: "دجاج مقرمش وبطاطس وصوص", price: 15, stock: 30, image_url: "images/scaloppine-3d.png", is_active: true },
        { id: "p8", category_id: "sandwich", name: "برجر لحم", description: "لحم بقري وجبن وخس", price: 18, stock: 25, image_url: "images/burger-beef-3d.png", is_active: true },
        { id: "p9", category_id: "sandwich", name: "برجر دجاج", description: "دجاج مقرمش وصوص", price: 16, stock: 25, image_url: "images/burger-chicken-3d.png", is_active: true },
        { id: "p10", category_id: "sandwich", name: "شاورما دجاج", description: "ثومية ومخلل وبطاطس", price: 12, stock: 30, image_url: "images/shawarma-3d.png", is_active: true },
        { id: "p11", category_id: "sandwich", name: "ساندويتش كبدة", description: "كبدة متبلة على الطريقة الليبية", price: 14, stock: 20, image_url: "images/liver-3d.png", is_active: true },
        { id: "p12", category_id: "sandwich", name: "ساندويتش تن", description: "تونة وزيتون وبيض", price: 10, stock: 20, image_url: "images/tuna-3d.png", is_active: true },
        { id: "p13", category_id: "sandwich", name: "ساندويتش مفروم", description: "لحم مفروم متبل", price: 13, stock: 20, image_url: "images/minced-3d.png", is_active: true },
        { id: "p14", category_id: "sandwich", name: "ساندويتش دجاج مشوي", description: "دجاج مشوي وصوص خفيف", price: 15, stock: 20, image_url: "images/grilled-chicken-3d.png", is_active: true },
        { id: "p15", category_id: "sides", name: "بطاطس مقلية", description: "مقرمشة بملح البحر", price: 8, stock: 40, image_url: "images/fries-3d.png", is_active: true },
        { id: "p16", category_id: "sides", name: "أصابع موزاريلا", description: "مقرمشة من الخارج وذائبة من الداخل", price: 14, stock: 20, image_url: "images/mozzarella-3d.png", is_active: true },
        { id: "p17", category_id: "sides", name: "أجنحة دجاج", description: "متبلة ومقرمشة", price: 16, stock: 20, image_url: "images/wings-3d.png", is_active: true },
        { id: "p18", category_id: "sides", name: "حلقات بصل", description: "ذهبية ومقرمشة", price: 9, stock: 20, image_url: "images/onion-rings-3d.png", is_active: true },
        { id: "p19", category_id: "drinks", name: "بيبسي", description: "علبة مثلجة", price: 3, stock: 60, image_url: "images/pepsi-3d.png", is_active: true },
        { id: "p20", category_id: "drinks", name: "كوكاكولا", description: "علبة مثلجة", price: 3, stock: 60, image_url: "images/cocacola-3d.png", is_active: true },
        { id: "p21", category_id: "drinks", name: "سفن أب", description: "ليمون ونعناع، علبة مثلجة", price: 3, stock: 60, image_url: "images/sevenup-3d.png", is_active: true },
        { id: "p22", category_id: "drinks", name: "ميراندا", description: "برتقال، علبة مثلجة", price: 3, stock: 60, image_url: "images/mirinda-3d.png", is_active: true },
        { id: "p23", category_id: "drinks", name: "شاني", description: "مشروب فواكه، علبة مثلجة", price: 3, stock: 60, image_url: "images/shani-3d.png", is_active: true },
        { id: "p24", category_id: "drinks", name: "راني", description: "عصير برتقال بحبيبات الفاكهة", price: 4, stock: 40, image_url: "images/rani-3d.png", is_active: true },
        { id: "p25", category_id: "drinks", name: "عصير مانجو", description: "طازج وكثيف", price: 10, stock: 25, image_url: "images/mango-3d.png", is_active: true },
        { id: "p26", category_id: "drinks", name: "ليموناضة بالنعناع", description: "منعشة", price: 8, stock: 25, image_url: "images/lemonade-3d.png", is_active: true },
        { id: "p27", category_id: "drinks", name: "عصير برتقال طازج", description: "يُعصر عند الطلب", price: 10, stock: 20, image_url: "images/orange-3d.png", is_active: true },
        { id: "p28", category_id: "drinks", name: "ماء معدني", description: "زجاجة صغيرة", price: 1, stock: 80, image_url: "images/water-3d.png", is_active: true }
      ],
      orders: [], sessions: [], manager: null, setup_code_used: false
    };
  }
  function loadState() {
    try {
      var raw = global.localStorage && (global.localStorage.getItem(LS_KEY) || global.localStorage.getItem("silinkafe_food_demo_v2")); /* ترحيل من المفتاح القديم */
      if (raw) { var s = JSON.parse(raw); if (s && s.products) { s.products.forEach(function (x) { if (x.stock == null) x.stock = 20; }); if (s.manager === undefined) s.manager = null; if (s.setup_code_used === undefined) s.setup_code_used = !!s.manager; return s; } }
    } catch (e) { /* ignore */ }
    return seedState();
  }
  function saveState(s) {
    try { if (global.localStorage) global.localStorage.setItem(LS_KEY, JSON.stringify(s)); } catch (e) { /* ignore */ }
  }
  function uid(p) { return p + Date.now().toString(36) + Math.random().toString(36).slice(2, 9); }
  function cleanup(s) {
    var cut = Date.now() - DAY;
    s.orders = s.orders.filter(function (o) { return new Date(o.created_at).getTime() > cut; });
    s.sessions = s.sessions.filter(function (x) { return new Date(x.expires_at).getTime() > Date.now(); });
  }
  function publicOrder(o) {
    var copy = JSON.parse(JSON.stringify(o)); delete copy.tracking_token; return copy;
  }
  function requireSession(s, token, roles) {
    cleanup(s);
    var sess = s.sessions.find(function (x) { return x.token === token; });
    if (!sess || (roles && roles.indexOf(sess.role) < 0)) throw new Error("انتهت الجلسة، سجّل الدخول من جديد");
    return sess;
  }
  function validateOrderInput(p) {
    if (!p.customer_name || p.customer_name.trim().length < 2) throw new Error("اكتب اسم العميل");
    if (!/^[0-9+\s-]{7,20}$/.test(String(p.phone || "").trim())) throw new Error("اكتب رقم هاتف صحيحاً");
    if (["pickup", "dine_in", "delivery"].indexOf(p.fulfilment) < 0) throw new Error("اختر طريقة الاستلام");
    if (p.fulfilment === "dine_in" && !String(p.table_number || "").trim()) throw new Error("رقم الطاولة إلزامي للطلب داخل الكافيه");
    if (p.fulfilment === "delivery" && !/^https?:\/\/.+/i.test(String(p.location_url || "").trim()))
      throw new Error("أضف رابط موقعك على الخريطة لطلب التوصيل");
    if (!Array.isArray(p.items) || !p.items.length) throw new Error("اختر منتجاً واحداً على الأقل");
  }

  function normalizeEmail(email) { return String(email || "").trim().toLowerCase(); }
  function validateManagerInput(email, password) {
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) throw new Error("اكتب بريداً إلكترونياً صحيحاً");
    if (!password || String(password).length < 8) throw new Error("كلمة السر يجب أن تكون 8 أحرف على الأقل");
  }
  function demoHash(v) { /* تجريبي محلي فقط، لا يُستخدم في الوضع الحي */
    var h = 5381, s = "silinkafe-demo:" + String(v);
    for (var i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) >>> 0;
    return "demo$" + h.toString(16);
  }
  function managerSession(s) {
    var sess = { token: uid("s") + uid(""), role: "admin", email: s.manager.email,
      expires_at: new Date(Date.now() + 12 * 3600e3).toISOString() };
    s.sessions.push(sess); saveState(s);
    return { session_token: sess.token, role: "admin", email: s.manager.email,
      expires_at: sess.expires_at, cafe_name: "SILIN" };
  }

  var Demo = {
    getMenu: function () {
      var s = loadState(); cleanup(s); saveState(s);
      return Promise.resolve({
        cafe: s.cafe, categories: s.categories,
        products: s.products.filter(function (x) { return x.is_active; })
      });
    },
    createOrder: function (p) {
      var s = loadState(); cleanup(s); validateOrderInput(p);
      var lines = [], subtotal = 0, wanted = {};
      p.items.forEach(function (it) {
        var qty = parseInt(it.qty, 10);
        if (!(qty >= 1 && qty <= 20)) throw new Error("كمية غير صحيحة");
        wanted[it.product_id] = (wanted[it.product_id] || 0) + qty;
      });
      Object.keys(wanted).forEach(function (id) {
        var prod = s.products.find(function (x) { return x.id === id && x.is_active; });
        var qty = wanted[id];
        if (!prod) throw new Error("أحد المنتجات لم يعد متاحاً، حدّث القائمة");
        if (qty > 20) throw new Error("كمية غير صحيحة");
        if (prod.stock == null) prod.stock = 20;
        if (prod.stock <= 0) throw new Error("انتهت كمية «" + prod.name + "»");
        if (qty > prod.stock) throw new Error("المتبقي من «" + prod.name + "» هو " + prod.stock + " فقط");
        lines.push({ product_id: prod.id, name: prod.name, price: prod.price, qty: qty, line_total: prod.price * qty });
        subtotal += prod.price * qty;
      });
      lines.forEach(function (l) {
        var prod = s.products.find(function (x) { return x.id === l.product_id; });
        prod.stock -= l.qty;
      });
      var order = {
        id: uid("o"), public_code: Math.random().toString(36).slice(2, 7).toUpperCase(),
        tracking_token: uid("t") + uid(""),
        customer_name: p.customer_name.trim(), phone: String(p.phone).trim(),
        receiver_name: (p.receiver_name || "").trim(),
        fulfilment: p.fulfilment,
        table_number: p.fulfilment === "dine_in" ? String(p.table_number).trim() : null,
        location_url: p.fulfilment === "delivery" ? String(p.location_url).trim() : null,
        note: (p.note || "").trim(), items: lines, subtotal: subtotal,
        delivery_fee: null, total: subtotal, status: "new",
        created_at: new Date().toISOString()
      };
      s.orders.unshift(order); saveState(s);
      var out = publicOrder(order); out.tracking_token = order.tracking_token;
      return Promise.resolve(out);
    },
    trackOrder: function (token) {
      var s = loadState(); cleanup(s); saveState(s);
      var o = s.orders.find(function (x) { return x.tracking_token === token; });
      return Promise.resolve(o ? publicOrder(o) : null);
    },
    adminStatus: function () {
      var s = loadState(); cleanup(s); saveState(s);
      return Promise.resolve({ has_account: !!s.manager, demo_open: true, cafe_name: "SILIN" });
    },
    demoAdminSession: function () { /* تجريبي فقط: دخول مباشر لأسوم حتى انتهاء البرمجة */
      var s = loadState(); cleanup(s);
      var sess = { token: uid("s") + uid(""), role: "admin",
        expires_at: new Date(Date.now() + 12 * 3600e3).toISOString() };
      s.sessions.push(sess); saveState(s);
      return Promise.resolve({ session_token: sess.token, role: "admin",
        expires_at: sess.expires_at, cafe_name: "SILIN" });
    },
    adminSetup: function (setupCode, email, password) {
      var s = loadState(); cleanup(s);
      email = normalizeEmail(email); validateManagerInput(email, password);
      if (s.manager || s.setup_code_used) throw new Error("حساب المدير منشأ من قبل، سجّل الدخول ببريدك وكلمة سرك");
      if (String(setupCode || "").trim() !== DEMO_SETUP_CODE) throw new Error("رقم الدخول غير صحيح");
      s.manager = { email: email, password_hash: demoHash(password), created_at: new Date().toISOString() };
      s.setup_code_used = true; /* يُلغى رقم الدخول ولا يعمل ثانية */
      return Promise.resolve(managerSession(s));
    },
    adminLogin: function (email, password) {
      var s = loadState(); cleanup(s);
      email = normalizeEmail(email);
      if (!s.manager) throw new Error("أنشئ حساب المدير أولاً برقم الدخول");
      if (email !== s.manager.email || demoHash(password || "") !== s.manager.password_hash)
        throw new Error("البريد الإلكتروني أو كلمة السر غير صحيحة");
      return Promise.resolve(managerSession(s));
    },
    demoResetManager: function () { /* للتجربة المحلية فقط */
      var s = loadState();
      s.manager = null; s.setup_code_used = false;
      s.sessions = s.sessions.filter(function (x) { return x.role !== "admin"; });
      saveState(s); return Promise.resolve(true);
    },
    staffLogin: function (role, password) {
      /* التوصيل فقط. تجريبياً: أي كلمة مرور من 4 أحرف فأكثر تُقبل ولا تُحفظ.
         دخول الإدارة بالبريد وكلمة سر المدير عبر adminLogin. */
      if (role !== "delivery") throw new Error("دخول الإدارة بالبريد الإلكتروني وكلمة سر المدير");
      if (!password || String(password).length < 4) throw new Error("كلمة المرور قصيرة");
      var s = loadState(); cleanup(s);
      var sess = { token: uid("s") + uid(""), role: role, expires_at: new Date(Date.now() + 12 * 3600e3).toISOString() };
      s.sessions.push(sess); saveState(s);
      return Promise.resolve({ session_token: sess.token, role: role, expires_at: sess.expires_at, cafe_name: "SILIN" });
    },
    staffOrders: function (token) {
      var s = loadState(); var sess = requireSession(s, token); saveState(s);
      var list = s.orders.filter(function (o) { return sess.role !== "delivery" || o.fulfilment === "delivery"; });
      return Promise.resolve({ role: sess.role, cafe_name: "SILIN", orders: list.map(publicOrder),
        categories: s.categories, products: s.products });
    },
    setStatus: function (token, orderId, status) {
      var s = loadState(); requireSession(s, token, ["admin"]);
      var o = s.orders.find(function (x) { return x.id === orderId; });
      if (!o) throw new Error("الطلب غير موجود أو حُذف");
      if (!STATUS[status]) throw new Error("حالة غير صحيحة");
      o.status = status; saveState(s); return Promise.resolve(publicOrder(o));
    },
    addCategory: function (token, name) {
      var s = loadState(); requireSession(s, token, ["admin"]);
      name = String(name || "").trim();
      if (name.length < 2) throw new Error("اكتب اسم التصنيف");
      var c = { id: uid("c"), name: name, sort_order: s.categories.length + 1 };
      s.categories.push(c); saveState(s); return Promise.resolve(c);
    },
    addProduct: function (token, p) {
      var s = loadState(); requireSession(s, token, ["admin"]);
      if (!s.categories.some(function (c) { return c.id === p.category_id; })) throw new Error("اختر تصنيفاً صحيحاً");
      if (!String(p.name || "").trim()) throw new Error("اكتب اسم المنتج");
      var price = Number(p.price);
      if (!(price >= 0 && price <= 100000)) throw new Error("اكتب سعراً صحيحاً");
      var stock = parseInt(p.stock, 10);
      if (!(stock >= 0 && stock <= 100000)) throw new Error("اكتب العدد المتبقي صحيحاً");
      var prod = { id: uid("p"), category_id: p.category_id, name: p.name.trim(),
        description: (p.description || "").trim(), price: price, stock: stock,
        image_url: p.image_url || "", is_active: true };
      s.products.push(prod); saveState(s); return Promise.resolve(prod);
    },
    setProductActive: function (token, productId, active) {
      var s = loadState(); requireSession(s, token, ["admin"]);
      var prod = s.products.find(function (x) { return x.id === productId; });
      if (!prod) throw new Error("المنتج غير موجود");
      prod.is_active = !!active; saveState(s); return Promise.resolve(prod);
    },
    deleteProduct: function (token, productId) {
      var s = loadState(); requireSession(s, token, ["admin"]);
      s.products = s.products.filter(function (x) { return x.id !== productId; });
      saveState(s); return Promise.resolve(true);
    },
    setProductStock: function (token, productId, stock) {
      var s = loadState(); requireSession(s, token, ["admin"]);
      stock = parseInt(stock, 10);
      if (!(stock >= 0 && stock <= 100000)) throw new Error("اكتب العدد المتبقي صحيحاً");
      var prod = s.products.find(function (x) { return x.id === productId; });
      if (!prod) throw new Error("المنتج غير موجود");
      prod.stock = stock; saveState(s); return Promise.resolve(prod);
    },
    setDeliveryFee: function (token, orderId, fee) {
      var s = loadState(); requireSession(s, token, ["delivery"]);
      var o = s.orders.find(function (x) { return x.id === orderId && x.fulfilment === "delivery"; });
      if (!o) throw new Error("طلب التوصيل غير موجود");
      fee = Number(fee);
      if (!(fee >= 0 && fee <= 100000)) throw new Error("اكتب قيمة توصيل صحيحة");
      o.delivery_fee = fee; o.total = o.subtotal + fee; saveState(s);
      return Promise.resolve(publicOrder(o));
    },
    staffLogout: function (token) {
      var s = loadState();
      s.sessions = s.sessions.filter(function (x) { return x.token !== token; });
      saveState(s); return Promise.resolve(true);
    }
  };

  /* ---------- الوضع الحي: Supabase RPC ---------- */
  function rpc(name, params) {
    var base = String(cfg.SUPABASE_URL).replace(/\/+$/, "");
    return fetch(base + "/rest/v1/rpc/" + name, {
      method: "POST",
      headers: {
        "apikey": cfg.SUPABASE_ANON_KEY,
        "Authorization": "Bearer " + cfg.SUPABASE_ANON_KEY,
        "Content-Type": "application/json"
      },
      body: JSON.stringify(params || {})
    }).then(function (r) {
      return r.text().then(function (txt) {
        var data = null;
        try { data = txt ? JSON.parse(txt) : null; } catch (e) { /* ignore */ }
        if (!r.ok) throw new Error((data && (data.message || data.hint)) || "تعذر الاتصال بالخادم، حاول من جديد");
        return data;
      });
    });
  }
  var Live = {
    getMenu: function () { return rpc("cafe_get_menu", { p_slug: SLUG }); },
    createOrder: function (p) {
      validateOrderInput(p);
      return rpc("cafe_create_order", {
        p_slug: SLUG, p_customer_name: p.customer_name, p_phone: p.phone,
        p_receiver_name: p.receiver_name || "", p_fulfilment: p.fulfilment,
        p_table_number: p.table_number || null, p_location_url: p.location_url || null,
        p_note: p.note || "",
        p_items: p.items.map(function (i) { return { product_id: i.product_id, qty: i.qty }; })
      });
    },
    trackOrder: function (token) { return rpc("cafe_track_order", { p_slug: SLUG, p_tracking_token: token }); },
    adminStatus: function () { return rpc("cafe_admin_status", { p_slug: SLUG }); },
    adminSetup: function (setupCode, email, password) {
      email = normalizeEmail(email); validateManagerInput(email, password);
      return rpc("cafe_admin_setup", { p_slug: SLUG, p_setup_code: String(setupCode || "").trim(),
        p_email: email, p_password: password });
    },
    adminLogin: function (email, password) {
      return rpc("cafe_admin_login", { p_slug: SLUG, p_email: normalizeEmail(email), p_password: password });
    },
    staffLogin: function (role, password) {
      return rpc("cafe_staff_login", { p_slug: SLUG, p_role: role, p_password: password });
    },
    staffOrders: function (token) { return rpc("cafe_staff_orders", { p_slug: SLUG, p_session_token: token }); },
    setStatus: function (token, orderId, status) {
      return rpc("cafe_staff_set_status", { p_slug: SLUG, p_session_token: token, p_order_id: orderId, p_status: status });
    },
    addCategory: function (token, name) {
      return rpc("cafe_add_category", { p_slug: SLUG, p_session_token: token, p_name: name });
    },
    addProduct: function (token, p) {
      return rpc("cafe_add_product", { p_slug: SLUG, p_session_token: token, p_category_id: p.category_id,
        p_name: p.name, p_description: p.description || "", p_price: Number(p.price), p_image_url: p.image_url || "", p_stock: parseInt(p.stock, 10) || 0 });
    },
    setProductActive: function (token, productId, active) {
      return rpc("cafe_set_product_active", { p_slug: SLUG, p_session_token: token, p_product_id: productId, p_is_active: !!active });
    },
    deleteProduct: function (token, productId) {
      return rpc("cafe_delete_product", { p_slug: SLUG, p_session_token: token, p_product_id: productId });
    },
    setProductStock: function (token, productId, stock) {
      return rpc("cafe_set_product_stock", { p_slug: SLUG, p_session_token: token, p_product_id: productId, p_stock: parseInt(stock, 10) });
    },
    setDeliveryFee: function (token, orderId, fee) {
      return rpc("cafe_set_delivery_fee", { p_slug: SLUG, p_session_token: token, p_order_id: orderId, p_fee: Number(fee) });
    },
    staffLogout: function (token) {
      return rpc("cafe_staff_logout", { p_slug: SLUG, p_session_token: token });
    }
  };

  /* ---------- دخول العرض المؤقت SILIN / 123456789 ---------- */
  function isShowcaseLogin(email, password) {
    return SHOWCASE && normalizeEmail(email) === SHOWCASE_EMAIL
      && String(password || "") === SHOWCASE_PASSWORD;
  }
  function ensureShowcaseOrders() {
    var s = loadState(); cleanup(s);
    if (!s.orders.length) {
      var now = Date.now();
      var mk = function (code, name, phone, fulfilment, table, loc, items, status, minsAgo) {
        var lines = items.map(function (it) {
          var p = s.products.find(function (x) { return x.id === it[0]; }) || s.products[0];
          return { product_id: p.id, name: p.name, price: p.price, qty: it[1], line_total: p.price * it[1] };
        });
        var subtotal = lines.reduce(function (a, l) { return a + l.line_total; }, 0);
        return { id: uid("o"), public_code: code, tracking_token: uid("t") + uid(""),
          customer_name: name, phone: phone, receiver_name: "", fulfilment: fulfilment,
          table_number: table, location_url: loc, note: "", items: lines,
          subtotal: subtotal, delivery_fee: null, total: subtotal, status: status,
          created_at: new Date(now - minsAgo * 60e3).toISOString() };
      };
      s.orders = [
        mk("عرض1", "زبون تجريبي", "0910000000", "dine_in", "5", null, [["p2", 1], ["p6", 1]], "new", 4),
        mk("عرض2", "زبونة تجريبية", "0920000000", "delivery", null, "https://maps.google.com/?q=Tripoli", [["p4", 2]], "prep", 12),
        mk("عرض3", "زبون تجريبي", "0930000000", "pickup", null, null, [["p1", 1], ["p7", 2]], "ready", 25)
      ];
    }
    saveState(s);
  }
  function localShowcaseSession(role) {
    ensureShowcaseOrders();
    var s = loadState(); cleanup(s);
    var sess = { token: uid("s") + uid(""), role: role,
      expires_at: new Date(Date.now() + 12 * 3600e3).toISOString() };
    s.sessions.push(sess); saveState(s);
    return sess;
  }
  function showcaseSession(role) {
    var local = localShowcaseSession(role);
    if (role !== "admin" || DEMO) {
      return Promise.resolve({ session_token: "showcase:" + local.token, role: role,
        expires_at: local.expires_at, cafe_name: "SILIN", showcase: true });
    }
    /* إدارة العرض في الوضع الحي: جلسة قائمة حقيقية من القاعدة حتى
       يظهر المنتج المضاف فوراً في واجهة العميل. لا رجوع صامت للمحلي
       عند الفشل، حتى لا تتكرر إضافة لا تصل للعميل دون تنبيه. */
    return rpc("cafe_showcase_login", { p_slug: SLUG, p_password: SHOWCASE_PASSWORD })
      .then(function (r) {
        return { session_token: "showcase:" + r.session_token + ":" + local.token,
          role: role, expires_at: r.expires_at, cafe_name: r.cafe_name || "SILIN",
          showcase: true };
      })
      .catch(function (e) {
        throw new Error("تعذر فتح إدارة العرض الحية، فلم تُحفظ أي إضافة محلياً. "
          + (e && e.message ? e.message : ""));
      });
  }
  function isShowcaseToken(token) {
    return SHOWCASE && typeof token === "string" && token.indexOf("showcase:") === 0;
  }
  /* showcase:<محلي> للتوصيل/التجريبي، وshowcase:<حي>:<محلي> لإدارة العرض الحية */
  function showcaseParts(token) {
    var parts = String(token).slice("showcase:".length).split(":");
    return parts.length > 1 ? { live: parts[0], local: parts[1] }
                            : { live: null, local: parts[0] };
  }

  /* كل الدوال تُرجع Promise دائماً؛ أخطاء التحقق الفورية تصبح رفضاً لا استثناءً */
  function promisify(obj) {
    Object.keys(obj).forEach(function (k) {
      var fn = obj[k];
      obj[k] = function () {
        try { return Promise.resolve(fn.apply(null, arguments)); }
        catch (e) { return Promise.reject(e); }
      };
    });
    return obj;
  }
  var API = promisify(DEMO ? Demo : Live);
  if (SHOWCASE) {
    /* دخول العرض يسبق الدخول الحقيقي عند كتابة SILIN فقط؛ أي بريد آخر
       يذهب لحساب المدير الحقيقي كما هو، وكلمة توصيل أخرى للحقيقية. */
    var realAdminLogin = API.adminLogin, realStaffLogin = API.staffLogin;
    API.adminLogin = function (email, password) {
      if (isShowcaseLogin(email, password)) return showcaseSession("admin");
      if (normalizeEmail(email) === SHOWCASE_EMAIL)
        return Promise.reject(new Error("كلمة السر غير صحيحة"));
      return realAdminLogin(email, password);
    };
    API.staffLogin = function (role, password, email) {
      if (role === "delivery" && isShowcaseLogin(email, password))
        return showcaseSession("delivery");
      if (role === "delivery" && normalizeEmail(email) === SHOWCASE_EMAIL)
        return Promise.reject(new Error("كلمة السر غير صحيحة"));
      return realStaffLogin(role, password);
    };
    /* إدارة القائمة في جلسة العرض الحية تذهب للقاعدة فتظهر للعميل فوراً؛
       الطلبات المعروضة وحالاتها تجريبية محلية، فلا تُكشف طلبات حقيقية. */
    ["addCategory", "addProduct", "setProductActive",
     "deleteProduct", "setProductStock"].forEach(function (k) {
      var real = API[k];
      API[k] = function (token) {
        if (!isShowcaseToken(token)) return real.apply(null, arguments);
        var p = showcaseParts(token);
        var args = Array.prototype.slice.call(arguments);
        if (p.live && !DEMO) { args[0] = p.live; return real.apply(null, args); }
        if (!DEMO) /* جلسة عرض قديمة قبل الإصلاح: لا كتابة محلية صامتة */
          return Promise.reject(new Error("سجّلي الخروج ثم ادخلي من جديد حتى تصل إضافتك لواجهة العميل"));
        args[0] = p.local;
        try { return Promise.resolve(Demo[k].apply(null, args)); }
        catch (e) { return Promise.reject(e); }
      };
    });
    var realStaffOrders = API.staffOrders;
    API.staffOrders = function (token) {
      if (!isShowcaseToken(token)) return realStaffOrders(token);
      var p = showcaseParts(token);
      var localOrders;
      try { localOrders = Promise.resolve(Demo.staffOrders(p.local)); }
      catch (e) { localOrders = Promise.reject(e); }
      if (!p.live && !DEMO) {
        var sess = (loadState().sessions || []).find(function (x) { return x.token === p.local; });
        if (sess && sess.role === "admin")
          return Promise.reject(new Error("سجّلي الخروج ثم ادخلي من جديد حتى تظهر القائمة الحية"));
      }
      if (!p.live || DEMO) return localOrders;
      return Promise.all([realStaffOrders(p.live), localOrders]).then(function (r) {
        return { role: "admin", cafe_name: r[0].cafe_name || "SILIN",
          orders: r[1].orders, categories: r[0].categories, products: r[0].products };
      });
    };
    ["setStatus", "setDeliveryFee"].forEach(function (k) {
      var real = API[k];
      API[k] = function (token) {
        if (!isShowcaseToken(token)) return real.apply(null, arguments);
        var args = Array.prototype.slice.call(arguments);
        args[0] = showcaseParts(token).local;
        try { return Promise.resolve(Demo[k].apply(null, args)); }
        catch (e) { return Promise.reject(e); }
      };
    });
    var realStaffLogout = API.staffLogout;
    API.staffLogout = function (token) {
      if (!isShowcaseToken(token)) return realStaffLogout(token);
      var p = showcaseParts(token);
      var done = [];
      try { done.push(Promise.resolve(Demo.staffLogout(p.local))); } catch (e) { /* ignore */ }
      if (p.live && !DEMO) done.push(realStaffLogout(p.live).catch(function () { return true; }));
      return Promise.all(done).then(function () { return true; });
    };
  }
  API.isDemo = DEMO;
  API.showcaseLogin = SHOWCASE;
  API.demoSetupCode = null; /* لا رمز في التجريبي: الإدارة مفتوحة مباشرة لأسوم */
  API.slug = SLUG;

  function demoBanner() {
    if (!DEMO || typeof document === "undefined") return;
    var d = document.createElement("div");
    d.className = "demo-banner";
    d.textContent = "وضع تجريبي — غير مرتبط: نسخة أسوم حتى انتهاء البرمجة، والبيانات محلية على هذا الجهاز فقط.";
    document.body.insertBefore(d, document.body.firstChild);
  }
  function orderCard(o, opts) {
    opts = opts || {};
    var st = STATUS[o.status] || STATUS.new;
    var when = new Date(o.created_at);
    var remainH = Math.max(0, Math.round((when.getTime() + DAY - Date.now()) / 3600e3));
    var fulfilBadge = o.fulfilment === "dine_in"
      ? '<span class="type-badge">داخل الكافيه</span> <span class="table-badge">طاولة ' + esc(o.table_number || "؟") + "</span>"
      : '<span class="type-badge">' + esc(FULFIL[o.fulfilment] || o.fulfilment) + "</span>";
    var items = (o.items || []).map(function (i) {
      return '<div class="line"><span>' + esc(i.name) + " × " + esc(i.qty) + '</span><span>' + money(i.line_total) + "</span></div>";
    }).join("");
    var feeLine = o.fulfilment === "delivery"
      ? (o.delivery_fee == null
          ? '<div class="line"><span>رسوم التوصيل</span><span>تُحدد من التوصيل</span></div>'
          : '<div class="line"><span>رسوم التوصيل</span><span>' + money(o.delivery_fee) + "</span></div>")
      : "";
    var loc = o.fulfilment === "delivery" && o.location_url
      ? '<div class="loc-link"><span>موقع العميل على الخريطة</span><a href="' + esc(o.location_url) + '" target="_blank" rel="noopener">' + esc(o.location_url) + '</a>'
        + '<div class="acts"><button type="button" class="mini" data-copy="' + esc(o.location_url) + '">نسخ رابط الموقع</button>'
        + '<a class="mini brand" href="' + esc(o.location_url) + '" target="_blank" rel="noopener">فتح الموقع</a></div></div>'
      : "";
    return '<article class="order' + (opts.alert ? " alert-new" : "") + '" data-order-id="' + esc(o.id) + '">'
      + '<div class="order-head"><span class="num">طلب ' + esc(o.public_code || "") + "</span>" + fulfilBadge
      + (opts.alert ? '<span class="new-badge">طلب جديد</span>' : "")
      + '<span class="status ' + st.cls + '">' + st.label + "</span></div>"
      + '<div class="kv">'
      + "<div><span>العميل</span><b>" + esc(o.customer_name) + "</b></div>"
      + (o.receiver_name ? "<div><span>المستلم</span><b>" + esc(o.receiver_name) + "</b></div>" : "")
      + '<div><span>الهاتف</span><b class="phone">' + esc(o.phone) + "</b></div>"
      + (o.fulfilment === "dine_in" ? "<div><span>رقم الطاولة</span><b>" + esc(o.table_number || "") + "</b></div>" : "")
      + "<div><span>الوقت</span><b>" + esc(when.toLocaleString("ar-LY")) + "</b></div>"
      + (o.note ? "<div><span>ملاحظة</span><b>" + esc(o.note) + "</b></div>" : "")
      + "</div>"
      + '<div class="order-items">' + items + feeLine
      + '<div class="t"><span>المجموع' + (o.fulfilment === "delivery" && o.delivery_fee != null ? " مع التوصيل" : "") + '</span><span class="v">' + money(o.total) + "</span></div></div>"
      + loc
      + (opts.footer || "")
      + '<div class="order-foot"><span class="expiry">يُحذف تلقائياً بعد نحو ' + remainH + " ساعة</span></div>"
      + "</article>";
  }
  function bindCopyButtons(root) {
    (root || document).querySelectorAll("[data-copy]").forEach(function (b) {
      b.onclick = function () {
        var v = b.getAttribute("data-copy");
        if (navigator.clipboard) navigator.clipboard.writeText(v).then(function () { toast("نُسخ رابط الموقع"); });
        else toast(v);
      };
    });
  }

  global.CafeAPI = API;
  global.CafeUI = { esc: esc, money: money, toast: toast, STATUS: STATUS, FULFIL: FULFIL,
    Sound: Sound, demoBanner: demoBanner, orderCard: orderCard, bindCopyButtons: bindCopyButtons,
    productImage: productImage, DAY: DAY };
  if (typeof module !== "undefined" && module.exports) module.exports = { CafeAPI: API, CafeUI: global.CafeUI };
})(typeof window !== "undefined" ? window : globalThis);
