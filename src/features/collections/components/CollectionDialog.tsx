import { useMutation, useQueryClient } from '@tanstack/react-query'
import { LoaderCircle } from 'lucide-react'
import { useEffect, useRef, useState, type ChangeEvent, type FormEvent } from 'react'
import { toast } from 'sonner'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { checkLogoFile, LOGO_TYPES, type TeamType } from '@/features/teams/api'
import { useCurrentTeam } from '@/features/teams/hooks'
import { teamTypes } from '@/features/teams/permissions'
import type { Collection } from '@/features/workspaces/api'
import { errorMessage } from '@/lib/errors'
import { createCollection, updateCollection } from '../api'
import { CollectionIcon } from './CollectionIcon'

/** New collection, or (with `collection`) its name, type and logo. Mount it only while open. */
export function CollectionDialog({ collection, onClose }: { collection?: Collection; onClose: () => void }) {
  const { team } = useCurrentTeam()
  const queryClient = useQueryClient()
  const [name, setName] = useState(collection?.name ?? '')
  const [type, setType] = useState<TeamType>(collection?.type ?? 'general')
  // Saved with the rest: a picked file, null = remove the logo, undefined = leave it.
  const [logo, setLogo] = useState<{ file: File; preview: string } | null>()
  const fileInput = useRef<HTMLInputElement>(null)
  const preview = logo?.preview
  useEffect(() => () => void (preview && URL.revokeObjectURL(preview)), [preview])
  const currentLogo = logo === undefined ? (collection?.logo_path ?? null) : null

  const pickLogo = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0]
    event.target.value = ''
    if (!file) return
    try {
      checkLogoFile(file)
      setLogo({ file, preview: URL.createObjectURL(file) })
    } catch (error) {
      toast.error(errorMessage(error))
    }
  }

  const save = useMutation({
    mutationFn: async () => {
      const input = { name, type, logo: logo ? logo.file : logo }
      if (collection) await updateCollection(team.id, collection, input)
      else await createCollection(team.id, input)
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['workspaces', 'team', team.id] })
      toast.success(collection ? 'Saved' : `${name.trim()} created`)
      onClose()
    },
  })

  const submit = (event: FormEvent) => {
    event.preventDefault()
    if (name.trim()) save.mutate()
  }

  return (
    <Dialog open onOpenChange={(open) => !open && onClose()}>
      <DialogContent>
        <form onSubmit={submit} className="space-y-4">
          <DialogHeader>
            <DialogTitle>{collection ? 'Edit collection' : 'New collection'}</DialogTitle>
            <DialogDescription>
              A collection holds courses, projects and spaces, and has its own people. Open something to it and they
              all get in without being added one by one.
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-1.5">
            <Label htmlFor="collection-name">Name</Label>
            <Input
              id="collection-name"
              value={name}
              maxLength={80}
              placeholder="Learning"
              onChange={(e) => setName(e.target.value)}
              required
              autoFocus
            />
          </div>
          <div className="space-y-1.5">
            <Label htmlFor="collection-type">Type</Label>
            <Select value={type} onValueChange={(v) => setType(v as TeamType)}>
              <SelectTrigger id="collection-type" className="w-full">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {(Object.keys(teamTypes) as TeamType[]).map((value) => {
                  const { label, icon: Icon } = teamTypes[value]
                  return (
                    <SelectItem key={value} value={value}>
                      <Icon className="text-muted-foreground" />
                      {label}
                    </SelectItem>
                  )
                })}
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-1.5">
            <Label>Logo</Label>
            <div className="flex items-center gap-3">
              <div className="flex size-12 shrink-0 items-center justify-center overflow-hidden rounded-md border bg-muted">
                {preview ? (
                  <img src={preview} alt="" className="size-full object-cover" />
                ) : (
                  <CollectionIcon collection={{ type, logo_path: currentLogo }} className={currentLogo ? 'size-full rounded-none' : 'size-6'} />
                )}
              </div>
              <input ref={fileInput} type="file" accept={LOGO_TYPES.join(',')} className="hidden" aria-label="Logo file" onChange={pickLogo} />
              <Button type="button" variant="outline" size="sm" onClick={() => fileInput.current?.click()}>
                {preview || currentLogo ? 'Change' : 'Upload'}
              </Button>
              {(preview || currentLogo) && (
                <Button type="button" variant="ghost" size="sm" onClick={() => setLogo(collection?.logo_path ? null : undefined)}>
                  Remove
                </Button>
              )}
            </div>
            <p className="text-xs text-muted-foreground">Optional. A square PNG, JPG or WebP works best (max 2 MB).</p>
          </div>
          {save.isError && (
            <p role="alert" className="text-sm text-destructive">
              {save.error.message}
            </p>
          )}
          <DialogFooter>
            <Button type="submit" disabled={!name.trim() || save.isPending}>
              {save.isPending && <LoaderCircle className="animate-spin" />}
              {collection ? 'Save' : 'Create collection'}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}
