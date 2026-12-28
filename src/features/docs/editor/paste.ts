// Pure helpers for pasting into docs and issue descriptions (used by PasteFormats).

const FENCE = /^ {0,3}(```|~~~)/m
const TABLE_RULE = /^ {0,3}\|?[ \t]*:?-{2,}:?[ \t]*(\|[ \t]*:?-{2,}:?[ \t]*)+\|?[ \t]*$/m
const SUBHEADING = /^#{2,6} \S/m
const TITLE = /^\s*# \S.*\r?\n\s*\r?\n/
const CHECKBOX = /^\s*[-*+] \[[ xX]\] \S/m
const LINK = /\[[^\]\n]+\]\(https?:\/\/[^)\s]+\)/
const LIST_ITEM = /^(?:[-*+]|\d{1,3}[.)]) \S/gm
const DIFF = /^(@@ |diff --git )/m

/**
 * Is this text Markdown? Careful on purpose: a `#` comment alone (shell, Python, YAML) isn't enough.
 * A wrong guess can be undone, or avoided with "paste without formatting".
 */
export function looksLikeMarkdown(text: string): boolean {
  if (!text.trim() || DIFF.test(text)) return false
  if ([FENCE, TABLE_RULE, SUBHEADING, TITLE, CHECKBOX, LINK].some((sign) => sign.test(text))) return true
  return (text.match(LIST_ITEM)?.length ?? 0) >= 2
}

/** The box of a checklist item written the way GitHub and AI chats do (a real checkbox in a plain bullet). */
function itemCheckbox(item: Element): Element | null {
  return item.querySelector(
    ':scope > input[type=checkbox], :scope > label > input[type=checkbox], :scope > p:first-child > input[type=checkbox]',
  )
}

function tidyChecklists(root: HTMLElement): boolean {
  let changed = false
  for (const list of root.querySelectorAll('ul:not([data-type])')) {
    const items = [...list.children].filter((child) => child.tagName === 'LI')
    if (!items.length || !items.every(itemCheckbox)) continue
    list.setAttribute('data-type', 'taskList')
    for (const item of items) {
      const box = itemCheckbox(item)
      item.setAttribute('data-type', 'taskItem')
      item.setAttribute('data-checked', String(box?.hasAttribute('checked') ?? false))
      box?.remove()
    }
    changed = true
  }
  return changed
}

/** Docs have three heading levels: deeper ones become the smallest. */
function tidyHeadings(root: HTMLElement): boolean {
  const deep = root.querySelectorAll('h4, h5, h6')
  for (const heading of deep) {
    const h3 = document.createElement('h3')
    h3.append(...heading.childNodes)
    heading.replaceWith(h3)
  }
  return deep.length > 0
}

/** AI chats put a language label and a Copy button inside the block, around the code. */
function tidyCodeBlocks(root: HTMLElement): boolean {
  let changed = false
  for (const pre of root.querySelectorAll('pre')) {
    const inner = pre.querySelectorAll('code, .cm-content')
    // Several pieces (a line each) are the code itself, not a label around it.
    if (inner.length !== 1) continue
    const source = inner[0]
    const wrapped = pre.children.length !== 1 || pre.firstElementChild !== source
    if (!wrapped && !source.querySelector('br')) continue
    for (const br of source.querySelectorAll('br')) br.replaceWith('\n')
    const code = document.createElement('code')
    const language = /(?:^|\s)(language-[\w+#-]+)/.exec(`${source.className} ${pre.className}`)?.[1]
    if (language) code.className = language
    code.textContent = source.textContent
    pre.replaceChildren(code)
    changed = true
  }
  return changed
}

/** Images on other sites can't be stored here, so they stay as links instead of vanishing. Icons are left out. */
function linkImages(root: HTMLElement): boolean {
  let changed = false
  for (const img of root.querySelectorAll('img:not([data-doc-image])')) {
    const src = img.getAttribute('src') ?? ''
    if (!/^https?:\/\//i.test(src)) continue
    const width = Number.parseInt(img.getAttribute('width') ?? '', 10)
    const label = img.getAttribute('alt')?.trim() || 'Image'
    const around = img.closest('a')
    if (width <= 32 || around?.textContent?.trim()) {
      img.remove()
    } else if (around) {
      img.replaceWith(label)
    } else {
      const link = document.createElement('a')
      link.href = src
      link.textContent = label
      img.replaceWith(link)
    }
    changed = true
  }
  return changed
}

/** Adapts copied HTML to what the editor can hold. Content copied from Calsko is left alone. */
export function tidyPastedHtml(html: string, options: { linkImages: boolean }): string {
  if (html.includes('data-pm-slice') || !/<(input|h[4-6]|pre|img)[\s>]/i.test(html)) return html
  // Parsed into an inert document: nothing in it runs or loads.
  const { body } = new DOMParser().parseFromString(html, 'text/html')
  const changed = [
    tidyChecklists(body),
    tidyHeadings(body),
    tidyCodeBlocks(body),
    options.linkImages && linkImages(body),
  ].some(Boolean)
  return changed ? body.innerHTML : html
}
