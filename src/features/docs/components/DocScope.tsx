import { Globe, Goal } from 'lucide-react'
import { CollectionIcon } from '@/features/collections/components/CollectionIcon'
import { useCollection } from '@/features/collections/hooks'
import { workspaceTypes } from '@/features/teams/permissions'
import type { DocSummary } from '../api'

/**
 * "Group-wide", the collection a group-level file is for (only its people open it), the plan it belongs
 * to (it sits in the plan's folder: only the people working on the plan open it), or the workspace
 * (type icon + title) a doc is assigned to.
 */
export function DocScope({ doc, plan }: { doc: Pick<DocSummary, 'workspace' | 'collection_id'>; plan?: string }) {
  const collection = useCollection(doc.workspace ? null : doc.collection_id)
  if (!doc.workspace && plan) {
    return (
      <span className="flex min-w-0 items-center gap-1.5 text-xs text-muted-foreground" title="A plan’s file: only the people working on the plan can open it">
        <Goal className="size-3.5 shrink-0" />
        <span className="truncate">{plan}</span>
      </span>
    )
  }
  if (!doc.workspace && collection) {
    return (
      <span className="flex min-w-0 items-center gap-1.5 text-xs text-muted-foreground" title={`Only people in ${collection.name} can open it`}>
        <CollectionIcon collection={collection} className="size-3.5" />
        <span className="truncate">{collection.name}</span>
      </span>
    )
  }
  if (!doc.workspace) {
    return (
      <span className="flex items-center gap-1.5 text-xs text-muted-foreground">
        <Globe className="size-3.5 shrink-0" />
        Group-wide
      </span>
    )
  }
  const Icon = workspaceTypes[doc.workspace.type].icon
  return (
    <span className="flex min-w-0 items-center gap-1.5 text-xs text-muted-foreground">
      <Icon className="size-3.5 shrink-0" />
      <span className="truncate">{doc.workspace.title}</span>
    </span>
  )
}
