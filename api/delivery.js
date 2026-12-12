// Vercel function: server-side proxy for delivery companies (Yalidine, ZR
// Express, HHD Express / Ecotrack). Keeps API tokens out of the browser and
// avoids CORS. Callable only by a store admin.

import { createParcel, testConnection } from '../lib/deliveryProviders.js';

const getPlatformEnv = () => ({
  platformUrl: process.env.VITE_SUPABASE_URL || process.env.SUPABASE_URL || '',
  platformAnon: process.env.VITE_SUPABASE_ANON_KEY || process.env.SUPABASE_ANON_KEY || '',
});

const platformRequest = async (token, pathname, options = {}) => {
  const { platformUrl, platformAnon } = getPlatformEnv();
  const response = await fetch(`${platformUrl}${pathname}`, {
    ...options,
    headers: {
      apikey: platformAnon,
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      ...(options.headers || {})
    }
  });
  const text = await response.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  if (!response.ok) {
    const message = (data && (data.message || data.error_description || data.msg)) || `HTTP ${response.status}`;
    throw new Error(message);
  }
  return data;
};

const requireManager = async (token) => {
  if (!token) throw Object.assign(new Error('يلزم تسجيل الدخول'), { statusCode: 401 });
  const user = await platformRequest(token, '/auth/v1/user');
  if (!user?.id) throw Object.assign(new Error('جلسة غير صالحة'), { statusCode: 401 });
  const rows = await platformRequest(token, `/rest/v1/profiles?id=eq.${user.id}&select=role,store_id`);
  const profile = Array.isArray(rows) ? rows[0] : null;
  if (!profile || !['owner', 'merchant', 'staff'].includes(profile.role)) {
    throw Object.assign(new Error('هذه العملية لمدير المتجر فقط'), { statusCode: 403 });
  }
  return { user, profile };
};

const assertCanManageStore = (profile, storeId) => {
  if (profile.role === 'owner') return;
  if (!storeId || profile.store_id !== storeId) {
    throw Object.assign(new Error('ليس لديك صلاحية على هذا المتجر'), { statusCode: 403 });
  }
};

const loadOrderStoreId = async (token, orderId) => {
  const rows = await platformRequest(token, `/rest/v1/orders?id=eq.${encodeURIComponent(orderId)}&select=store_id`);
  const row = Array.isArray(rows) ? rows[0] : null;
  if (!row?.store_id) throw Object.assign(new Error('لم يتم العثور على الطلب'), { statusCode: 404 });
  return row.store_id;
};

const loadDeliverySettings = async (token, storeId) => {
  const rows = await platformRequest(token, `/rest/v1/config?store_id=eq.${storeId}&key=eq.delivery&select=data`);
  const row = Array.isArray(rows) ? rows[0] : null;
  if (!row?.data) throw new Error('لم يتم إعداد شركة التوصيل بعد (الإعدادات ← شركات التوصيل)');
  return row.data;
};

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');

  if (req.method === 'OPTIONS') {
    res.status(204).end();
    return;
  }
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'Method not allowed' });
    return;
  }
  const { platformUrl, platformAnon } = getPlatformEnv();
  if (!platformUrl || !platformAnon) {
    res.status(500).json({ error: 'إعدادات Supabase ناقصة على الخادم (VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY)' });
    return;
  }

  try {
    const token = String(req.headers.authorization || '').replace(/^Bearer\s+/i, '');
    const { profile } = await requireManager(token);

    const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
    const action = body.action;

    if (action === 'test') {
      if (!body.settings || typeof body.settings !== 'object' || Array.isArray(body.settings)) {
        res.status(400).json({ error: 'إعدادات التوصيل مطلوبة' });
        return;
      }
      if (!['owner', 'admin'].includes(profile.role)) {
        assertCanManageStore(profile, profile.store_id);
      }
      const result = await testConnection(body.settings);
      res.status(200).json(result);
      return;
    }

    if (action === 'create') {
      if (!body.order?.id) {
        res.status(400).json({ error: 'بيانات الطلب مطلوبة' });
        return;
      }
      const storeId = await loadOrderStoreId(token, String(body.order.id));
      assertCanManageStore(profile, storeId);
      const settings = await loadDeliverySettings(token, storeId);
      const shipment = await createParcel(settings, body.order);
      res.status(200).json(shipment);
      return;
    }

    res.status(400).json({ error: 'إجراء غير معروف' });
  } catch (error) {
    res.status(error.statusCode || 500).json({ error: error instanceof Error ? error.message : 'خطأ غير متوقع' });
  }
}
