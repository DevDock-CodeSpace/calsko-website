import { Extension } from '@tiptap/core'
import { DOMSerializer } from '@tiptap/pm/model'
import { Plugin, PluginKey } from '@tiptap/pm/state'
import type { EditorView } from '@tiptap/pm/view'
import { looksLikeMarkdown, tidyPastedHtml } from './paste'

/** Markdown goes in as rich HTML, so it takes the same path as anything copied from a web page. */
async function pasteMarkdown(view: EditorView, text: string) {
  let html = ''
  try {
    // The Markdown reader loads with the first Markdown paste, not with every doc.
    const { markdownDoc } = await import('./markdown')
    const { schema } = view.state
    const holder = document.createElement('div')
    holder.append(DOMSerializer.fromSchema(schema).serializeFragment(schema.nodeFromJSON(markdownDoc(text)).content))
    html = holder.innerHTML
  } catch (error) {
    console.warn('[docs] Markdown pasted as plain text', error)
  }
  // The doc was closed, or someone else took it over, while the reader loaded.
  if (view.isDestroyed || !view.editable) return
  if (html) view.pasteHTML(html)
  else view.pasteText(text)
}

/**
 * Keeps the structure of what's pasted from AI chats and web pages: Markdown text becomes
 * formatting, and HTML the editor would drop or flatten is adapted first (tidyPastedHtml).
 * "Paste without formatting" (Shift) and code blocks still take the text as it is.
 */
export const PasteFormats = Extension.create({
  name: 'pasteFormats',

  addProseMirrorPlugins() {
    let hasFiles = false
    let plain = false
    let shift = false
    return [
      new Plugin({
        key: new PluginKey('pasteFormats'),
        props: {
          handleDOMEvents: {
            keydown: (_view, event) => {
              shift = event.shiftKey
              return false
            },
            keyup: (_view, event) => {
              shift = event.shiftKey
              return false
            },
            paste: (_view, event) => {
              hasFiles = Boolean(event.clipboardData?.files.length)
              plain = shift
              return false
            },
          },
          // A copied image comes as a file too, which is uploaded: no link to it as well.
          transformPastedHTML: (html) => tidyPastedHtml(html, { linkImages: !hasFiles }),
          handlePaste: (view, event) => {
            const data = event.clipboardData
            if (!data || plain || data.files.length || data.getData('text/html')) return false
            if (!view.editable || view.state.selection.$from.parent.type.spec.code) return false
            const text = data.getData('text/plain')
            if (!looksLikeMarkdown(text)) return false
            void pasteMarkdown(view, text)
            return true
          },
        },
      }),
    ]
  },
})
