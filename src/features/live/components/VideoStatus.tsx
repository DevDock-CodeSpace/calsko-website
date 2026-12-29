import { useQuery } from '@tanstack/react-query'
import { cn } from '@/lib/utils'
import { callStatusQuery, STATUS_PAGE } from '../call/status'

/** Whether video calls work right now, checked against the video servers themselves. */
export function VideoStatus({ className }: { className?: string }) {
  const { data } = useQuery(callStatusQuery)
  if (!data) return null
  const down = data === 'down'
  return (
    <p role="status" className={cn('flex items-start gap-2 text-xs text-muted-foreground', className)}>
      <span aria-hidden className={cn('mt-1 size-2 shrink-0 rounded-full', down ? 'bg-destructive' : 'bg-emerald-500')} />
      {down ? (
        <span>
          <span className="font-medium text-foreground">Video calls are down right now.</span> Our provider, 8x8, isn’t
          responding. This updates by itself when they’re back.{' '}
          <a href={STATUS_PAGE} target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-foreground">
            8x8 status page
          </a>
        </span>
      ) : (
        <span>Video calls are working</span>
      )}
    </p>
  )
}
