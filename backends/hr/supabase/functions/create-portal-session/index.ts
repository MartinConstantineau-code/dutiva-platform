import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2'
import { readProviderJsonAtMost } from '../_shared/httpBody.ts'
import { providerFetch } from '../_shared/providerFetch.ts'
import { bypassesPaywall } from '../_shared/adminAccess.ts'
import { readStripeSecretKey } from '../_shared/stripeSecret.ts'
import { makeCorsHeaders, withCors } from '../_shared/cors.ts'

/**
 * Opens a Stripe billing portal session for the signed-in account's Stripe
 * customer. Ported from the production dutiva-website repo's
 * create-portal-session function; see create-checkout-session for the
 * shared auth + admin-bypass pattern.
 */

const corsHeaders = makeCorsHeaders()

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(), 'Content-Type': 'application/json' },
  })
}

async function stripePost(path: string, params: Record<string, string>, secretKey: string) {
  const body = new URLSearchParams(params).toString()
  const res = await providerFetch(`https://api.stripe.com/v1${path}`, {
    method: 'POST',
    redirect: 'error',
    headers: {
      Authorization: `Bearer ${secretKey}`,
      'Content-Type': 'application/x-www-form-urlencoded',
    },
    body,
  })
  const parsed = await readProviderJsonAtMost(res)
  if (parsed === null) throw new Error('Stripe response invalid')
  return parsed as { url?: string }
}

const handler = async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders(req) })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const stripeKey = readStripeSecretKey(Deno.env.get('STRIPE_SECRET_KEY'))
  if (!stripeKey) return json({ error: 'Billing portal is temporarily unavailable.' }, 503)

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ error: 'Server configuration missing' }, 500)
  }

  const authHeader = req.headers.get('Authorization') ?? ''
  if (!authHeader.startsWith('Bearer ')) return json({ error: 'Unauthorized' }, 401)

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  })
  const adminClient = createClient(supabaseUrl, serviceRoleKey)
  const token = authHeader.replace('Bearer ', '')

  const { data: userData, error: userError } = await userClient.auth.getUser(token)
  const user = userData?.user
  if (userError || !user) return json({ error: 'Unauthorized' }, 401)

  if (bypassesPaywall(user.email)) {
    return json({ bypass: true, message: 'Internal accounts have no Stripe billing to manage.' })
  }

  const { data: profile } = await adminClient
    .from('profiles')
    .select('stripe_customer_id')
    .eq('id', user.id)
    .maybeSingle()

  if (!profile?.stripe_customer_id) {
    return json({ error: 'No active subscription found.' }, 404)
  }

  const siteUrl = Deno.env.get('SITE_URL') ?? 'https://dutiva.ca'
  const portalSession = await stripePost(
    '/billing_portal/sessions',
    { customer: profile.stripe_customer_id as string, return_url: `${siteUrl}/pricing` },
    stripeKey,
  )

  if (!portalSession?.url) return json({ error: 'Failed to create portal session.' }, 502)

  return json({ url: portalSession.url })
}

Deno.serve(async (req) => withCors(req, await handler(req)))