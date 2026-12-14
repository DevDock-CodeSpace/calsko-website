import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { LoaderCircle, Video } from 'lucide-react'
import { toast } from 'sonner'
import { Button } from '@/components/ui/button'
import { useAuth, useUserIdentity } from '@/features/auth/hooks'
import { conversationCallQuery, fetchJaasToken, startConversationCall, type JaasToken } from '@/features/live/api'
import { useLiveCall } from '@/features/live/call/context'
import { useNow } from '@/features/live/hooks'
import { LATE_JOIN_MS } from '@/features/live/time'
import { useAnyInCall } from '@/features/status/store'
import { liveSessionPath } from '@/features/teams/nav'
import { errorMessage } from '@/lib/errors'
import { ownWrite } from '@/lib/realtime'
import { cn } from '@/lib/utils'

type Props = {
  conversationId: string
  teamId: string
  teamSlug: string
  /** The meeting's title, as people see it in Meetings. */
  callTitle: string
  /** The chat's active members (ids), the caller included. */
  memberIds: string[]
  /** Until the members have loaded, nothing can start. */
  ready: boolean
  /** After a new call starts: tell the chat (a message, so the others are notified as usual). */
  onStarted: () => void
}

/**
 * Call, Join or In call, beside a direct or group chat's name (owner's choice, 2026-12-14: top left).
 *
 * Call starts a private meeting for the chat's members (live_sessions.conversation_id) and posts
 * "Started a call" in the chat. While a call of this chat is still joinable and someone else in the
 * chat is In a call (the group's status channel, already open), the button offers Join instead, so it
 * goes back to Call once everyone has hung up. The call itself runs in the app's CallDock.
 */
export function ConversationCallButton({ conversationId, teamId, teamSlug, callTitle, memberIds, ready, onStarted }: Props) {
  const { user } = useAuth()
  const identity = useUserIdentity()
  const { call, startCall, setMinimized } = useLiveCall()
  const queryClient = useQueryClient()
  const now = useNow(30_000)
  const othersInCall = useAnyInCall(memberIds.filter((id) => id !== user.id))
  const ongoing = useQuery({ ...conversationCallQuery(conversationId), enabled: othersInCall }).data ?? null
  const joinable = othersInCall && ongoing !== null && now <= Date.parse(ongoing.ends_at) + LATE_JOIN_MS
  const inThisCall = call !== null && call.conversationId === conversationId
  const isMember = memberIds.includes(user.id)

  const enter = (sessionId: string, jaas: JaasToken, title: string) =>
    startCall({
      sessionId,
      conversationId,
      jaas,
      title,
      displayName: identity.name,
      email: identity.email ?? '',
      returnTo: liveSessionPath(teamSlug, sessionId),
    })

  const start = useMutation({
    mutationFn: async () => {
      const { id } = await startConversationCall({ teamId, conversationId, title: callTitle })
      ownWrite('live_session_events', id)
      return { id, jaas: await fetchJaasToken(id) }
    },
    onSuccess: ({ id, jaas }) => {
      void queryClient.invalidateQueries({ queryKey: ['live'] })
      enter(id, jaas, callTitle)
      onStarted()
    },
    onError: (error) => toast.error(errorMessage(error)),
  })
  const join = useMutation({
    mutationFn: async (session: { id: string; title: string }) => ({ session, jaas: await fetchJaasToken(session.id) }),
    onSuccess: ({ session, jaas }) => enter(session.id, jaas, session.title),
    onError: (error) => toast.error(errorMessage(error)),
  })
  const pending = start.isPending || join.isPending

  if (inThisCall) {
    return (
      <Button variant="outline" size="sm" className="shrink-0" onClick={() => setMinimized(false)} title="You're in this call">
        <span className="size-2 rounded-full bg-red-500" aria-hidden />
        <span className="max-sm:sr-only">In call</span>
      </Button>
    )
  }

  const busy = call !== null
  const label = joinable ? 'Join call' : 'Call'
  return (
    <Button
      variant="outline"
      size="sm"
      className={cn(
        'shrink-0',
        joinable && 'border-emerald-500/40 bg-emerald-500/10 text-emerald-700 hover:bg-emerald-500/15 dark:text-emerald-300',
      )}
      disabled={!ready || !isMember || busy || pending}
      onClick={() => (joinable && ongoing ? join.mutate(ongoing) : start.mutate())}
      aria-label={joinable ? 'Join the call' : 'Start a call'}
      title={busy ? 'Leave your current call first' : joinable ? 'A call is going on in this chat' : 'Start a video call with everyone in this chat'}
    >
      {pending ? <LoaderCircle className="animate-spin" /> : <Video />}
      <span className="max-sm:sr-only">{label}</span>
    </Button>
  )
}
