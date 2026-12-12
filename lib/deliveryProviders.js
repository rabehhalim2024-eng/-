// Server-side adapters for Algerian delivery companies:
// - Yalidine (api.yalidine.app, X-API-ID / X-API-TOKEN)
// - ZR Express (procolis.com/api_v1, token / key headers)
// - HHD Express and any Ecotrack courier (https://<courier>.ecotrack.dz, Bearer token)

export const PROVIDER_NAMES = {
  yalidine: 'Yalidine',
  zr: 'ZR Express',
  hhd: 'HHD Express'
};

export const YALIDINE_BASE = 'https://api.yalidine.app';
export const ZR_BASE = 'https://procolis.com/api_v1';

// 58 wilayas; the 10 new wilayas are sent under their parent wilaya because
// carriers still route by the historical 48 + 10 codes.
const WILAYA_CODES = {
  'أدرار': 1, 'الشلف': 2, 'الأغواط': 3, 'أم البواقي': 4, 'باتنة': 5, 'بجاية': 6,
  'بسكرة': 7, 'بشار': 8, 'البليدة': 9, 'البويرة': 10, 'تمنراست': 11, 'تبسة': 12,
  'تلمسان': 13, 'تيارت': 14, 'تيزي وزو': 15, 'الجزائر': 16, 'الجلفة': 17, 'جيجل': 18,
  'سطيف': 19, 'سعيدة': 20, 'سكيكدة': 21, 'سيدي بلعباس': 22, 'عنابة': 23, 'قالمة': 24,
  'قسنطينة': 25, 'المدية': 26, 'مستغانم': 27, 'المسيلة': 28, 'معسكر': 29, 'ورقلة': 30,
  'وهران': 31, 'البيض': 32, 'إليزي': 33, 'برج بوعريريج': 34, 'بومرداس': 35, 'الطارف': 36,
  'تندوف': 37, 'تيسمسيلت': 38, 'الوادي': 39, 'خنشلة': 40, 'سوق أهراس': 41, 'تيبازة': 42,
  'ميلة': 43, 'عين الدفلى': 44, 'النعامة': 45, 'عين تموشنت': 46, 'غرداية': 47, 'غليزان': 48,
  // New wilayas (2021) mapped to their parent codes.
  'تيميمون': 1, 'برج باجي مختار': 1, 'أولاد جلال': 7, 'بني عباس': 8, 'إن صالح': 11,
  'عين قزام': 11, 'تقرت': 30, 'جانت': 33, 'المغير': 39, 'المنيعة': 47
};

const WILAYA_ALIASES = {
  'الجزائر العاصمة': 'الجزائر',
  'الجزائر الوسطى': 'الجزائر',
  'سيدي بلعباس': 'سيدي بلعباس',
  'عين تموشنت': 'عين تموشنت'
};

const strip = (value) => String(value || '').replace(/\s+/g, ' ').trim();

const normalizeArabic = (value) => strip(value)
  .replace(/[أإآ]/g, 'ا')
  .replace(/ة/g, 'ه')
  .replace(/ى/g, 'ي');

export const resolveWilayaCode = (wilayaName) => {
  const name = strip(wilayaName);
  if (!name) return null;
  if (WILAYA_CODES[name]) return WILAYA_CODES[name];

  const alias = WILAYA_ALIASES[name];
  if (alias && WILAYA_CODES[alias]) return WILAYA_CODES[alias];

  const normalized = normalizeArabic(name);
  for (const [key, code] of Object.entries(WILAYA_CODES)) {
    if (normalizeArabic(key) === normalized) return code;
  }
  for (const [key, code] of Object.entries(WILAYA_CODES)) {
    const normalizedKey = normalizeArabic(key);
    if (normalizedKey.includes(normalized) || normalized.includes(normalizedKey)) return code;
  }
  return null;
};

const httpJson = async (url, { method = 'GET', headers = {}, body, timeout = 25000 } = {}) => {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeout);
  try {
    const response = await fetch(url, {
      method,
      headers: { Accept: 'application/json', ...(body ? { 'Content-Type': 'application/json' } : {}), ...headers },
      body: body ? JSON.stringify(body) : undefined,
      signal: controller.signal
    });
    const text = await response.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch { data = text; }
    return { ok: response.ok, status: response.status, data };
  } catch (error) {
    const message = error?.name === 'AbortError' ? 'انتهت مهلة الاتصال بشركة التوصيل' : (error?.message || 'تعذر الاتصال بشركة التوصيل');
    return { ok: false, status: 0, data: null, error: message };
  } finally {
    clearTimeout(timer);
  }
};

const errorText = (result, fallback) => {
  const data = result?.data;
  if (typeof data === 'string' && data.trim()) return strip(data).slice(0, 200);
  if (data && typeof data === 'object') {
    const candidates = [
      data.message, data.error, data.MessageRetour, data.msg,
      data.errors && (Array.isArray(data.errors) ? data.errors.join(' - ') : JSON.stringify(data.errors)),
      data.detail
    ];
    const found = candidates.find((item) => typeof item === 'string' && item.trim());
    if (found) return found;
  }
  return result?.error || `${fallback} (HTTP ${result?.status || 0})`;
};

export const ecotrackOrigin = (rawUrl) => {
  const trimmed = strip(rawUrl);
  if (!trimmed) throw new Error('عنوان Ecotrack مطلوب (مثال: https://hhdexpress.ecotrack.dz)');
  let url;
  try {
    url = new URL(trimmed.startsWith('http') ? trimmed : `https://${trimmed}`);
  } catch {
    throw new Error('عنوان Ecotrack غير صالح');
  }
  if (url.protocol !== 'https:' || !/(^|\.)ecotrack\.dz$/i.test(url.hostname)) {
    throw new Error('عنوان Ecotrack يجب أن ينتهي بـ .ecotrack.dz');
  }
  return url.origin;
};

const splitName = (fullName) => {
  const parts = strip(fullName).split(' ').filter(Boolean);
  const first = parts[0] || 'عميل';
  const family = parts.length > 1 ? parts.slice(1).join(' ') : first;
  return { first, family };
};

const productList = (order, max = 150) =>
  order.items.map((item) => `${item.name} x${item.quantity}`).join(', ').slice(0, max);

const amount = (order) => Math.round(Number(order.total) || 0);

const requireOrderFields = (order) => {
  if (!order || !order.id) throw new Error('بيانات الطلب غير مكتملة');
  if (!order.wilaya) throw new Error('ولاية الطلب غير محددة');
  if (!order.commune) throw new Error('بلدية الطلب غير محددة');
  if (!Array.isArray(order.items) || order.items.length === 0) throw new Error('الطلب لا يحتوي على منتجات');
  if (!resolveWilayaCode(order.wilaya)) throw new Error(`تعذر تحديد رقم الولاية: ${order.wilaya}`);
};

/* ------------------------------------------------------------------ Yalidine */

const yalidineHeaders = (settings) => ({
  'X-API-ID': settings.yalidine.apiId,
  'X-API-TOKEN': settings.yalidine.apiToken
});

const yalidineStopDesk = async (settings, wilayaCode, commune) => {
  const result = await httpJson(
    `${YALIDINE_BASE}/v1/centers/?wilaya_id=${wilayaCode}&page_size=100`,
    { headers: yalidineHeaders(settings) }
  );
  if (!result.ok) throw new Error(errorText(result, 'تعذر جلب مكاتب Yalidine'));

  const centers = Array.isArray(result.data?.data) ? result.data.data : [];
  if (centers.length === 0) throw new Error(`لا يوجد مكتب Yalidine في ولاية ${commune || wilayaCode}`);

  const target = normalizeArabic(commune);
  const match = centers.find((center) => normalizeArabic(center.commune_name) === target);
  const chosen = match || centers[0];
  if (!chosen?.center_id) throw new Error('تعذر تحديد مكتب Yalidine للتوصيل');
  return String(chosen.center_id);
};

const createYalidineParcel = async (settings, order) => {
  const wilayaCode = resolveWilayaCode(order.wilaya);
  const isStopdesk = order.deliveryType === 'office';
  const { first, family } = splitName(order.customerName);

  const parcel = {
    order_id: String(order.id),
    from_wilaya_name: settings.yalidine.fromWilaya,
    firstname: first,
    familyname: family,
    contact_phone: order.phone,
    address: strip(order.address) || order.commune,
    to_commune_name: order.commune,
    to_wilaya_name: order.wilaya,
    product_list: productList(order),
    price: amount(order),
    do_insurance: false,
    declared_value: amount(order),
    length: 0,
    width: 0,
    height: 0,
    weight: 0,
    freeshipping: false,
    is_stopdesk: isStopdesk,
    has_exchange: false
  };

  if (isStopdesk) {
    parcel.stopdesk_id = await yalidineStopDesk(settings, wilayaCode, order.commune);
  }

  const result = await httpJson(`${YALIDINE_BASE}/v1/parcels/`, {
    method: 'POST',
    headers: yalidineHeaders(settings),
    body: [parcel]
  });
  if (!result.ok) throw new Error(errorText(result, 'رفضت Yalidine إنشاء الطرد'));

  const dataObj = result.data && typeof result.data === 'object' ? result.data : {};
  const entries = Array.isArray(dataObj) ? dataObj : Object.values(dataObj);
  const row = entries.find((item) => item && typeof item === 'object') || {};
  const success = row.success === true || row.success === 'true' || row.success === 1;
  if (!success) throw new Error(strip(row.message) || 'رفضت Yalidine إنشاء الطرد');
  if (!row.tracking) throw new Error('لم تُرجع Yalidine رقم تتبع');

  return { tracking: String(row.tracking), labelUrl: row.label ? String(row.label) : undefined };
};

/* ------------------------------------------------------------ ZR Express */

const createZrParcel = async (settings, order) => {
  const colis = {
    Tracking: '',
    TypeLivraison: order.deliveryType === 'office' ? '1' : '0',
    TypeColis: '0',
    Confrimee: settings.zr.confirmed ? '1' : '',
    Client: strip(order.customerName) || 'عميل',
    MobileA: order.phone,
    MobileB: '',
    Adresse: strip(order.address) || order.commune,
    IDWilaya: String(resolveWilayaCode(order.wilaya)),
    Commune: order.commune,
    Total: String(amount(order)),
    Note: `طلب #${order.id}`,
    TProduit: productList(order, 250),
    id_Externe: String(order.id),
    Source: ''
  };

  const result = await httpJson(`${ZR_BASE}/add_colis`, {
    method: 'POST',
    headers: { token: settings.zr.token, key: settings.zr.key },
    body: { Colis: [colis] }
  });
  if (!result.ok) throw new Error(errorText(result, 'رفض ZR Express إنشاء الطرد'));

  const row = Array.isArray(result.data?.Colis) ? result.data.Colis[0] : null;
  if (!row) throw new Error('لم يُرجع ZR Express أي نتيجة');
  if (strip(row.MessageRetour) !== 'Good') {
    throw new Error(strip(row.MessageRetour) || 'رفض ZR Express إنشاء الطرد');
  }
  if (!row.Tracking) throw new Error('لم يُرجع ZR Express رقم تتبع');

  return { tracking: String(row.Tracking) };
};

/* ------------------------------------------- HHD Express / Ecotrack couriers */

const createEcotrackParcel = async (settings, order) => {
  const base = ecotrackOrigin(settings.hhd.baseUrl);
  const payload = {
    reference: String(order.id),
    nom_client: strip(order.customerName).slice(0, 255) || 'عميل',
    telephone: order.phone,
    telephone_2: '',
    adresse: (strip(order.address) || order.commune).slice(0, 255),
    commune: order.commune,
    code_wilaya: resolveWilayaCode(order.wilaya),
    montant: amount(order),
    remarque: `طلب #${order.id}`.slice(0, 255),
    produit: productList(order, 255),
    type: 1,
    stop_desk: order.deliveryType === 'office' ? 1 : 0
  };

  const result = await httpJson(`${base}/api/v1/create/order`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${settings.hhd.apiToken}` },
    body: payload
  });
  if (!result.ok) throw new Error(errorText(result, 'رفضت شركة التوصيل إنشاء الطرد'));

  const data = result.data || {};
  const tracking = data.tracking || data.Tracking || data.data?.tracking || data.data?.code;
  if (!tracking) throw new Error(errorText(result, 'لم تُرجع شركة التوصيل رقم تتبع'));

  return { tracking: String(tracking) };
};

/* ------------------------------------------------------------------ Public */

export const testConnection = async (settings) => {
  if (!settings || typeof settings !== 'object') throw new Error('إعدادات التوصيل غير متوفرة');

  switch (settings.provider) {
    case 'yalidine': {
      if (!settings.yalidine?.apiId || !settings.yalidine?.apiToken) {
        throw new Error('أدخل API ID و API TOKEN الخاصين بـ Yalidine');
      }
      const result = await httpJson(`${YALIDINE_BASE}/v1/wilayas/?page_size=1`, { headers: yalidineHeaders(settings) });
      if (!result.ok) throw new Error(errorText(result, 'بيانات Yalidine غير صحيحة'));
      return { ok: true };
    }
    case 'zr': {
      if (!settings.zr?.token || !settings.zr?.key) {
        throw new Error('أدخل Token و Key الخاصين بـ ZR Express');
      }
      const result = await httpJson(`${ZR_BASE}/token`, { headers: { token: settings.zr.token, key: settings.zr.key } });
      if (!result.ok) throw new Error(errorText(result, 'بيانات ZR Express غير صحيحة'));
      const status = strip(result.data?.Statut);
      if (status && !/activ/i.test(status)) throw new Error(status);
      return { ok: true };
    }
    case 'hhd': {
      if (!settings.hhd?.apiToken) throw new Error('أدخل API Token الخاص بـ HHD Express');
      const base = ecotrackOrigin(settings.hhd.baseUrl);
      const result = await httpJson(`${base}/api/v1/get/wilayas`, {
        headers: { Authorization: `Bearer ${settings.hhd.apiToken}` }
      });
      if (!result.ok) throw new Error(errorText(result, 'بيانات HHD Express غير صحيحة'));
      return { ok: true };
    }
    default:
      throw new Error('اختر شركة توصيل أولاً');
  }
};

export const createParcel = async (settings, order) => {
  if (!settings?.enabled) throw new Error('ربط شركة التوصيل غير مفعّل في الإعدادات');
  requireOrderFields(order);

  let result;
  switch (settings.provider) {
    case 'yalidine':
      if (!settings.yalidine?.apiId || !settings.yalidine?.apiToken || !settings.yalidine?.fromWilaya) {
        throw new Error('إعدادات Yalidine ناقصة (API ID / API TOKEN / ولاية الانطلاق)');
      }
      result = await createYalidineParcel(settings, order);
      break;
    case 'zr':
      if (!settings.zr?.token || !settings.zr?.key) throw new Error('إعدادات ZR Express ناقصة (Token / Key)');
      result = await createZrParcel(settings, order);
      break;
    case 'hhd':
      if (!settings.hhd?.apiToken) throw new Error('إعدادات HHD Express ناقصة (API Token)');
      result = await createEcotrackParcel(settings, order);
      break;
    default:
      throw new Error('شركة التوصيل غير مدعومة');
  }

  return {
    ...result,
    provider: settings.provider,
    providerName: PROVIDER_NAMES[settings.provider]
  };
};
