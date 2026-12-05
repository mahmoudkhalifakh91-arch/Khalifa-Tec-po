/// إعدادات الربط بـ Supabase.
/// المفتاح هنا هو الـ publishable (العام) وآمن يتحط في التطبيق، لأن الحماية الفعلية
/// بتتم من سياسات الـ RLS في قاعدة البيانات. ممنوع تحط هنا أبداً مفتاح service_role أو secret.
const supabaseUrl = 'https://xlhgispyetfrskcxqfbm.supabase.co';
const supabasePublishableKey = 'sb_publishable_2xddufbKFCPo1Hlav-GNqA_bFd55evN';
