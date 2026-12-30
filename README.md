<div align="center">

<img src="docs/assets/icon.png" width="128" alt="Almena icon: a battlement with a lit cursor">

# Almena

**“Done” is a claim. Almena shows the proof.**

The Mac terminal for working with coding agents. See what they do, prove what they did and know when they need you.

[**Try the demo on the website**](https://gtrujillov.github.io/almena/)

[**Download for Mac**](https://github.com/gtrujillov/almena/releases/latest) · [Español](README.es.md) · [Report a problem](https://github.com/gtrujillov/almena/issues/new/choose)

Free beta · macOS 14 or later · Apple silicon and Intel · 7 languages

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/workspace-en-dark.png">
  <img src="docs/assets/workspace-en-light.png" alt="Almena with two agents waiting, a terminal and the review of changes">
</picture>

<sub>Demo project with sample sessions.</sub>

</div>

## Why

An agent that says “done” has not proven anything. And with several at once, one can be stuck for ten minutes on a permission. Almena puts the whole loop in one place:

1. **Agree.** Press `⌘N`, write the task and, if you like, what done means: a command such as `npm test`, or a sentence. In an Xcode project, **Xcode tests** writes the command for you, and Almena counts how many tests really ran. The agent can work in its own Git worktree.
2. **Notice.** The light turns on when someone needs you. Permissions and questions go first.
3. **Answer.** Press `⌘J` to jump there, or reply from the inbox with `⌘I`.
4. **Prove.** When the agent finishes, Almena runs the commands itself and tells you the result. If one line of code changes, the result is outdated.
5. **Review.** Press `⌘R`. First you see what everything passing can hide: tests that were removed, skipped or expect something else, checks that changed, possible keys. It counts since the task began, even if the agent commits. Click a line, leave a comment and send them all back to the agent.
   With Claude Code you also see the way to the solution: what it searched, read and changed, and what it said before. Write in your own words why it is right: it comes back when those files change again.
6. **Show it.** Press `⇧⌘C` for a report with what to look at, what passed, what failed and what nobody checked. Paste it in your pull request.

Pin your projects in the sidebar and give them a name, a color and an emoji. And if a usage limit or an error stops an agent, you know at once.

The sidebar shows how much of your Claude Code plan is left and when it renews. If the limit stops a task, Almena can continue it at that time, only if you ask. A task in its own copy takes the files listed in `.worktreeinclude`, such as `.env`, and prepares itself with your command.

Did it take a wrong turn? `⌘Y` leaves the files as they were before any message.

<div align="center"><img src="docs/assets/welcome-en.jpg" width="720" alt="The welcome of Almena: points of light build a battlement with a lit cursor"></div>

The first time you open it, more than a hundred thousand points of light tell this story, and you learn the keys by pressing them. See it again from the Help menu.

<div align="center"><img src="docs/assets/inbox-en-dark.png" width="720" alt="Inbox with an agent that asks for permission"></div>

## Install

1. Download the `.dmg` from [Releases](https://github.com/gtrujillov/almena/releases/latest) and drag Almena to Applications.
2. Open it. **The beta is not notarized by Apple**, so macOS will block it the first time. Close that message with **Done**, not with *Move to Trash*. Then go to **System Settings → Privacy & Security** and click **Open Anyway**. You only do this once.

Each release includes a SHA-256 file to check the download. The welcome also verifies the signature of the app on your Mac.

## Agents

| Agent | Start with a task | Knows when it needs you | Resume |
| --- | --- | --- | --- |
| Claude Code | Yes | Permissions, questions and end of turn | The same conversation |
| Codex | Yes | Permissions, questions and end of turn | Choose from its list |
| Gemini CLI, OpenCode, Cursor Agent, Copilot, Amp, Aider, Qwen Code and any other program | Insert the prompt with one click | When it sends a notification or rings the bell | — |

**See the flow, not a list of files.** Choose **Flow** or press `⇧⌘E`: Almena draws who calls what changed, from the view where it begins, and what is different between before and after. A dotted arrow is only possible, not certain. For now it reads Swift. Pinch or press `⌘+` and `⌘−` to zoom, and choose a function to read its code with its changes. It is made on your Mac from the code, so it does not use tokens.

**The terminal, easier to read.** Almena shows Claude Code as a clear log in your terminal typeface: your orders, what it runs and each change as a diff. Press `y` or `n` for permissions, `↑` for previous orders and `⌃C` to stop. The original view is underneath: use the **Almena / Terminal** switch or `⌘E` to change, or make it the default in Settings. You can also choose who keeps you company while it works, from discreet dots to a kickflip. Almena draws it from what the agent already reports, so it uses no extra tokens. Other agents use the original view.

Agents use your own account and configuration. Almena passes its settings when it starts each one and never edits your files.

## Keyboard

| Action | Keys |
| --- | --- |
| New task | `⌘N` |
| Inbox | `⌘I` |
| Go to who needs you | `⌘J` |
| Review changes | `⌘R` |
| Check the work | `⌘U` |
| Proof report for a pull request | `⇧⌘C` |
| Go back in time | `⌘Y` |
| Change the terminal view | `⌘E` |
| Flow of the change | `⇧⌘E` |
| Zoom in / out / see all of the flow | `⌘+ / ⌘− / ⌘0` |
| Find in the conversation | `⌘F` |
| Search or run anything | `⌘K` |
| New terminal | `⌘T` |
| Split right / down | `⌘D / ⇧⌘D` |
| Next / previous pane | `⌘] / ⌘[` |
| Go to session | `⌘1–9` |
| All shortcuts | `⌘/` |

Every shortcut can be changed in Settings → Shortcuts.

## Privacy and limits

What Almena protects, what it does not and how to report a problem in private: [SECURITY.md](SECURITY.md).

- No account and no analytics. Once a day it asks GitHub whether there is a new version; you can turn that off.
- To draw the flow, a separate program reads the Swift files of the project that Git does not ignore. It has no network and cannot write or open anything else. The result stays in memory.
- Sessions, notes and layout are stored on your Mac. Processes stop when you quit; Claude Code conversations resume.
- What you have reviewed and what you write about a change stay on your Mac, in Almena’s own folder. No agent receives them. They remain after you close the session.
- The way to the solution is what the agent reports. A command can read other files without saying so, and what it said is its explanation, not a proof.
- Agents run with your permissions and can read files and send data as they normally do. Almena does not isolate them.
- Checks run the commands you wrote on the code the agent wrote, with your permissions, as if you typed them. You can turn off that they run by themselves.
- To go back in time, Almena keeps copies of the files that Git does not ignore, in its own folder on your Mac. They are deleted when you close the session. Your commits and index never change.
- A check that passes only says that. It does not say that the code is right. The alerts are rules that read the text of your files: they show what changed, not why, and they can miss something.
- Programs in the terminal cannot read or change your clipboard. Links ask before opening when their address is hidden.
- Almena never commits, merges or pushes. It only removes a worktree if you accept and everything is committed.

## Build it

You need Xcode 26. Use 26.0.1 to package the app: the compiler in 26.6 crashes when it optimizes it.

```sh
swift test
./scripts/package.sh            # dist/Almena.app for this Mac
./scripts/package.sh --release  # universal app and DMG
```

To add a language or help in another way, read [CONTRIBUTING.md](CONTRIBUTING.md).

## License

The code is public so that you can read it, but it is not open source. Almena is free to use, also at work. You cannot sell it or distribute it, modified or not. Read the [license](LICENSE).

## Thanks

The terminal is powered by [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) and the flow by [tree-sitter](https://github.com/tree-sitter/tree-sitter). See the [third-party notices](THIRD_PARTY_NOTICES.md).
