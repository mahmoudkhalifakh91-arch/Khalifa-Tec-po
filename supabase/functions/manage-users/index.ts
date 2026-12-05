// إدارة موظفين المحل. المفتاح السري موجود على السيرفر بس، والدالة بتتأكد إن اللي بيطلب مدير نشط.
import { createClient } from 'npm:@supabase/supabase-js@2'

const DOMAIN = 'pos.khalifa.local'
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } })
const fail = (message: string, status = 400) => reply(status, { error: message })

function secretKey(): string {
  const keys = Deno.env.get('SUPABASE_SECRET_KEYS')
  if (keys) return JSON.parse(keys).default
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, secretKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  })

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '')
  const { data: auth, error: authError } = await admin.auth.getUser(token)
  if (authError || !auth.user) return fail('سجل دخول الأول', 401)

  const { data: me } = await admin.from('profiles').select('shop_id, role, active').eq('id', auth.user.id).maybeSingle()
  if (!me || !me.active || me.role !== 'manager') return fail('المدير بس يقدر يدير المستخدمين', 403)

  const body = await req.json().catch(() => null)
  if (!body) return fail('طلب غير صحيح')
  const password = String(body.password ?? '')

  if (body.action === 'create') {
    const username = String(body.username ?? '').trim().toLowerCase()
    if (!/^[a-z0-9][a-z0-9_-]{2,29}$/.test(username)) {
      return fail('اسم المستخدم 3 حروف إنجليزي أو أرقام على الأقل، من غير مسافات')
    }
    if (password.length < 6) return fail('كلمة المرور 6 حروف على الأقل')
    const role = body.role === 'manager' ? 'manager' : 'employee'
    const { data: created, error } = await admin.auth.admin.createUser({
      email: `${username}@${DOMAIN}`,
      password,
      email_confirm: true,
    })
    if (error || !created.user) return fail('تعذّر إنشاء الحساب، ممكن الاسم مستخدم قبل كده')
    const { error: profileError } = await admin.from('profiles')
      .insert({ id: created.user.id, shop_id: me.shop_id, username, role })
    if (profileError) {
      await admin.auth.admin.deleteUser(created.user.id)
      return fail('تعذّر ربط الحساب بالمحل')
    }
    return reply(200, { ok: true })
  }

  // باقي العمليات على مستخدم موجود، ولازم يكون من نفس المحل
  const id = String(body.id ?? '')
  const { data: target } = await admin.from('profiles').select('id').eq('id', id).eq('shop_id', me.shop_id).maybeSingle()
  if (!target) return fail('المستخدم مش موجود', 404)

  if (body.action === 'password') {
    if (password.length < 6) return fail('كلمة المرور 6 حروف على الأقل')
    const { error } = await admin.auth.admin.updateUserById(id, { password })
    if (error) return fail('تعذّر تغيير كلمة المرور')
    return reply(200, { ok: true })
  }

  if (body.action === 'active') {
    if (id === auth.user.id) return fail('مينفعش توقف حسابك')
    const { error } = await admin.from('profiles').update({ active: body.active === true }).eq('id', id)
    if (error) return fail('تعذّر تغيير حالة الحساب')
    return reply(200, { ok: true })
  }

  return fail('عملية غير معروفة')
})
