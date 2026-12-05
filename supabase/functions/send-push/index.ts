// بيبعت إشعار Push (Firebase Cloud Messaging) لمديري المحل لما صنف يوصل للحد الأدنى أو الأقصى.
// بيتنادى مرة واحدة لكل حدث جديد (مش كل بيعة)، فاستهلاك الباقة المجانية قليل جداً.
// السر FIREBASE_SERVICE_ACCOUNT موجود على السيرفر بس، والدالة بتتأكد إن اللي بيطلب مستخدم نشط في المحل.
import { createClient } from 'npm:@supabase/supabase-js@2'

const MAX_EVENTS = 10
const MAX_TOKENS = 50
const CHANNEL_ID = 'stock_alerts' // نفس قناة التطبيق (notify_stub.dart)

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

// ---------- Google OAuth2 بحساب الخدمة (بيتخزّن في الذاكرة ساعة، فمفيش طلب جديد لكل إشعار) ----------
type ServiceAccount = { client_email: string; private_key: string; project_id: string }
let cached: { token: string; exp: number } | null = null

const b64url = (data: ArrayBuffer | string) => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data)
  let s = ''
  for (const b of bytes) s += String.fromCharCode(b)
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000)
  if (cached && cached.exp - 60 > now) return cached.token
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0))
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'])
  const head = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
  const claim = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  }))
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${head}.${claim}`))
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${head}.${claim}.${b64url(sig)}`,
    }),
  })
  if (!res.ok) throw new Error(`oauth ${res.status}`)
  const j = await res.json()
  cached = { token: j.access_token, exp: now + (j.expires_in ?? 3600) }
  return cached.token
}

type Ev = { title: string; body: string; tag: string }

/** ok = اتبعت، dead = التوكن مات (الجهاز اتمسح منه التطبيق) فبنشيله، error = مشكلة مؤقتة */
async function send(sa: ServiceAccount, bearer: string, token: string, ev: Ev): Promise<'ok' | 'dead' | 'error'> {
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${bearer}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      message: {
        token,
        notification: { title: ev.title, body: ev.body },
        data: { tag: ev.tag },
        // tag: نفس الصنف يستبدل إشعاره القديم بدل ما يتكرر في القايمة
        android: { priority: 'HIGH', notification: { channel_id: CHANNEL_ID, tag: ev.tag } },
      },
    }),
  })
  if (res.ok) return 'ok'
  if (res.status === 404) return 'dead'
  console.error('fcm', res.status, (await res.text()).slice(0, 300))
  return 'error'
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, secretKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  })

  const jwt = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '')
  const { data: auth, error: authError } = await admin.auth.getUser(jwt)
  if (authError || !auth.user) return fail('سجل دخول الأول', 401)

  const { data: me } = await admin.from('profiles').select('shop_id, active').eq('id', auth.user.id).maybeSingle()
  if (!me || !me.active) return fail('الحساب غير نشط', 403)

  const body = await req.json().catch(() => null)
  if (!body || !Array.isArray(body.events)) return fail('طلب غير صحيح')
  const events: Ev[] = body.events
    .slice(0, MAX_EVENTS)
    .map((e: Record<string, unknown>) => ({
      title: String(e?.title ?? '').slice(0, 120),
      body: String(e?.body ?? '').slice(0, 300),
      tag: String(e?.tag ?? 'stock').slice(0, 60),
    }))
    .filter((e: Ev) => e.title)
  if (!events.length) return reply(200, { ok: true, sent: 0 })
  const exclude = typeof body.exclude_token === 'string' ? body.exclude_token : ''

  // المستلمين: مديرين المحل النشطين بس
  const { data: managers } = await admin.from('profiles').select('id')
    .eq('shop_id', me.shop_id).eq('role', 'manager').eq('active', true)
  const ids = (managers ?? []).map((m: { id: string }) => m.id)
  if (!ids.length) return reply(200, { ok: true, sent: 0 })

  const { data: rows } = await admin.from('device_tokens').select('token').in('user_id', ids).limit(MAX_TOKENS)
  const tokens = (rows ?? []).map((r: { token: string }) => r.token).filter((t: string) => t !== exclude)
  if (!tokens.length) return reply(200, { ok: true, sent: 0 }) // مفيش جهاز: مش بنكلّم جوجل أصلاً

  const raw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  if (!raw) return fail('إعدادات Firebase ناقصة على السيرفر', 500)
  let sa: ServiceAccount
  try {
    sa = JSON.parse(raw)
  } catch {
    return fail('إعدادات Firebase غير صحيحة', 500)
  }

  let bearer: string
  try {
    bearer = await accessToken(sa)
  } catch (e) {
    console.error('token', String(e))
    return fail('تعذّر الاتصال بـ Firebase', 502)
  }

  let sent = 0
  const dead = new Set<string>()
  await Promise.all(tokens.map(async (token: string) => {
    for (const ev of events) {
      const r = await send(sa, bearer, token, ev)
      if (r === 'ok') sent++
      if (r === 'dead') {
        dead.add(token)
        return
      }
    }
  }))
  if (dead.size) await admin.from('device_tokens').delete().in('token', [...dead])
  return reply(200, { ok: true, sent, removed: dead.size })
})
