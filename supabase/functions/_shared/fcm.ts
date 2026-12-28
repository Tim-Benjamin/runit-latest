// Google OAuth for FCM HTTP v1 (shared by push + announce).
export interface ServiceAccount {
  project_id: string
  client_email: string
  private_key: string
  token_uri?: string
}

// ── Google OAuth token (cached until shortly before it expires) ────────────
let cached: { token: string; until: number } | null = null

function b64url(data: Uint8Array | string): string {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : data
  let bin = ''
  for (const b of bytes) bin += String.fromCharCode(b)
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

export async function googleToken(sa: ServiceAccount): Promise<string> {
  if (cached && cached.until > Date.now()) return cached.token
  const now = Math.floor(Date.now() / 1000)
  const tokenUri = sa.token_uri ?? 'https://oauth2.googleapis.com/token'
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: tokenUri,
    iat: now,
    exp: now + 3600,
  }))
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0))
  const key = await crypto.subtle.importKey(
    'pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'],
  )
  const signature = new Uint8Array(
    await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${header}.${claims}`)),
  )
  const res = await fetch(tokenUri, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claims}.${b64url(signature)}`,
    }),
  })
  const body = await res.json()
  if (!res.ok) throw new Error(`Google token error: ${JSON.stringify(body)}`)
  cached = { token: body.access_token, until: Date.now() + (body.expires_in - 120) * 1000 }
  return cached.token
}

export function serviceAccount(): ServiceAccount {
  const raw = Deno.env.get('FCM_SERVICE_ACCOUNT')
  if (!raw) throw new Error('FCM_SERVICE_ACCOUNT is not set')
  return JSON.parse(raw) as ServiceAccount
}

/** Sends one FCM v1 message. Returns the raw Response. */
export async function sendFcm(sa: ServiceAccount, message: Record<string, unknown>): Promise<Response> {
  const access = await googleToken(sa)
  return fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message }),
  })
}
