// The dashboard's WYSIWYG editor for guides (RNewsWeb.GuideLive.Form), built
// on Tiptap. It offers only what news pages show: paragraphs, headings,
// lists, tables, bold, italics, code and links. After every change it puts
// the document, as JSON, in the hidden input that the form sends; the server
// turns that into Markdown (RNewsWeb.GuideLive.Markdown).
import {Editor, Extension} from "@tiptap/core"
import StarterKit from "@tiptap/starter-kit"
import {TableKit} from "@tiptap/extension-table"
import {Placeholder} from "@tiptap/extensions"

const webAddress = /^https?:\/\/[^\s)]+$/i

const GuideEditor = {
  mounted() {
    this.input = this.el.querySelector("input[type=hidden]")
    this.words = this.el.querySelector("[data-words]")
    this.tableTools = this.el.querySelector("[data-table-tools]")
    this.linkBar = this.el.querySelector("[data-link-bar]")
    this.linkInput = this.linkBar.querySelector("input")
    this.buttons = [...this.el.querySelectorAll("[data-cmd]")]

    const hook = this
    const Shortcuts = Extension.create({
      name: "guideShortcuts",
      priority: 1000,
      addKeyboardShortcuts() {
        // News pages show no nested lists, so Tab does not make one.
        const inList = () => this.editor.isActive("listItem") && !this.editor.isActive("table")
        return {
          Tab: inList,
          "Shift-Tab": inList,
          "Mod-k": () => (hook.openLink(), true),
        }
      },
    })

    this.editor = new Editor({
      element: this.el.querySelector("[data-editor]"),
      extensions: [
        StarterKit.configure({
          heading: {levels: [2]},
          blockquote: false,
          codeBlock: false,
          hardBreak: false,
          horizontalRule: false,
          strike: false,
          underline: false,
          // Without autolink, a link ends where it ends: text typed after
          // it is not part of it.
          link: {
            openOnClick: false,
            autolink: false,
            defaultProtocol: "https",
            protocols: ["http", "https"],
            isAllowedUri: (url) => webAddress.test(url),
          },
        }),
        TableKit.configure({table: {resizable: false}}),
        Placeholder.configure({placeholder: "Start writing, or import a Markdown file."}),
        Shortcuts,
      ],
      content: this.el.dataset.html || "",
      editorProps: {
        attributes: {class: "guide-prose", "aria-label": "Guide text", spellcheck: "true"},
      },
      onUpdate: () => this.sync(),
      onTransaction: () => this.refresh(),
    })

    for (const button of this.buttons) {
      button.addEventListener("mousedown", (e) => e.preventDefault())
      button.addEventListener("click", () => this.run(button.dataset.cmd))
    }

    // The link field is not part of the form: no live validation, and Enter
    // applies the link instead of saving the guide.
    for (const type of ["input", "change"]) {
      this.linkInput.addEventListener(type, (e) => e.stopPropagation())
    }
    this.linkInput.addEventListener("keydown", (e) => {
      if (e.key === "Enter") (e.preventDefault(), this.applyLink())
      if (e.key === "Escape") (e.preventDefault(), this.closeLink())
    })
    this.linkBar.querySelector("[data-link-apply]").addEventListener("click", () => this.applyLink())
    this.linkBar.querySelector("[data-link-remove]").addEventListener("click", () => {
      this.editor.chain().extendMarkRange("link").unsetLink().run()
      this.closeLink()
    })

    this.handleEvent("guide-editor:set", ({html}) => this.editor.commands.setContent(html, {emitUpdate: true}))
    this.sync()
    this.refresh()
  },

  destroyed() {
    this.editor.destroy()
  },

  run(cmd) {
    if (cmd === "link") return this.openLink()

    const chain = this.editor.chain().focus()
    const commands = {
      undo: () => chain.undo(),
      redo: () => chain.redo(),
      paragraph: () => chain.setParagraph(),
      heading: () => chain.toggleHeading({level: 2}),
      bold: () => chain.toggleBold(),
      italic: () => chain.toggleItalic(),
      code: () => chain.toggleCode(),
      bulletList: () => chain.toggleBulletList(),
      orderedList: () => chain.toggleOrderedList(),
      table: () => chain.insertTable({rows: 3, cols: 3, withHeaderRow: true}),
      addRowAfter: () => chain.addRowAfter(),
      addColumnAfter: () => chain.addColumnAfter(),
      deleteRow: () => chain.deleteRow(),
      deleteColumn: () => chain.deleteColumn(),
      deleteTable: () => chain.deleteTable(),
    }
    commands[cmd]?.().run()
  },

  openLink() {
    this.linkInput.value = this.editor.getAttributes("link").href || ""
    this.linkBar.hidden = false
    this.linkInput.focus()
    this.linkInput.select()
  },

  closeLink() {
    this.linkBar.hidden = true
    this.linkInput.value = ""
    this.linkInput.setCustomValidity("")
    this.focus()
  },

  // Tiptap focuses on the next animation frame; typing can come sooner.
  focus() {
    this.editor.view.focus()
  },

  applyLink() {
    let href = this.linkInput.value.trim()
    if (href && !/^[a-z]+:/i.test(href)) href = `https://${href}`

    if (href && !webAddress.test(href)) {
      this.linkInput.setCustomValidity("Use an http(s) address.")
      this.linkInput.reportValidity()
      return
    }
    this.linkInput.setCustomValidity("")
    this.linkBar.hidden = true
    this.linkInput.value = ""

    if (!href) {
      this.editor.chain().extendMarkRange("link").unsetLink().run()
    } else if (this.editor.state.selection.empty && !this.editor.isActive("link")) {
      // With nothing selected, the address is the link's text.
      this.editor
        .chain()
        .insertContent([{type: "text", text: href, marks: [{type: "link", attrs: {href}}]}, {type: "text", text: " "}])
        .run()
    } else {
      this.editor.chain().extendMarkRange("link").setLink({href}).run()
    }
    this.focus()
  },

  sync() {
    this.input.value = JSON.stringify(this.editor.getJSON())
    const count = this.editor.getText().split(/\s+/).filter(Boolean).length
    this.words.textContent = `${count.toLocaleString("en")} ${count === 1 ? "word" : "words"}`
  },

  // Shows which formats apply where the cursor is.
  refresh() {
    const editor = this.editor
    const active = {
      paragraph: editor.isActive("paragraph") && !editor.isActive("listItem") && !editor.isActive("table"),
      heading: editor.isActive("heading"),
      bold: editor.isActive("bold"),
      italic: editor.isActive("italic"),
      code: editor.isActive("code"),
      link: editor.isActive("link"),
      bulletList: editor.isActive("bulletList"),
      orderedList: editor.isActive("orderedList"),
      table: editor.isActive("table"),
    }
    for (const button of this.buttons) {
      const cmd = button.dataset.cmd
      button.toggleAttribute("data-active", !!active[cmd])
      button.setAttribute("aria-pressed", active[cmd] ? "true" : "false")
      if (cmd === "undo") button.disabled = !editor.can().undo()
      if (cmd === "redo") button.disabled = !editor.can().redo()
    }
    this.tableTools.hidden = !active.table
  },
}

export default GuideEditor
