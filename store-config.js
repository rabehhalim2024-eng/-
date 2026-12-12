// ===========================================================================
//  ملف الإعداد اليدوي الوحيد — عدّله ثم ارفعه مع الموقع (لا يحتاج إعادة بناء)
//  ONE manual deployment file — edit, then upload with the site (no rebuild).
// ===========================================================================
//
// 1) أنشئ مشروع Supabase ثم نفّذ ملف store-setup.sql في SQL Editor.
// 2) Supabase -> Project Settings -> API: انسخ Project URL و anon public key.
// 3) ضع القيم أسفله، ثم ارفع هذا الملف في جذر الاستضافة باسم store-config.js.
// 4) حساب مالك المنصة: سجّل من صفحة "إنشاء حساب" ثم نفّذ في SQL Editor:
//
//      update public.profiles set role = 'owner' where email = 'owner@example.com';
//
//    (لا تضع كلمة مرور هنا — هذا الملف يصل إلى متصفح الزوار.)
//
// platformMode: true = المنصة متعددة المتاجر (صفحة البداية + رابط لكل متجر).
// اجعلها true دائمًا لهذه المنصة حتى يرى الزوار صفحة التسجيل والأسعار.
//
// ملاحظة: مفتاح Gemini يظهر في المتصفح، استخدم مفتاحًا مقيّدًا بحدود استهلاك.
// ===========================================================================

window.__STORE_CONFIG__ = {
  supabaseUrl: 'https://crubonukczvykrftnquy.supabase.co',
  supabaseAnonKey: 'sb_publishable_Tohi-sDVlGZMtbVHVvWXkQ_Buv_bySN',
  geminiApiKey: '',
  platformMode: true
};
