import { useMutation, useQueryClient } from '@tanstack/react-query'
import { Globe, LoaderCircle, Plus } from 'lucide-react'
import { useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router'
import { Button } from '@/components/ui/button'
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { useCurrentTeam } from '@/features/teams/hooks'
import { workspaceTypes } from '@/features/teams/permissions'
import { useCollectionView } from '@/features/collections/hooks'
import { AccessChoice } from '@/features/docs/components/AccessChoice'
import { audienceFields, type Audience, type FileAccess } from '@/features/docs/sharing'
import { ownWrite } from '@/lib/realtime'

const TEAM_WIDE = 'team'

type CreateInScopeDialogProps = {
  /** Singular, lower case: "doc", "diagram". */
  noun: string
  placeholder: string
  /** Fixes the scope to this workspace (used inside a workspace tab). */
  workspaceId?: string
  /** Fixes the scope to group-wide (e.g. inside a group-wide folder). */
  groupWideOnly?: boolean
  /** It goes in this plan's folder: the people working on the plan open it. */
  planName?: string
  /**
   * It goes in a group-level folder: that folder's collection name (null: the whole group's). It takes
   * the folder's collection; left out, a group-level item is made at the top level.
   */
  folderCollection?: string | null
  /** Who may create in a scope (null = team-wide). Mirrors RLS; UI only. */
  canWrite: (workspaceId: string | null) => boolean
  create: (input: {
    teamId: string
    workspaceId: string | null
    title: string
    access: FileAccess
    collectionId: string | null
  }) => Promise<{ id: string }>
  /** The lists the new item shows up in, refetched after creating. */
  queryKeys: readonly (readonly string[])[]
  /** The table it is inserted into, so its own live-update echo isn't refetched as well. */
  table: string
  /** Where to go after creating. */
  pathFor: (id: string) => string
  /** Opened from elsewhere (a "New" menu): no button of its own. */
  open?: boolean
  onOpenChange?: (open: boolean) => void
}

/**
 * New doc/diagram/…: pick a title and a scope (Team-wide or a workspace), then open it.
 * Only scopes the user may write to are offered; renders nothing if there are none.
 */
export function CreateInScopeDialog({
  noun,
  placeholder,
  workspaceId,
  groupWideOnly = false,
  planName,
  folderCollection,
  canWrite,
  create: createItem,
  queryKeys,
  table,
  pathFor,
  open: openProp,
  onOpenChange,
}: CreateInScopeDialogProps) {
  const { team } = useCurrentTeam()
  // Only the collection being looked at (everything, in a group without collections).
  const { workspaces, home } = useCollectionView()
  const queryClient = useQueryClient()
  const navigate = useNavigate()

  const options = workspaceId
    ? canWrite(workspaceId)
      ? [workspaceId]
      : []
    : groupWideOnly
      ? canWrite(null)
        ? [TEAM_WIDE]
        : []
      : [...(canWrite(null) ? [TEAM_WIDE] : []), ...workspaces.filter((w) => canWrite(w.id)).map((w) => w.id)]
  const [openState, setOpenState] = useState(false)
  const controlled = openProp !== undefined
  const open = controlled ? openProp : openState
  const setOpen = (next: boolean) => {
    if (!controlled) setOpenState(next)
    onOpenChange?.(next)
  }
  const [title, setTitle] = useState('')
  const [scope, setScope] = useState(options[0] ?? TEAM_WIDE)
  // At the group's top level while looking at a collection one is in: for that collection, unless changed.
  const offerCollection = scope === TEAM_WIDE && folderCollection === undefined && !planName && home ? home : null
  const firstAudience: Audience = home && folderCollection === undefined && !planName ? 'collection' : 'place'
  const [access, setAccess] = useState<Audience>(firstAudience)
  const placeName =
    scope === TEAM_WIDE ? (folderCollection ?? 'the group') : (workspaces.find((w) => w.id === scope)?.title ?? 'this workspace')

  const create = useMutation({
    mutationFn: async () => {
      const fields = audienceFields(access, offerCollection?.id ?? null)
      const made = await createItem({ teamId: team.id, workspaceId: scope === TEAM_WIDE ? null : scope, title, ...fields })
      ownWrite(table, made.id)
      return made
    },
    onSuccess: async ({ id }) => {
      await Promise.all(queryKeys.map((queryKey) => queryClient.invalidateQueries({ queryKey })))
      setOpen(false)
      navigate(pathFor(id))
    },
  })

  if (options.length === 0) return null

  const submit = (event: FormEvent) => {
    event.preventDefault()
    if (title.trim()) create.mutate()
  }

  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        setOpen(next)
        if (!next) {
          setTitle('')
          setScope(options[0])
          setAccess(firstAudience)
          create.reset()
        }
      }}
    >
      {!controlled && (
        <DialogTrigger asChild>
          <Button size="sm">
            <Plus /> New {noun}
          </Button>
        </DialogTrigger>
      )}
      <DialogContent className="sm:max-w-md">
        <form onSubmit={submit} className="space-y-4">
          <DialogHeader>
            <DialogTitle>New {noun}</DialogTitle>
            <DialogDescription>
              {workspaceId ? `A new ${noun} in this workspace.` : `Pick where the ${noun} belongs and who can open it.`}
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-1.5">
            <Label htmlFor="new-item-title">Title</Label>
            <Input
              id="new-item-title"
              value={title}
              maxLength={200}
              placeholder={placeholder}
              onChange={(e) => setTitle(e.target.value)}
              required
              autoFocus
            />
          </div>
          {!workspaceId && !groupWideOnly && (
            <div className="space-y-1.5">
              <Label htmlFor="new-item-scope">Belongs to</Label>
              <Select value={scope} onValueChange={setScope}>
                <SelectTrigger id="new-item-scope" className="w-full">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  {options.map((id) => {
                    if (id === TEAM_WIDE) {
                      return (
                        <SelectItem key={id} value={id}>
                          <Globe className="text-muted-foreground" />
                          Group-wide
                        </SelectItem>
                      )
                    }
                    const workspace = workspaces.find((w) => w.id === id)
                    if (!workspace) return null
                    const Icon = workspaceTypes[workspace.type].icon
                    return (
                      <SelectItem key={id} value={id}>
                        <Icon className="text-muted-foreground" />
                        {workspace.title}
                      </SelectItem>
                    )
                  })}
                </SelectContent>
              </Select>
              <p className="text-xs text-muted-foreground">This can’t be changed later.</p>
            </div>
          )}
          <AccessChoice
            value={access}
            onChange={setAccess}
            placeName={placeName}
            planName={planName}
            collectionName={offerCollection?.name}
          />
          {create.isError && (
            <p role="alert" className="text-sm text-destructive">
              {create.error.message}
            </p>
          )}
          <DialogFooter>
            <Button type="submit" disabled={!title.trim() || create.isPending}>
              {create.isPending && <LoaderCircle className="animate-spin" />}
              Create {noun}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}
