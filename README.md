# Local Review for VS Code

Leave inline comments on uncommitted Git changes in VS Code, then ask Codex to address them in your current terminal session or the official Codex sidebar. Codex reads the pending comments, makes the fixes, and writes a short summary for each comment. The summaries appear in the chat and on their matching VS Code comments.

## Why we built Local Review

When reviewing agent-generated changes, we kept moving between the diff in the chat and the diff in VS Code's Source Control. A diff shown inside a chat can show what changed while leaving out the editor actions we rely on, such as **Go to Definition**, **Go to Implementation**, and **Find All References**. We wanted to inspect the code with those tools and leave feedback on the exact line while we were there.

Local Review bridges VS Code's native Git review and your existing Codex conversation. Open the changed file in **Source Control**, use the usual editor navigation to understand the change, and leave an inline comment. Submit the review follow-up in Codex to send the pending feedback. Codex's replies appear in the same VS Code threads, where you can continue the review.

Local Review uses the built-in **Source Control** diff and **Comments** panel. It stores comments and replies per Git checkout and branch under `$CODEX_HOME/local-review` (default `~/.codex/local-review`). A detached HEAD gets its own review for that commit. Codex keeps the conversation history in your existing session.

## Install in VS Code

On macOS, Linux, or WSL, run this in the target editor's workspace terminal as the user who runs VS Code and Codex. For Remote SSH, a dev container, or code-server, run it on that workspace host. You need VS Code 1.96 or later (or an equivalent Insiders or code-server build), Git, Node.js 22 or later, `curl`, and `unzip`.

```sh
curl -fsSL https://raw.githubusercontent.com/SchSeba/comment-vs-extention/main/scripts/install.sh | sh
```

The URL becomes available when the installer lands on `main`. It uses the [latest published GitHub release](https://github.com/SchSeba/comment-vs-extention/releases/latest), so the installer itself needs no new release. It verifies the VSIX against the release's SHA-256 checksum, installs it into the selected editor, checks the installed MCP server over stdio, and registers it with Codex. Use a current Codex CLI. If it is missing and npm is available, the installer installs `@openai/codex` under `~/.local`.

The installer selects the remote VS Code CLI in a connected workspace terminal or the only supported CLI on `PATH`. If you have multiple editions or a custom desktop profile, choose the target explicitly.

```sh
curl -fsSL https://raw.githubusercontent.com/SchSeba/comment-vs-extention/main/scripts/install.sh |
  sh -s -- --editor code-insiders --profile 'My Profile'
```

For code-server, use `--editor code-server` and match the running instance's `--user-data-dir`, `--extensions-dir`, or `--config` when customized. VS Code desktop also accepts `--user-data-dir` and `--extensions-dir`. Set `CODEX_HOME` in the target terminal before running the command if your Codex session uses a custom location. Both the workspace extension and Codex need that same setting. You can use `--version X.Y.Z` to install a specific compatible published release from 0.2.0 onward.

Rerun the command to upgrade. It updates copies of the shipped shortcuts that it previously installed and that you haven't edited. It preserves existing user shortcuts of the same name and recognizes shortcuts already installed under `$CODEX_HOME/skills` by the test image. An unrelated or disabled MCP entry named `local-review` needs your review before setup can continue.

Sign in to Codex if prompted. For the sidebar, install and sign in to the official `openai.chatgpt` extension in the target editor. Run **Developer: Reload Window**, then start Codex in the worktree or resume your existing session to load the tools. Use `/mcp` and `/skills` to check the setup.

### Manual installation

Use these steps for a local build, a PR artifact, native Windows, or an editor that needs the Extensions UI. Install the Codex CLI and sign in on the workspace host.

Use the [latest released VSIX](https://github.com/SchSeba/comment-vs-extention/releases/latest/download/local-review.vsix), or download the VSIX from a successful [PR validation run](https://github.com/SchSeba/comment-vs-extention/actions/workflows/ci.yml) for a test build. GitHub requires sign-in to download workflow artifacts. You can also build the package from this checkout.

1. Use a supplied `local-review.vsix`, or build it from this project:

   ```sh
   npm ci
   npm test
   npm run package
   ```

2. In the target VS Code window, run **Extensions: Install from VSIX…** and choose the file. From a terminal with the matching VS Code CLI, you can also run `code --install-extension /absolute/path/to/local-review.vsix`. Use `code-insiders` or `code-server` for those editions. For code-server with custom directories, pass the running instance's `--extensions-dir` and `--user-data-dir` to the CLI.
3. Locate the installed extension folder with `code --locate-extension local-review.local-review` or the matching editor CLI. If the CLI lacks that option, find `local-review.local-review-<version>` in the target host's installed extensions and confirm it contains `mcp.cjs`.
4. From the target workspace host, register the tools. Substitute the absolute paths to Node and the newly installed extension's `mcp.cjs`. The same registration serves the Codex CLI and sidebar.

   ```sh
   codex mcp add local-review --env CODEX_HOME="/absolute/path/to/codex-home" -- "/absolute/path/to/node" "/absolute/path/to/mcp.cjs"
   codex mcp get local-review
   ```

   Use the Codex home for the target session (usually `~/.codex`). On Windows, quote paths containing spaces. If `local-review` is already registered, check that its command resolves to the newly installed extension, including any symlink such as `/opt/local-review-mcp.cjs`. Update the registration or symlink when it points to an older version. Both the VS Code workspace extension and Codex must use the same `CODEX_HOME`.
5. For the Codex shortcuts, copy the folders under the installed extension's `skills/` to `~/.agents/skills/` on the workspace host. When upgrading, update copies you installed from Local Review and preserve user-authored edits. The Podman test image seeds missing shortcuts at startup.
6. Run **Developer: Reload Window** in VS Code. Start Codex or use `codex resume` from the worktree and select your existing session. After upgrading, resume the session to load the updated MCP server. Use `/mcp` in Codex to check for `local-review`.

## Review and fix changes

1. Open a trusted Git worktree in VS Code and ask Codex to make a change.
2. Open **Source Control** on the left and select a changed file. Click the **+** beside a line on the working side of the diff, write your feedback, and choose **Add Review Comment**. Repeat for each fix you want.
3. In **Source Control**, look for the clipboard icon in the toolbar next to **Changes**. With several repositories open, use **⋯ → Local Review: Copy Codex Follow-up** on the target repository's row. The action is also in the Command Palette. Paste and submit the copied prompt in your current Codex chat, or submit `$handle-comments` from the target checkout.
4. On the first round, Codex posts its understanding of the whole change in chat before handling feedback. It explains the goal, reason, approach, behavior flow and test coverage. If a decision affects the fix, Codex asks you about it. Later rounds refresh this context as the change evolves.
5. Check the fixes in Source Control and the replies in **Comments**. After each Codex reply, write below it and click **Add Review Follow-up** to continue the same thread. Submit the next review round the same way. Blocked feedback stays pending.

To edit a pending comment or follow-up, hover over it, click **Edit Review Comment**, then choose **Save Review Edit**. You can edit until Codex replies or you resolve the thread. While composing or editing feedback, press **Ctrl+Enter** to submit it. **Cmd+Enter** also works on macOS.

When the reviewed lines change or their location is uncertain, the thread moves out of the live diff and is marked **Outdated** in **Comments**. Open it there to see the saved excerpt and continue the thread. A confidently matched selection appears on its current line.

Switching branches changes which threads appear and which pending comments Codex can read. Switching back restores that branch's saved review. Submit draft comments before switching, since switching closes unsaved drafts. Named reviews follow the local branch name, including if you delete and later reuse that name. A copied prompt is tied to the checkout and branch where you copied it. If you are upgrading from 0.1.x, run **Local Review: Import Older Comments** and confirm which branch should receive the older records. Those records were saved without branch information.

### Review one repo inside a parent folder

You can open a folder such as `src` in VS Code and review any of the Git repositories listed in **Source Control**. A comment belongs to the Git checkout and branch of the file you clicked. Start Codex in that repository, then submit `$handle-comments`.

```sh
cd /path/to/src/project
codex
```

For bulk actions in VS Code, open a file from the target worktree first. When no active file identifies the worktree and several repositories are open, Local Review asks you to choose one.

### Resolve or clear comments

- Use the checkmark on an individual comment to mark it **Resolved**. It stays in Comments with its original feedback and any Codex reply. Use the trash button to remove it.
- Run **Local Review: Mark Resolved Review** from the Command Palette, or type `$mark-resolved-review` in Codex. This resolves fully answered threads on the current branch. Threads with pending follow-ups stay open.
- Run **Local Review: Clean Review** from the Command Palette and confirm the checkout and branch, or type `$clean-review` in Codex and approve the tool call when prompted. This clears that review's comments and replies.

### Ask a running Codex CLI session

In your running Codex CLI session in the worktree, type **`$handle-comments`** and press Enter. You can also select **handle-comments** from `/skills`. If the shortcut is missing, install it as described above or paste the copied follow-up. This plain-language request works when the MCP tools are available:

> Before fetching feedback for the first time in this chat, read the worktree README, applicable AGENTS.md files and the matching project's `CODING.md`, `REVIEWING.md`, and `VALIDATION.md` in `projects/` of SchSeba/ai-plugins. Inspect the whole change under review, including the requested base and head for a committed comparison, staged and unstaged patches, and relevant untracked files. Trace callers and tests. Write your understanding of the goal, reason, approach, and behavior flow in chat. Ask about unresolved intent before taking action that depends on it. Reuse and refresh this account on later rounds. Then use `list_pending_comments` with the absolute worktree root. Pass that worktree and the returned scope to every subsequent call. Read each comment's thread history with `get_comment_context` and the `AGENTS.md` files for the affected paths. Investigate questions against the current code. For requested changes, plan the fix and its edge cases, refresh context before editing, implement the change, and run focused tests and required repository checks. Recheck every target against the final diff. Use `record_comment_reply` with the ID and revision when present, and cite the finding or fix and observed results. Refresh changed feedback before replying. Recap each reply and leave blocked comments pending.

If `/mcp` is missing `local-review`, run `codex mcp get local-review` in a separate terminal on the same host. Once the server is configured, let the current turn finish and reopen the same conversation with `codex resume`.

New comments save the selected excerpt and up to three numbered lines on either side, plus the language and whether the editor buffer had unsaved changes. That is what the reviewer saw. Before addressing each comment, Codex refreshes its location against the saved working file. It can find moved text and use matching nearby lines to identify an edited region. When the location is uncertain, it uses the original feedback and current code to verify the target or leaves the comment pending. A fix that also satisfies a later comment can receive a separate reply for that comment. Older comments retain their original excerpts.

The Comments panel keeps feedback available after a referenced line changes. See `docs/BRIDGE_VALIDATION.md` in the project for tested clients and the user-submitted follow-up flow.

### Project guidance and review learnings

The copied prompt, `$handle-comments`, and the MCP server instructions ask Codex to check the worktree's instructions and load the project's `CODING.md`, `REVIEWING.md`, and `VALIDATION.md` from `projects/<project>/` before fetching feedback. Codex receives the copied prompt as your follow-up in the existing chat. [ai-plugins](https://github.com/SchSeba/ai-plugins)

- Run `$learn-from-comments` from the reviewed checkout to apply the ai-plugins retrospective to completed local threads, including resolved threads. [Retrospective skill](https://github.com/SchSeba/ai-plugins/blob/main/skills/retrospective/SKILL.md)
- Run `$publish-review-learnings` after the review to clone ai-plugins into a temporary directory, validate supported updates to its project guidance, and open a PR when there is a new lesson suitable for publication.

Run these before **Clean Review**, which removes the saved evidence. The publishing workflow needs GitHub access to push a branch and open a PR in ai-plugins.

## Local testing with Podman

The test image builds on Task Tracker's code-server image. It installs Local Review, registers its MCP server, installs the shortcuts in the persistent Codex volume, and pins the browser-tested official Codex extension. The password-free test IDE is bound to localhost.

```sh
podman build --pull=missing -f Dockerfile.codeserver -t localhost/local-review-codeserver:dev .
podman run -d --name local-review-codeserver \
  -p 127.0.0.1:18765:10000 \
  -v local-review-codex:/home/tasktracker/.codex \
  -v local-review-ide:/home/tasktracker/.local/share/code-server \
  -v local-review-workspace:/home/tasktracker/workspace \
  localhost/local-review-codeserver:dev
```

Open [the local test IDE](http://localhost:18765/). If you haven't signed in in this container, run `codex login --device-auth` in its integrated terminal and complete the browser sign-in. Reload the editor. To test a rebuilt image, recreate the container with the same named volumes to keep the login, comments, IDE settings, and worktrees. Copy the image's packaged VSIX with `podman cp local-review-codeserver:/opt/local-review.vsix ./local-review.vsix`.

### Validation

- Run `npm ci`, `npm test`, and `npm run package` locally. The automated tests exercise stdio MCP, worktree isolation, concurrent replies, resolution, and cleanup.
- For the signed-in browser test, open two separate disposable Git clones, one for the integrated terminal and one for the sidebar. The existing test container has a cloneable fixture at `$HOME/workspace/review-fixture`. Ask each client to set the greeting and punctuation in `greeting.js` to `Hi` and `?`. For a fresh container, you can use any disposable repo with a tracked file and two short lines.
- After the initial edit finishes, open the diff in **Source Control**. Add feedback to change `Hi` to `Welcome` and `?` to `!`. Copy the follow-up and submit it in the same conversation. Verify both fixes, two distinct chat summaries, and the matching replies in **Comments** after reloading.
- For same-file overlap, add one comment that inserts a line above two other comments and edits one of their targets. Verify that Codex refreshes both later comments, recognizes the fix already made, and applies the remaining fix at its new location.
- The recorded terminal roundtrip used `codex exec` and `codex exec resume` with workspace-write permission in a disposable clone. An interactive `codex` session can show its own folder-trust prompt. The browser automation stopped there. See `docs/BRIDGE_VALIDATION.md` for tested versions and results.

## Install with a Codex agent

Point a Codex CLI session at this checkout or give it the path to this README and send:

> Follow the agent installation steps in this README. Install Local Review into the VS Code window I already have running, configure its MCP server and Codex shortcuts on the same workspace host, and verify the setup. Tell me if I need to reload the editor or resume my Codex session.

### Agent installation steps

1. Identify the existing VS Code window's edition, profile, workspace host, and user. For a container or remote window, use its terminal or remote execution. For the Podman test IDE, use `podman cp` to copy the VSIX into the running container and `podman exec` to run setup as its default user. If multiple windows or profiles make the destination ambiguous, ask which to use.
2. Use a supplied VSIX from this project or build one with `npm ci`, `npm test`, and `npm run package` from the checkout. Install it with the CLI for the already-running editor and pass its profile or custom directories when needed. Keep the current workspace open. If the user wants the sidebar, check for the official `openai.chatgpt` extension and install it if missing. If installation requires an editor action, ask the user to run **Extensions: Install from VSIX…** in the target window.
3. Locate `local-review.local-review` in the target editor's extension host and verify the installed version, `mcp.cjs`, and Node executable on that host. Check `codex mcp get local-review` under the same user and `CODEX_HOME` as the target Codex. Resolve the MCP entry point, including the Podman image's `/opt/local-review-mcp.cjs` symlink, and update it if it points to an older version. If the name belongs to an unrelated server, ask before replacing it. Preserve the user's login, other MCP servers, and approval settings.
4. Install the shortcut folders shipped in the VSIX into `~/.agents/skills/` on the target host. For the Podman test image, use `$CODEX_HOME/skills/` so they persist with the Codex volume. Keep one copy of each and preserve user-authored shortcuts of the same name.
5. Verify the extension with the target editor's `--list-extensions --show-versions` and the server with `codex mcp get local-review`. Connect over stdio and check that the MCP server reports the same version as the VSIX and that its tools accept `scope`. Check the installed shortcut paths and sign-in with `codex login status`. Ask the user to sign in if needed.
6. Report the target and verified version. If the editor still needs to load the extension, ask the user to run **Developer: Reload Window**. After upgrading, ask them to resume the same Codex conversation if it lacks the new MCP tools or shortcuts.
