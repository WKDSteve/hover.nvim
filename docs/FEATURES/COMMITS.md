# Commit ids

Rest the cursor on `a1b2c3d` and the float says what that commit did: subject
and message, author, date, and the files it touched. `repo@a1b2c3d` does the
same for another repository. For the switch and the keys see
[commands.md](../commands.md#the-fourteen-switches) and
[configuration.md](../configuration.md); this page is why it behaves as it does.

| Where | What happens |
| --- | --- |
| a commit id, cursor at rest | the commit, if there is one; otherwise nothing |
| `repo@id`, cursor at rest | the commit, or a sentence that it is not in that repository |
| `:Hover show` | always an answer, a hex word that is no commit included |
| `gf` in the float | the whole commit with its patch, in a split |
| `gf`, commit missing here | its web page |
| `gF`, commit missing here | fetch it from `origin`, then show it |
| `Y`, `:Hover copy`, commit missing here | its web address alone; without one, the float's text |

## Which repository

A bare id belongs to the repository of the **file it is written in**, not to
Neovim's working directory. A buffer without a file uses the working directory.
`repo@id` is looked up as a folder `repo` in `$REPOS_DIR` (and
`$REPOS_DIR/repos`). `repo` is a name and never a path, so nothing outside those
folders is reached.

## When `gf` opens nothing

The patch is read without blocking the editor, and a split takes the focus. So
hover.nvim looks at where you are when git has answered: with the window of the
hover closed, another window current or another buffer in it, nothing opens and
a message says so. Ask again from where you want it. With gopath.nvim this holds
up to the hand-over; from there on the view is gopath.nvim's.

## Why it may open by itself

A git start was once measured at 41 ms, and that kept this class on `:Hover show`
for a long time. What the trigger has to know is only whether the word is a
commit at all, and that needs no start: one `git cat-file --batch-check` per
repository stays running and is asked over a pipe.

| Linux, median | editor blocked | answer after |
| --- | --- | --- |
| `git cat-file -e`, one start per question | 1.1 ms (3.4 under load) | 3.4 ms (9.9) |
| the running process, its start | 1.1 ms (9.0), once | |
| the running process, a question | 0.01 ms | 0.1 ms |

- Only a word that **is** a commit costs a start, for `git show`. The result is
  kept by repository and id, since a commit does not change; the second visit
  asks git nothing. "No such commit" is kept for 30 seconds.
- The editor never waits for an answer, and an answer that arrives after the
  cursor has left opens nothing.
- The process ends after 30 seconds without a question, there are at most four,
  and they end with Neovim, also when it is killed: git reads the end of its
  input.

| Windows 11, median | editor blocked | answer after |
| --- | --- | --- |
| `git cat-file -e`, one start per question | 3.3 ms | 50 ms |
| the running process, its start | 4.1 to 4.7 ms, once | 52 to 55 ms |
| the running process, a question | 0.01 ms | 0.2 ms |

Measured with git 2.52 and Neovim 0.12.6 on a repository on a local NTFS drive,
two runs. The start costs the editor less than a frame, once per repository and
pause, not once per word.

## What counts as an id

7 to 40 hex digits with at least one digit and one letter, standing alone.
`deadbeef`, `facade`, plain numbers, `12e10`, `#a1b2c3d4`, the parts of a UUID, of a
URL, a path or a file name, and longer hashes are never looked up by the
trigger. A file with that name wins over the commit. What is left and turns out
to be no commit
opens nothing, and the place is handed on to whatever else answers for it.
`:Hover show` is less strict, because somebody asked.

## The network

Nothing here talks to a server until `gF` is pressed. It fetches from the remote
named `origin`, as the repository has it, without tags, submodules or hooks. The
web page of a missing commit is only written into the float. A fetch that
still runs when Neovim quits is ended.

## What a repository may not do

A repository can name programs in its own configuration, for diffs, for
signatures, for ssh. The hover runs `git show` with them switched off. Where a
fetch would need one, or would write a file the repository names
(`http.saveCookies`), it is not offered, and the float names the setting; use
your own terminal for that repository. Messages are shown as plain text,
without control characters.
