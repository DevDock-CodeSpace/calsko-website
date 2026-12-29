import { JaaSMeeting } from '@jitsi/react-sdk'
import { useEffect, useState } from 'react'
import { DockSpinner } from '@/components/DockSpinner'
import { CALL_ORIGIN, CALL_TIMEOUT_MS, loadCallScript } from '../call/load'
import { CallUnavailable } from './CallUnavailable'
import type { JaasToken } from '../api'

type JitsiRoomProps = {
  jaas: JaasToken
  subject: string
  displayName: string
  email: string
  /** The user hung up (or the call closed). */
  onLeave: () => void
}

function Spinner() {
  return (
    <div className="flex h-full flex-col items-center justify-center gap-3 text-sm text-muted-foreground">
      <DockSpinner label={null} />
      Connecting…
    </div>
  )
}

/** The call, or why there isn't one. "Try again" starts over with a fresh load. */
export default function JitsiRoom(props: JitsiRoomProps) {
  const [attempt, setAttempt] = useState(0)
  return <Room key={attempt} {...props} onRetry={() => setAttempt((n) => n + 1)} />
}

/**
 * The embedded JaaS (8x8) meeting. Lazy-loaded, so the Jitsi SDK is only
 * downloaded when someone joins. Identity and the moderator flag come from the
 * signed token; recording/streaming are off in the token's features.
 */
function Room({ jaas, subject, displayName, email, onLeave, onRetry }: JitsiRoomProps & { onRetry: () => void }) {
  const [script, setScript] = useState<'loading' | 'ready' | 'failed'>('loading')
  // The script can come from a cache while the meeting itself is down: a working meeting page
  // talks to us as soon as it opens. The meeting stays mounted, so a slow one still shows up.
  const [silent, setSilent] = useState(false)

  useEffect(() => {
    let current = true
    loadCallScript(jaas.appId).then(
      () => current && setScript('ready'),
      (error: unknown) => {
        console.warn('[live] Video service did not load', error)
        if (current) setScript('failed')
      },
    )
    return () => {
      current = false
    }
  }, [jaas.appId])

  useEffect(() => {
    if (script !== 'ready') return
    const timer = window.setTimeout(() => setSilent(true), CALL_TIMEOUT_MS)
    const heard = (event: MessageEvent) => {
      if (event.origin !== CALL_ORIGIN) return
      window.clearTimeout(timer)
      window.removeEventListener('message', heard)
      setSilent(false)
    }
    window.addEventListener('message', heard)
    return () => {
      window.clearTimeout(timer)
      window.removeEventListener('message', heard)
    }
  }, [script])

  const unavailable = <CallUnavailable roomName={jaas.roomName} onRetry={onRetry} onLeave={onLeave} />
  if (script === 'failed') return unavailable
  if (script === 'loading') return <Spinner />
  return (
    <div className="relative size-full overflow-hidden bg-muted">
      {silent && <div className="absolute inset-0 z-10">{unavailable}</div>}
      <JaaSMeeting
        appId={jaas.appId}
        roomName={jaas.roomName}
        jwt={jaas.token}
        userInfo={{ displayName, email }}
        spinner={Spinner}
        configOverwrite={{
          subject,
          prejoinConfig: { enabled: true },
          startWithAudioMuted: true,
          disableDeepLinking: true,
          disableInviteFunctions: true,
          enableWelcomePage: false,
          readOnlyName: true,
        }}
        interfaceConfigOverwrite={{ SHOW_PROMOTIONAL_CLOSE_PAGE: false }}
        getIFrameRef={(node) => {
          node.style.height = '100%'
          node.style.width = '100%'
        }}
        onReadyToClose={onLeave}
      />
    </div>
  )
}
