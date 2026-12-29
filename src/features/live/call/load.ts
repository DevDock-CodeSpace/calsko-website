// Loads the JaaS (8x8) script ourselves, before the Jitsi SDK asks for it: the SDK only logs a failed
// load, keeps "Connecting…" up for good, and remembers the failure until the page is reloaded.
// Once the script has run, the SDK finds `JitsiMeetExternalAPI` on the window and uses it.

export const CALL_ORIGIN = 'https://8x8.vc'
/** How long the video service gets to answer before we say it isn't responding. */
export const CALL_TIMEOUT_MS = 15_000

const isLoaded = () => 'JitsiMeetExternalAPI' in window

/** Rejects when the script can't be loaded in time. Safe to call again: every call is a fresh try. */
export function loadCallScript(appId: string): Promise<void> {
  if (isLoaded()) return Promise.resolve()
  return new Promise((resolve, reject) => {
    const script = document.createElement('script')
    const fail = () => {
      window.clearTimeout(timer)
      script.remove()
      reject(new Error('The video service isn’t responding.'))
    }
    const timer = window.setTimeout(fail, CALL_TIMEOUT_MS)
    script.async = true
    script.src = `${CALL_ORIGIN}/${appId}/external_api.js`
    script.onload = () => {
      if (!isLoaded()) return fail()
      window.clearTimeout(timer)
      resolve()
    }
    script.onerror = fail
    document.head.appendChild(script)
  })
}
