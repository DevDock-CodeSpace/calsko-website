import { teamLogoUrl } from '@/features/teams/api'
import { teamTypes } from '@/features/teams/permissions'
import type { Collection } from '@/features/workspaces/api'
import { cn } from '@/lib/utils'

/** A collection's own logo when it has one, else the icon of its type. */
export function CollectionIcon({ collection, className }: { collection: Pick<Collection, 'type' | 'logo_path'>; className?: string }) {
  const Icon = teamTypes[collection.type].icon
  if (!collection.logo_path) return <Icon className={cn('size-4 shrink-0 text-muted-foreground', className)} />
  return <img src={teamLogoUrl(collection.logo_path)} alt="" className={cn('size-4 shrink-0 rounded-sm object-cover', className)} />
}
