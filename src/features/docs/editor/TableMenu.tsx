import { CellSelection } from '@tiptap/pm/tables'
import type { Editor } from '@tiptap/react'
import { BubbleMenu } from '@tiptap/react/menus'
import {
  BetweenHorizontalStart,
  BetweenVerticalStart,
  FoldHorizontal,
  FoldVertical,
  PanelTop,
  Trash2,
} from 'lucide-react'
import { Divider, ToolButton } from './FormatBubble'

/** Room the toolbar needs above the table. */
const TOOLBAR_SPACE = 52

function scrollParentTop(element: HTMLElement): number {
  for (let el = element.parentElement; el; el = el.parentElement) {
    if (/auto|scroll/.test(getComputedStyle(el).overflowY)) return Math.max(0, el.getBoundingClientRect().top)
  }
  return 0
}

/** The table around the cursor, as the toolbar's anchor: its top edge, or the top of the page once that has scrolled away. */
function tableAnchor(editor: Editor) {
  const { node } = editor.view.domAtPos(editor.state.selection.from)
  const table = (node instanceof HTMLElement ? node : node.parentElement)?.closest<HTMLElement>('.tableWrapper')
  if (!table) return null
  const getBoundingClientRect = () => {
    const rect = table.getBoundingClientRect()
    const top = Math.min(rect.bottom, Math.max(rect.top, scrollParentTop(table) + TOOLBAR_SPACE))
    return new DOMRect(rect.left, top, rect.width, rect.bottom - top)
  }
  return { getBoundingClientRect, contextElement: table }
}

/** Row and column buttons above the table the cursor is in (selected text gets FormatBubble instead). */
export function TableMenu({ editor }: { editor: Editor }) {
  const chain = () => editor.chain().focus()
  return (
    <BubbleMenu
      editor={editor}
      pluginKey="tableMenu"
      options={{ placement: 'top-start', offset: 8, flip: false }}
      getReferencedVirtualElement={() => tableAnchor(editor)}
      shouldShow={({ editor: e, state }) =>
        e.isEditable && e.isActive('table') && (state.selection.empty || state.selection instanceof CellSelection)
      }
      className="z-20 flex items-center gap-0.5 rounded-md bg-foreground p-1 text-background shadow-xl"
    >
      <ToolButton icon={BetweenVerticalStart} label="Add column" onClick={() => chain().addColumnAfter().run()} />
      <ToolButton icon={BetweenHorizontalStart} label="Add row" onClick={() => chain().addRowAfter().run()} />
      <Divider />
      <ToolButton icon={FoldHorizontal} label="Delete column" onClick={() => chain().deleteColumn().run()} />
      <ToolButton icon={FoldVertical} label="Delete row" onClick={() => chain().deleteRow().run()} />
      <Divider />
      <ToolButton icon={PanelTop} label="Header row" onClick={() => chain().toggleHeaderRow().run()} />
      <ToolButton icon={Trash2} label="Delete table" onClick={() => chain().deleteTable().run()} />
    </BubbleMenu>
  )
}
