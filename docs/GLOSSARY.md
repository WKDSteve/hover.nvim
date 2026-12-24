# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in hover.nvim and where to read
more. How to use the command is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Links and pages](#links-and-pages)
- [Contributions](#contributions)
- [Neovim](#neovim)
- [Tools and libraries](#tools-and-libraries)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Hover** (float) | The small window that shows what the thing under the cursor points at. | [scope.md](scope.md) |
| **Target** | What the text under the cursor names, with a type: a file, directory, image, PDF, link, anchor, commit, a missing path and so on. | [scope.md](scope.md) |
| **Bare path** | A path written in prose, without link syntax. In source code it is looked for in comments and strings only, unless `paths code` is on. | [FEATURES/BARE-PATHS.md](FEATURES/BARE-PATHS.md) |
| **Mode** | `auto` (the trigger opens floats), `manual` (only when you ask) or `off`. | [FEATURES/QUIET.md](FEATURES/QUIET.md#three-modes-and-what-outranks-what) |
| **`auto_hover`** | The target types the automatic trigger opens a float for. By default images, PDFs and commits; the rest waits to be asked. | [configuration.md](configuration.md#what-opens-by-itself) |
| **Switch** | One of the on/off settings that can be changed at run time, such as `links web` or `office`. `:Hover dashboard` lists them all. | [commands.md](commands.md#the-fourteen-switches) |
| **Explicit request** | `:Hover show`: opens a hover here and now, past the volume switches. It does not switch on what costs something, such as fetching. | [FEATURES/QUIET.md](FEATURES/QUIET.md#three-modes-and-what-outranks-what) |
| **Gate** | One condition that can keep a float closed. `:Hover why` names the one that declined. | [commands.md](commands.md#asking-for-a-hover) |
| **Borrowed key** | A key that is remapped only while a float is on screen and restored afterwards. | [BINDINGS.md](BINDINGS.md) |
| **`:Hover pin`** | Keeping the float on screen while the cursor moves. Not the same as a pinned link (below). | [commands.md](commands.md#asking-for-a-hover) |
| **Zen** / **resize** / **zoom** | Zen: the float on almost the whole editor. Resize: a bigger or smaller float. Zoom: a closer view of part of a picture or PDF page in the same box. | [commands.md](commands.md#acting-on-the-float-on-screen) |

## Links and pages

| Term | Meaning here | More |
| --- | --- | --- |
| **Fetch** | Requesting a hovered `http(s)` link for its status, title and text. Off by default; without it only host, path and query are shown. | [commands.md](commands.md#the-fourteen-switches) |
| **Shot** | The page of a link rendered by a headless browser and drawn in the float. It runs the page, unlike a fetch; off by default. | [FEATURES/SHOT.md](FEATURES/SHOT.md) |
| **Pinned link** (`links.pins`) | A rule that shows a file of your own when a URL matches, for pages that cannot be rendered. No request is made. | [FEATURES/PINS.md](FEATURES/PINS.md) |
| **Link cache** | Fetched pages of the links you name, kept across sessions. | [FEATURES/LINKCACHE.md](FEATURES/LINKCACHE.md) |
| **Auth** | A credential sent only to hosts you named, never over plain http. | [FEATURES/AUTH.md](FEATURES/AUTH.md) |
| **Badge** | The short text shown instead of content that is not displayed, for example the format of a binary file. | [scope.md](scope.md) |

## Contributions

| Term | Meaning here | More |
| --- | --- | --- |
| **Contribution** | What another plugin or your config adds through `hover.registry`. | [FEATURES/CONTRIBUTIONS.md](FEATURES/CONTRIBUTIONS.md) |
| **Source, preview, position** | A source says what is under the cursor, a preview renders a target of one type, a position says something about the place itself. | [FEATURES/CONTRIBUTIONS.md](FEATURES/CONTRIBUTIONS.md#three-kinds-and-why-the-third-exists) |
| **`on_request`** | A contribution that is asked only on `:Hover show`, because its answer is expensive or sends something out. | [FEATURES/CONTRIBUTIONS.md](FEATURES/CONTRIBUTIONS.md#when-an-answer-is-expensive) |

## Neovim

| Term | Meaning here | More |
| --- | --- | --- |
| **`enable()` / `setup()`** | `setup()` only configures; `enable()` turns the hover on. | [installation.md](installation.md#1-enable-is-what-turns-it-on-not-setup) |
| **Health check** | `:checkhealth hover`: five sections, from lib.nvim to the external tools. | [health.md](health.md) |

## Tools and libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **markdown.nvim, images.nvim, pdfport.nvim, gopath.nvim** | Optional plugins that each upgrade what a float can show. | [integrations.md](integrations.md) |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **ui.nvim** | Optional here: its `ui.kit` draws the board of `:Hover dashboard` and its key panel; without it the board is a plain message. | [ui.nvim](https://github.com/WKDSteve/ui.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
