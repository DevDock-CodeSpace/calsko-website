import { queryOptions } from '@tanstack/react-query'
import { CALL_ORIGIN } from './load'

/** The free Jitsi site, run by 8x8 too: the way out when calls inside Calsko don't work. */
const OUTSIDE_ORIGIN = 'https://meet.jit.si'
export const STATUS_PAGE = 'https://status.8x8.com/'

/** One room per meeting, so everyone who takes this way out of the same meeting meets there. */
export const outsideCallUrl = (roomName: string) => `${OUTSIDE_ORIGIN}/Calsko-${roomName}`

const CHECK_TIMEOUT_MS = 10_000

/**
 * Does this Jitsi server answer? Other sites' answers can't be read with fetch, so its script is loaded
 * for real, in a sandboxed frame that can't touch the page. The address changes every time: a CDN's
 * saved copy says nothing about the server behind it.
 */
function answers(origin: string): Promise<boolean> {
  return new Promise((resolve) => {
    const frame = document.createElement('iframe')
    const done = (ok: boolean) => {
      window.clearTimeout(timer)
      window.removeEventListener('message', heard)
      frame.remove()
      resolve(ok)
    }
    const heard = (event: MessageEvent) => {
      if (event.source === frame.contentWindow) done(event.data === 'up')
    }
    const timer = window.setTimeout(() => done(false), CHECK_TIMEOUT_MS)
    window.addEventListener('message', heard)
    frame.hidden = true
    frame.setAttribute('sandbox', 'allow-scripts')
    const src = `${origin}/external_api.js?check=${Date.now()}`
    frame.srcdoc = `<script src="${src}" onload="parent.postMessage('up','*')" onerror="parent.postMessage('down','*')"></script>`
    document.body.append(frame)
  })
}

/** A second try before saying it's down, so one lost request raises no alarm. */
async function check(origin: string): Promise<'up' | 'down'> {
  if (await answers(origin)) return 'up'
  await new Promise((resolve) => window.setTimeout(resolve, 2_000))
  return (await answers(origin)) ? 'up' : 'down'
}

const statusQuery = (name: string, origin: string) =>
  queryOptions({
    queryKey: ['video-service', name],
    queryFn: () => check(origin),
    staleTime: 60_000,
    // Asked when a page showing it opens or is returned to; again and again only while it's down, to
    // say when it's back (never in a background tab). It goes to 8x8, not to Supabase.
    refetchInterval: (query) => (query.state.data === 'down' ? 30_000 : false),
  })

export const callStatusQuery = statusQuery('calls', CALL_ORIGIN)
export const outsideStatusQuery = statusQuery('outside', OUTSIDE_ORIGIN)
