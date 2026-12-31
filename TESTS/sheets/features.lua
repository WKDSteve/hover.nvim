-- TESTS/sheets/features.lua -- the functionalities of hover.nvim as its reader meets them; `testing sheets report`
-- says which ones have a feature sheet (`feature = "<id>"`) and in which state, and K16 warns about a sheet that names
-- an id not listed here. Data: read with an empty environment like a sheet (testing.nvim docs/SHEETS.md).
-- The why of each one is in docs/FEATURES/; the list follows docs/FEATURES/README.md.
return {
  {
    id = "hover.http-preview",
    title = "A hover over an http(s) link shows the status, the title and the description of the page",
    surface = { "command:Hover show", "config:links.web", "config:links.fetch" },
    docs = "docs/configuration.md",
  },
  {
    id = "hover.copy",
    title = "Y or :Hover copy puts what the hover shows into the register and the clipboard",
    surface = { "command:Hover copy", "binding:Y" },
    docs = "docs/FEATURES/COPY.md",
  },
  -- No feature sheet: hover.ocr and hover.ocr-fake need images.nvim, and a feature sheet that skips is red on CI.
  {
    id = "hover.ocr",
    title = "gO or :Hover ocr reads the text out of the picture the hover shows, through images.nvim's OCR",
    surface = { "command:Hover ocr", "binding:gO", "config:ocr_keys.ocr" },
    perf = "skip:the OCR is tesseract through images.nvim, not hover; images.nvim's sheets measure it where tesseract is",
    docs = "docs/commands.md",
  },
  -- No sheet: missing_notify_spec and the specs of the preview rules cover what opens by itself.
  {
    id = "hover.quiet",
    title = "Little is on by default: a hover opens only where it has something to say",
    perf = "skip:starts no process: whether a hover opens is decided in the editor (its specs test it)",
    docs = "docs/FEATURES/QUIET.md",
  },
  -- No sheet: bare_path_spec covers it.
  {
    id = "hover.bare-paths",
    title = "A path without link syntax around it previews the file it names",
    perf = "skip:starts no process: a text file is read, not run (PDF, office and video have their own previews)",
    docs = "docs/FEATURES/BARE-PATHS.md",
  },
  {
    id = "hover.directory",
    title = "A hover on a directory lists it as a mini filetree; with filetree.nvim's own tree a folder opens in place",
    surface = { "config:dir_keys.expand", "config:dir_keys.click", "config:nav_keys" },
    docs = "docs/FEATURES/DIRECTORY.md",
  },
  {
    id = "hover.focus",
    title = ":Hover focus enters a text hover, so the mouse selects and scrolls in it and q / <Esc> leave",
    surface = { "command:Hover focus" },
    docs = "docs/commands.md",
  },
  {
    id = "hover.middle-click",
    title = "A middle click on the float pastes nothing into the buffer behind it",
    surface = { "binding:<MiddleMouse>" },
    perf = "skip:starts no process: a click is looked at in the editor",
    docs = "docs/BINDINGS.md",
  },
  {
    id = "hover.mouse-trigger",
    title = "Resting the mouse pointer on a target shows it, without moving the text cursor",
    surface = { "config:trigger" },
    perf = "skip:starts no process of its own: what opens is the hover of the target's type",
    docs = "docs/configuration.md",
  },
  {
    id = "hover.git-object",
    title = ":Hover show on a commit id in prose shows what git show --stat says about it",
    surface = { "command:Hover show" },
    docs = "docs/commands.md",
  },
  {
    id = "hover.commit-rest",
    title = "Resting on a commit id shows the commit; gF fetches a missing one from its remote, gf opens it",
    surface = { "command:Hover commits", "config:git.auto", "config:git_keys.fetch" },
    docs = "docs/FEATURES/COMMITS.md",
  },
  {
    id = "hover.contributions",
    title = "Another plugin or the config adds a preview of its own",
    docs = "docs/FEATURES/CONTRIBUTIONS.md",
  },
  {
    id = "hover.resize",
    title = "+ and - (and the wheel) make the hover bigger and smaller",
    docs = "docs/FEATURES/RESIZE.md",
  },
  {
    id = "hover.web-pdf",
    title = "A link that answers with a PDF shows its first page",
    docs = "docs/FEATURES/WEBPDF.md",
  },
  {
    id = "hover.shot",
    title = "A hovered link shows a picture of the page",
    docs = "docs/FEATURES/SHOT.md",
  },
  {
    id = "hover.board",
    title = ":Hover dashboard shows the mode and every switch with its command, and changes them",
    surface = { "command:Hover dashboard" },
    perf = "skip:starts no process: a float of text",
    docs = "docs/commands.md",
  },
  -- No sheet: pins_spec covers it.
  {
    id = "hover.pins",
    title = "A link pinned to a file of your own shows that file",
    perf = "skip:starts no process: the pinned file is read",
    docs = "docs/FEATURES/PINS.md",
  },
  -- No sheet: linkcache_spec covers it.
  {
    id = "hover.link-cache",
    title = "A fetched page of the links you name is kept across sessions",
    perf = "skip:the fetch it keeps is the one of hover.http-preview and hover.auth; the cache reads and writes files",
    docs = "docs/FEATURES/LINKCACHE.md",
  },
  {
    id = "hover.auth",
    title = "A link to a host you named is fetched with its credential, and no other one",
    docs = "docs/FEATURES/AUTH.md",
  },
  {
    id = "hover.zen",
    title = "Zen shows the hover on the whole editor, with the screen as its budget",
    perf = "skip:starts no process: a bigger float (hover.bindings-float runs :Hover zen)",
    docs = "docs/FEATURES/ZEN.md",
  },
  {
    id = "hover.zoom",
    title = "A picture or a page in the hover zooms (not resize: the content, not the window)",
    perf = "skip:the crops are ImageMagick through images.nvim, not hover; hover.bindings-zoom and hover.copy-zoom-crop measure them where images.nvim and magick are (no feature sheet: their requires-skip would be red on CI)",
    docs = "docs/FEATURES/ZOOM.md",
  },
  -- No feature sheet: needs media.nvim and ffmpeg; hover.video-enter covers <CR> where they are.
  {
    id = "hover.video",
    title = "A video file under the cursor shows a still from it, and the paging keys step through it",
    perf = "manual:needs media.nvim, ffmpeg and an image provider, and <CR> opens a player window (mpv, vlc, the system player); the hand run measures the monitor query and the window alignment too",
    docs = "docs/FEATURES/VIDEO.md",
  },
}
