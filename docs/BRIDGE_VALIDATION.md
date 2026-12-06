# Codex integration validation

**Automatic submission to the selected IDE chat — `BLOCKED`**

The test host is rootless Podman Desktop on Windows with a Fedora 44 x86-64 container. Code-server 4.143.1 runs VS Code 1.143.1 with a Linux workspace extension host and browser UI. The container runs as `tasktracker` (UID 1001). It has Git 2.56.0, Node.js 22.23.1, and Codex CLI 0.164.0. The test image pins official IDE extension `openai.chatgpt` 26.908.40401, which bundles Codex 0.154.0-alpha.6.2. The CLI and bundled binary both discovered `list_pending_comments` and `record_comment_reply` over stdio MCP SDK 1.32.2. The auto-updated extension 26.1021.22027 also discovered the tools, but its webview repeatedly timed out in the authenticated browser tests.

- `chatgpt.addToThread` and `chatgpt.addFileToThread` attach editor context. `chatgpt.newChat` and `chatgpt.newCodexPanel` create a new destination. [Codex IDE commands](https://learn.chatgpt.com/docs/developer-commands?surface=ide)
- The installed TODO CodeLens command takes `{ fileName, cwd, line, comment }`. Its handler creates a conversation for the TODO and navigates to it. It has no selected-conversation argument or addressed-submit acknowledgement.
- The installed manifest exposes a development-only CLI binary override. No public configuration in that manifest exposes the IDE-owned app-server transport or the selected conversation.
- The browser's workspace-host probe activated `openai.chatgpt` 26.1021.22027, observed no public exports, and enumerated its registered commands. The additional registered commands controlled sidebar visibility and focus.

**Authenticated, user-submitted roundtrips — passed in both clients**

- In the browser's integrated terminal, ran a real `codex exec` turn, then used `codex exec resume` with its thread ID and the copied review follow-up. The test launcher used workspace-write permissions for the disposable clone and a separate process session to capture JSON events. The interactive TUI reached its folder-trust prompt, where the browser automation stalled. The completed terminal roundtrip covers `exec` and `resume`.
- In the official 26.908.40401 Codex sidebar, submitted the initial prompt and the copied review follow-up through the same composer and observed both turns in the same chat.
- Each client edited its own clone, processed two comments written in the native Source Control diff, applied `Hi` → `Welcome` and `?` → `!`, and produced two short chat summaries and two matching MCP replies. Each clone retained only the expected unstaged change to `greeting.js`.
- Codex CLI 0.164.0 discovered the installed `$handle-comments` shortcut in an already-running app-server process. The IDE's bundled binary also listed it. A signed-in CLI turn submitted as `$handle-comments` applied a seeded comment in a disposable clone and saved its summary. The 0.1.1 test image installed the shortcut and registered MCP on first boot.
- The 0.1.2 browser test opened a parent folder containing two sibling Git repositories. Both appeared in Source Control and accepted native comments. A signed-in `$handle-comments` turn started from the first repo in the integrated terminal, changed its file, and saved its reply. The second repo's file and comment stayed intact.
- The browser test resolved one comment with the checkmark, resolved only answered comments in bulk, and preserved the Codex reply after reload. Clean Review canceled without changes and then cleared only the selected worktree when confirmed. The CLI resolved one answered comment via `$mark-resolved-review` and cleared two comments via `$clean-review` after one interactive approval. Non-interactive cleanup was rejected by Codex's approval policy.
- The 0.1.3 browser tests used three comments in the same file and a separate sibling repo. The first fix inserted a line and changed the second comment's target. The integrated terminal refreshed the later comments, reported the changed target at line 4 and the moved target at line 5, and verified that the first fix had already satisfied the second comment. The official sidebar completed the same scenario using the copied follow-up. Both runs saved three individual replies, which appeared after reloading, and preserved the sibling repo's file and review record.

The working handoff is a user-submitted follow-up in an existing CLI or IDE chat. `Local Review: Inspect Codex Integration` shows the installed version and registered commands without making a provider submission. [Required Codex API](REQUIRED_CODEX_API.md)

## Branch and thread isolation audit

Tested Local Review 0.1.3 in a disposable code-server 4.143.1 instance with VS Code 1.143.1, Chrome 153.0.8010.36, Git 2.56.0, Node.js 22.23.1, Codex CLI 0.164.0, and the installed Codex extension 26.908.40401. The browser used the native diff and the test client called the packaged MCP server over stdio. The audit used a fixture reply without signing in to Codex or running a model turn.

- **Source Control → Changes → ⋯ → Local Review: Copy Codex Follow-up** copied a prompt for the selected worktree. Submit it manually in the existing Codex chat. The same action is available from the Command Palette.
- A comment added on `main` remained visible and pending after switching to `feature` in the same directory. MCP read the working file from `feature`. A reply, bulk resolve, and cleanup on `feature` acted on that same comment.
- A linked Git worktree had an empty pending list, rejected a reply to the first worktree's comment ID, and removed zero records on cleanup. A symlink alias to the original checkout shared its review records. A replacement Git repository at the same absolute path inherited pending records.
- The fixture reply appeared in the native thread and changed its label to **Addressed**. The thread had no visible reply editor and was absent from the next pending list.

Local Review 0.2.0 passed the browser and packaged MCP checks in the same code-server environment. The clipboard button copied the worktree and branch scope. With several repositories open, the action in the repository's overflow menu copied that repository's scope. Switching to `feature` hid the saved `main` thread, closed the unsaved native draft, and produced an empty pending list. The old copied scope was rejected, including for cleanup. Switching back to `main` restored the saved thread. A linked worktree rejected the foreign ID and had no records to clean. Automated tests also covered reftable and detached HEAD, replacement checkouts at the same path, nested Git ownership, explicit import of older comments, and competing follow-up and bulk resolve operations.

A signed-in Codex CLI 0.164.0 test submitted two copied prompts via `codex exec resume` to the same conversation. Codex read pending feedback and refreshed context before each edit. It changed the fixture label to `reviewed`, then to `REVIEWED` in response to **Add Review Follow-up**. Both summaries appeared in the same native VS Code thread and the pending list emptied after each answer. The 0.2.0 authenticated check used the CLI. The older sidebar results above cover manual paste and submit.

## Comment keyboard shortcut

Tested the Local Review 0.2.0 VSIX in code-server 4.118.0 with VS Code 1.118.0, Chrome 153.0.8010.36, Git 2.55.0, and Node.js 22.17.0. Ctrl+Enter saved a new comment and a follow-up in the native Source Control diff on Linux and with the browser reporting macOS. Cmd+Enter also saved a comment in the macOS browser simulation. The follow-up was enabled by a fixture reply. This check used disposable repositories and no signed-in Codex session.

In the same Linux browser setup, the pending comment editor opened with the original text. Cancel discarded the draft, and Ctrl+Enter saved a new edit under the same comment ID and anchor. The first fixture reply removed the edit action and enabled a follow-up. The follow-up was editable while pending, and a second fixture reply enabled another follow-up in the same thread. The stdio MCP tests cover refreshed feedback, rejection of stale replies, and an edit racing with a reply.

Using the same client versions and disposable repositories, replacing the reviewed text removed the inline thread and its gutter marker. The same happened when matching text remained at the old line with unrelated surroundings. The thread stayed in **Comments** under the file name marked **Outdated**, including before opening a changed file. Opening it showed the saved excerpt in a read-only editor and accepted a follow-up against the original working file. Restoring the excerpt and its context on a different line reattached the thread there. A restored pending thread that previously showed two reply prompts after its fixture answer showed one after the fix. This check used fixture replies.

## Project guidance and retrospective

Codex CLI 0.171.0 discovered all five packaged skills via the app server and found the packaged MCP registration in a disposable `CODEX_HOME`. The stdio tests with Node.js 22.17.0 and Git 2.55.0 verified the project guidance in the MCP initialization instructions, completed thread history, and worktree and branch isolation. A temporary clone of ai-plugins at `79d355f9d1a2b01c7987cb057068529ff4ba13b4` passed its Markdown lint. A signed-in model retrospective and publication to ai-plugins remain untested.

## Verification before replying

The stdio MCP suite passed all 17 tests on Node.js 22.17.0. In a thread with two answered comments and a pending third comment, `get_comment_context` returned both earlier feedback/reply pairs in order, including the reviewer's edited follow-up. The VSIX passed archive and contents verification. This run used disposable Git fixtures. Signed-in CLI and sidebar handling of the revised instructions remain untested.

## First-round review context

On Node.js 22.17.0 and Git 2.55.0, all 18 automated tests passed. The new test inspected the MCP initialization instructions over stdio, the generated clipboard prompt, and the bundled shortcut source. It checked that each requests a full diff and a chat explanation before comment handling, asks about unresolved intent, and reuses context on later rounds. The VSIX passed archive and contents verification. Signed-in CLI and sidebar behavior for this instruction change remains untested.

## One-command installer

On Fedora 44, code-server 4.141.0 (VS Code 1.141.0), Codex CLI 0.172.0, Node.js 22.23.1, and Git 2.56.1, the stdin installer downloaded the published 0.2.0 VSIX and checksum over HTTPS. A disposable code-server profile upgraded a checksum-verified 0.1.3 installation using a custom config file and extension and data directories containing spaces. The rerun kept the Codex config byte-for-byte and preserved an edited shortcut. Migration preserved an unrelated MCP entry, the approval policy, a per-server timeout, and the config file mode. A second Codex home verified fresh registration without an existing config. When a Codex CLI bug produced invalid TOML for a fixture's inline table, the installer stopped and preserved the original config exactly.

The editor listed `local-review.local-review@0.2.0` and `codex mcp get local-review` reported the enabled launcher. A stdio client launched the registered command, checked the MCP server version and `scope` schema, and called `list_pending_comments` in a disposable Git worktree. The Codex app server listed all three shortcuts from the published release. Automated fixtures also cover the desktop profile flags, code-server CLI selection, checksum rejection, Codex bootstrapping, and shortcut upgrades. The current checkout's VSIX passed archive and content verification with its five shortcuts.

These installer checks used no signed-in model turn or sidebar session. Desktop VS Code, Insiders, macOS, WSL, and VS Code Remote SSH and container windows were not exercised with live clients in this run.
