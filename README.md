![hover-nvim](assets/icons/hover-nvim/png/hover-nvim-128.png)

> **Beta stage — active development.** This repository is past its first shape and in
> active use, but the surface is not frozen: breaking changes are still possible. Pin a
> commit or tag if you depend on it.

# hover.nvim

```
██╗  ██╗ ██████╗ ██╗   ██╗███████╗██████╗
██║  ██║██╔═══██╗██║   ██║██╔════╝██╔══██╗
███████║██║   ██║██║   ██║█████╗  ██████╔╝
██╔══██║██║   ██║╚██╗ ██╔╝██╔══╝  ██╔══██╗
██║  ██║╚██████╔╝ ╚████╔╝ ███████╗██║  ██║
╚═╝  ╚═╝ ╚═════╝   ╚═══╝  ╚══════╝╚═╝  ╚═╝
                                       .nvim
```

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Neovim](https://img.shields.io/badge/Neovim-0.11%2B-57A143?logo=neovim&logoColor=white)](https://neovim.io)
[![Lua](https://img.shields.io/badge/Lua-5.1%2FLuaJIT-2C2D72?logo=lua&logoColor=white)](https://www.lua.org)
![Status](https://img.shields.io/badge/status-beta-orange)
![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20macOS%20%7C%20Windows-lightgrey)
[![CI](https://github.com/WKDSteve/hover.nvim/actions/workflows/ci.yml/badge.svg)](https://github.com/WKDSteve/hover.nvim/actions/workflows/ci.yml)
[![wkd](https://img.shields.io/badge/wkd-family-c6ff3d)](https://wkdsteve.github.io/wkd/p/hover/)

> Part of the [wkd](https://wkdsteve.github.io/wkd/) family — see this plugin's [page](https://wkdsteve.github.io/wkd/p/hover/) on the site.

Rest the cursor on something that points at a file — a markdown link, or a path
written as plain text — and a small float shows what it points at. By default only
pictures, PDF pages and commit ids open by themselves; every other target answers
to `:Hover show` (see [what opens by itself](docs/configuration.md#what-opens-by-itself)).

---

> **Do not install this alongside [lewis6991/hover.nvim](https://github.com/lewis6991/hover.nvim).**
> The repository names do not collide; the Lua module root does, and the loser is simply
> not there — nothing is reported and nothing fails. See
> [docs/NAME-COLLISION.md](docs/NAME-COLLISION.md).
>
> **[markdown.nvim](https://github.com/WKDSteve/markdown.nvim)** — the single biggest
> upgrade this plugin can receive. Without it a hover starts on bare paths and on the
> plain markdown links of a markdown buffer (`[text](target)`, `[text][ref]`, on the text
> as on the target); with it also an `<img src>`, and `file.md#heading` opening on *that
> section*.
>
> **[images.nvim](https://github.com/WKDSteve/images.nvim)** — turns "1920×1080, 340 KB"
> into the actual picture, and is what makes a rasterized PDF page visible at all.
>
> **[pdfport.nvim](https://github.com/WKDSteve/pdfport.nvim)** — page 1 of a PDF as an
> image, every further page scrollable, and `.docx`/`.xlsx`/`.pptx` too once
> `:Hover office on`.
>
> **[media.nvim](https://github.com/WKDSteve/media.nvim)** — a `.mp4` shown as a frame
> out of itself rather than as a size in bytes, and `<CR>` plays it, video and sound, in a
> real mpv window or whatever this machine already opens a video with.
>
> **[gopath.nvim](https://github.com/WKDSteve/gopath.nvim)** — the same reference,
> followed rather than previewed. hover calls its `resolve_at_cursor()` through a `pcall`,
> so neither depends on the other.
>
> All of the above are soft: [docs/integrations.md](docs/integrations.md) is who reaches
> whom, and what degrades when each one is absent.
> [lib.nvim](https://github.com/WKDSteve/lib.nvim) is the one **hard** dependency.

> **tasks.nvim** (optional): on a task id (`<area>/<slug>`) or a group symbol (`[[group/<name>]]`) the hover shows
> title, status and file of every place it names, the same ones a jump goes to. It is a position preview, so it opens on
> `:Hover show`, or by itself once `position` is in `auto_hover`. Without tasks.nvim nothing is added; it is
> not a dependency in the plugin spec.

---

## Documentation

Start at [docs/README.md](docs/README.md) — what's where, and which question
each page answers.

### The Basics

- [Requirements](docs/installation.md#requirements) — Neovim version, required plugins and CLI tools.
- [Installation](docs/installation.md) — plugin managers and load-trigger variants.
- [Quickstart](docs/quickstart.md) — the first thing to run after installing.

### Configuration

- [What you get with the defaults](docs/what-you-get.md) — the six routes that carry most of the daily use.
- [All options](docs/configuration.md) — every `setup()` option and its default.
- [Commands](docs/commands.md) / [Bindings cheatsheet](docs/BINDINGS.md)
- [Glossary](docs/GLOSSARY.md) — the words this repository uses.

### The Rest

- [What it does and what not](docs/scope.md) — the reference table, at a glance.
- [Why it does it that way](docs/FEATURES/README.md) — one page per decision, with the measurement behind each.
- [Health check](docs/health.md) — what `:checkhealth hover` reports, section by section.
- [Contributing](docs/CONTRIBUTING.md)
- [Feedback](https://github.com/WKDSteve/hover.nvim/issues)

`:help hover` is the same reference inside the editor.

---

## License

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

hover.nvim is released under the [MIT License](https://opensource.org/licenses/MIT).

<!-- connections:begin (written by the app-icons tool of the workshop; change integrations.json there, not this block) -->
## Connections

![hover.nvim: what it uses and what uses it](assets/graphs/hover.nvim.png)

**Uses**

- [filetree.nvim](https://github.com/WKDSteve/filetree.nvim): With filetree.nvim loaded, the directory preview of hover.nvim embeds its tree (`filetree.native.embed`) instead of a plain listing. ([picture](assets/graphs/pair/hover.nvim--filetree.nvim.png))
- [gopath.nvim](https://github.com/WKDSteve/gopath.nvim): hover.nvim resolves a bare path through gopath.nvim (`gopath.resolve`) to find the file and the line it names. ([picture](assets/graphs/pair/hover.nvim--gopath.nvim.png))
- [images.nvim](https://github.com/WKDSteve/images.nvim): The media preview of hover.nvim reads sizes and settings from images.nvim (`images.info`, `images.config`) to draw a picture in the float. ([picture](assets/graphs/pair/hover.nvim--images.nvim.png))
- [media.nvim](https://github.com/WKDSteve/media.nvim): hover.nvim asks media.nvim whether a target is a media file (`media.is_media`) and takes its player for audio and video. ([picture](assets/graphs/pair/hover.nvim--media.nvim.png))
- [open.nvim](https://github.com/WKDSteve/open.nvim): hover.nvim opens the target it is showing with open.nvim (`open.open`), so a media file goes to its registered player and not to the file manager. ([picture](assets/graphs/pair/hover.nvim--open.nvim.png))
- [pdfport.nvim](https://github.com/WKDSteve/pdfport.nvim): hover.nvim can show a page of a PDF in its float, rendered by pdfport.nvim (`render_page`). ([picture](assets/graphs/pair/hover.nvim--pdfport.nvim.png))
- [ui.nvim](https://github.com/WKDSteve/ui.nvim): The `?` panel with the keys of the status board of hover.nvim is a viewer of the kit of ui.nvim (`ui.kit.viewer`). ([picture](assets/graphs/pair/hover.nvim--ui.nvim.png))
- [lib.nvim](https://github.com/WKDSteve/lib.nvim): the shared base of the plugins.

**Used by**

- [docmap.nvim](https://github.com/WKDSteve/docmap.nvim): docmap.nvim registers a preview with hover.nvim (`hover.registry`). ([picture](assets/graphs/pair/docmap.nvim--hover.nvim.png))
- [insights.nvim](https://github.com/WKDSteve/insights.nvim): insights.nvim registers a preview with hover.nvim (`hover.registry`) when it is installed. ([picture](assets/graphs/pair/insights.nvim--hover.nvim.png))
- [language.nvim](https://github.com/WKDSteve/language.nvim): language.nvim registers a preview with hover.nvim (`hover.registry`) when it is installed. ([picture](assets/graphs/pair/language.nvim--hover.nvim.png))
- [lsp.nvim](https://github.com/WKDSteve/lsp.nvim): The signature help of lsp.nvim uses the float of hover.nvim (`hover.float`) when it is installed. ([picture](assets/graphs/pair/lsp.nvim--hover.nvim.png))
- [markdown.nvim](https://github.com/WKDSteve/markdown.nvim): The hover of markdown.nvim classifies a link target and builds its preview with hover.nvim (`hover.classify`, `hover.preview.text`). ([picture](assets/graphs/pair/markdown.nvim--hover.nvim.png))
- [reposcope.nvim](https://github.com/WKDSteve/reposcope.nvim): reposcope.nvim registers its README preview as a source of hover.nvim and asks it to show the float (`hover.show`) once the README has been fetched. ([picture](assets/graphs/pair/reposcope.nvim--hover.nvim.png))
- [sandbox.nvim](https://github.com/WKDSteve/sandbox.nvim): sandbox.nvim registers an image preview with hover.nvim; `:Hover show` asks for it. ([picture](assets/graphs/pair/sandbox.nvim--hover.nvim.png))
- [spotlight.nvim](https://github.com/WKDSteve/spotlight.nvim): spotlight.nvim registers a preview with hover.nvim (`hover.registry`). ([picture](assets/graphs/pair/spotlight.nvim--hover.nvim.png))
- [testing.nvim](https://github.com/WKDSteve/testing.nvim): testing.nvim registers its previews with hover.nvim (`hover.registry`). ([picture](assets/graphs/pair/testing.nvim--hover.nvim.png))
- [ui.nvim](https://github.com/WKDSteve/ui.nvim): The url slot of ui.nvim previews a link with hover.nvim when it is installed. ([picture](assets/graphs/pair/ui.nvim--hover.nvim.png))
<!-- connections:end -->
