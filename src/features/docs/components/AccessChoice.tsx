import { Lock, Users } from 'lucide-react'
import { cn } from '@/lib/utils'
import { PLAN_PEOPLE } from '../folders'
import type { Audience } from '../sharing'

/**
 * "Who can open it" when making a doc, whiteboard or folder: everyone in its place (in a plan's folder,
 * the people working on the plan), or at the group's top level while looking at a collection, its
 * people (the default) or the whole group; or only its maker and the people they add (Restricted).
 * Group owners/admins always can.
 */
export function AccessChoice({
  value,
  onChange,
  placeName,
  planName,
  collectionName,
}: {
  value: Audience
  onChange: (access: Audience) => void
  /** "the group", or the workspace's title. */
  placeName: string
  /** It goes in this plan's folder. */
  planName?: string
  /** It goes at the group's top level while this collection is in view: offer it. */
  collectionName?: string
}) {
  const options: { value: Audience; icon: typeof Users; title: string; hint: string }[] = [
    ...(planName
      ? [{ value: 'place' as const, icon: Users, title: `People working on ${planName}`, hint: PLAN_PEOPLE }]
      : collectionName
        ? [
            {
              value: 'collection' as const,
              icon: Users,
              title: `Everyone in ${collectionName}`,
              hint: 'Its people and the members of its projects and courses. Hidden from the rest of the group.',
            },
            { value: 'place' as const, icon: Users, title: 'Everyone in the group', hint: 'Every collection included.' },
          ]
        : [{ value: 'place' as const, icon: Users, title: `Everyone in ${placeName}`, hint: 'Anyone who can open it there.' }]),
    { value: 'restricted', icon: Lock, title: 'Only me and people I add', hint: 'Hidden from everyone else. Share it later.' },
  ]
  // 'collection' offered no longer (another place was picked): the place's people.
  const current = value === 'collection' && !collectionName ? 'place' : value
  return (
    <fieldset className="space-y-1.5">
      <legend className="mb-1.5 text-sm font-medium">Who can open it</legend>
      <div role="radiogroup" className="grid gap-1.5">
        {options.map((option) => (
          <button
            key={option.value}
            type="button"
            role="radio"
            aria-checked={current === option.value}
            onClick={() => onChange(option.value)}
            className={cn(
              'flex items-start gap-2.5 rounded-md border px-3 py-2 text-left transition-colors',
              current === option.value ? 'border-brand bg-brand/5' : 'hover:bg-muted/50',
            )}
          >
            <option.icon className={cn('mt-0.5 size-4 shrink-0', current === option.value ? 'text-brand' : 'text-muted-foreground')} />
            <span className="min-w-0">
              <span className="block truncate text-sm font-medium">{option.title}</span>
              <span className="block text-xs text-muted-foreground">{option.hint}</span>
            </span>
          </button>
        ))}
      </div>
      <p className="text-xs text-muted-foreground">Group owners and admins can always open it.</p>
    </fieldset>
  )
}
