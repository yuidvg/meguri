import { DurableObject } from 'cloudflare:workers'
import { checked, channels, Invalid, type Plan } from './core.ts'
import { attempt, boundedBody, search, timeout, type Job } from './search.ts'
import { saved } from './store.ts'
import { interpret, conclude } from './ai.ts'
import prompt from '../web/eval/prompt.txt'

interface Env {
  APP: DurableObjectNamespace<Meguri>
  HOST: DurableObjectNamespace<Site>
  ASSETS: Fetcher
  MEGURI_PASSWORD?: string
  AI?: Ai
}
const encoder = new TextEncoder()
const plain = (msg: string, status: number) =>
  new Response(msg, { status, headers: { 'Content-Type': 'text/plain; charset=utf-8' } })

// 同じホストは全利用者・全検索で一列にする。応答を読み終えてから2秒空ける。
export class Site extends DurableObject<Env> {
  private tail = Promise.resolve()
  private after = 0
  async read(job: Job) {
    const previous = this.tail
    let release!: () => void
    this.tail = new Promise((resolve) => {
      release = resolve
    })
    try {
      await previous
      const wait = this.after - Date.now()
      if (Math.max(this.after, Date.now()) >= job.deadline) return timeout
      if (wait > 0) await new Promise((resolve) => setTimeout(resolve, wait))
      try {
        return await attempt(job)
      } finally {
        this.after = Date.now() + 2000
      }
    } finally {
      release()
    }
  }
}

export class Meguri extends DurableObject<Env> {
  async fetch(req: Request) {
    const path = new URL(req.url).pathname
    try {
      let input
      if (req.method === 'POST') {
        if (req.headers.get('content-type')?.split(';')[0].trim() !== 'application/json')
          return plain('JSON が必要です', 415)
        const limit =
          path === '/api/saved' ? 4 * 1024 * 1024 : path === '/api/conclude' ? 512 * 1024 : 65536
        const body = await boundedBody(req.body, limit)
        input = JSON.parse(new TextDecoder().decode(body))
        if (path === '/api/plan') return Response.json(await interpret(input, this.env.AI, prompt))
        if (path === '/api/conclude') return Response.json(await conclude(input, this.env.AI))
        if (path === '/api/search') return this.stream(checked(input), req.signal)
      }
      const route = path.match(/^\/api\/saved(?:\/([0-9-]{1,40}))?$/)
      if (route) return saved(this.ctx.storage, req.method, route[1], input)
      return plain('見つかりません', 404)
    } catch (e) {
      if (e instanceof Invalid) return plain(e.message, 400)
      if (e instanceof RangeError) return plain('本文が大きすぎます', 413)
      if (e instanceof SyntaxError || e instanceof TypeError)
        return plain('入力が正しくありません', 400)
      return plain('処理できませんでした', 500)
    }
  }
  private stream(plan: Plan, signal: AbortSignal) {
    const abort = new AbortController()
    signal.addEventListener('abort', () => abort.abort(), { once: true })
    const get = (job: Job) => this.env.HOST.getByName(new URL(job.url).hostname).read(job)
    const body = new ReadableStream<Uint8Array>({
      start(controller) {
        const emit = (event: object) => {
          if (!abort.signal.aborted)
            controller.enqueue(encoder.encode(JSON.stringify(event) + '\n'))
        }
        const beat = setInterval(() => emit({ EvBeat: [] }), 1500)
        search(plan, channels, get, emit, abort.signal)
          .catch(() => emit({ EvFailed: '検索を完了できませんでした' }))
          .finally(() => {
            clearInterval(beat)
            if (!abort.signal.aborted) controller.close()
          })
      },
      cancel() {
        abort.abort()
      },
    })
    return new Response(body, {
      headers: {
        'Content-Type': 'application/x-ndjson; charset=utf-8',
        'Cache-Control': 'no-store, no-transform',
      },
    })
  }
}

async function route(req: Request, env: Env) {
  if (!env.MEGURI_PASSWORD || !/^[!-~]{16,128}$/.test(env.MEGURI_PASSWORD))
    return plain('Worker の Secret に MEGURI_PASSWORD を設定してください。', 503)
  const expected = encoder.encode('Basic ' + btoa('meguri:' + env.MEGURI_PASSWORD))
  const auth = encoder.encode(req.headers.get('Authorization') || '')
  if (auth.length !== expected.length || !crypto.subtle.timingSafeEqual(auth, expected))
    return new Response('認証が必要です', {
      status: 401,
      headers: { 'WWW-Authenticate': 'Basic realm="meguri"' },
    })
  const url = new URL(req.url)
  if (req.headers.get('origin') && req.headers.get('origin') !== url.origin)
    return plain('別のサイトからは操作できません', 403)
  const headers = new Headers()
  for (const key of ['Content-Type', 'Accept', 'If-None-Match'])
    if (req.headers.has(key)) headers.set(key, req.headers.get(key)!)
  const cleanReq = new Request(req, { headers })
  return url.pathname.startsWith('/api/')
    ? env.APP.getByName('meguri').fetch(cleanReq)
    : env.ASSETS.fetch(cleanReq)
}
export default {
  async fetch(req, env) {
    const upstream = await route(req, env)
    const res = new Response(upstream.body, upstream)
    res.headers.set('Cache-Control', 'private, no-store, no-transform')
    res.headers.set('Referrer-Policy', 'no-referrer')
    res.headers.set('X-Content-Type-Options', 'nosniff')
    res.headers.set(
      'Content-Security-Policy',
      "default-src 'self'; img-src https: data:; style-src 'self' 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
    )
    return res
  },
} satisfies ExportedHandler<Env>
