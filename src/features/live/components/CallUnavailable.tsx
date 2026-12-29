import { useQuery } from '@tanstack/react-query'
import { ExternalLink } from 'lucide-react'
import { useState } from 'react'
import {
  AlertDialog,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from '@/components/ui/alert-dialog'
import { Button } from '@/components/ui/button'
import { callStatusQuery, outsideCallUrl, outsideStatusQuery, STATUS_PAGE } from '../call/status'

type CallUnavailableProps = {
  roomName: string
  onRetry: () => void
  /** The user went to the outside room: the call here is over for them. */
  onLeave: () => void
}

/** Shown in place of a call that didn't open: try again, or join the same meeting outside Calsko. */
export function CallUnavailable({ roomName, onRetry, onLeave }: CallUnavailableProps) {
  const [asking, setAsking] = useState(false)
  const calls = useQuery(callStatusQuery).data
  const outside = useQuery(outsideStatusQuery).data
  return (
    <div role="alert" className="flex h-full flex-col items-center justify-center gap-3 overflow-y-auto bg-muted p-4 text-center">
      <div className="space-y-1">
        <p className="text-sm font-medium">{calls === 'up' ? 'The video service is answering again' : 'The video service isn’t responding'}</p>
        <p className="max-w-sm text-xs text-muted-foreground">
          {calls === 'up'
            ? 'Try again to join the call.'
            : outside === 'down'
              ? 'The outside room, meet.jit.si, is down too. Agree on another call link in Chat, or try again in a few minutes.'
              : 'Calsko is working, but our video provider isn’t. Try again, or join this meeting outside Calsko.'}
        </p>
      </div>
      <div className="flex flex-wrap justify-center gap-2">
        <Button size="sm" onClick={onRetry}>
          Try again
        </Button>
        {/* Never offered as a dead end: only once meet.jit.si has answered. */}
        {outside === 'up' && (
          <Button size="sm" variant="outline" onClick={() => setAsking(true)}>
            Join outside Calsko
          </Button>
        )}
      </div>
      {calls !== 'up' && (
        <p className="text-xs text-muted-foreground">
          For further updates, see the{' '}
          <a href={STATUS_PAGE} target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-foreground">
            8x8 status page
          </a>
          .
        </p>
      )}

      <AlertDialog open={asking} onOpenChange={setAsking}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Join outside Calsko?</AlertDialogTitle>
            <AlertDialogDescription>
              This opens a room for this meeting on meet.jit.si in a new tab. Everyone who picks this option in this meeting
              lands in the same room. One person may have to sign in there to start it. Anyone with the link can join, so don’t
              use it for confidential calls.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Stay here</AlertDialogCancel>
            <Button asChild>
              <a href={outsideCallUrl(roomName)} target="_blank" rel="noreferrer" onClick={() => window.setTimeout(onLeave)}>
                <ExternalLink /> Open the room
              </a>
            </Button>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  )
}
