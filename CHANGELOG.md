# Changelog

What changes for the people who use Almena. Versions follow [Semantic Versioning](https://semver.org).

## Unreleased

## 0.6.0 · 2026-12-30

### New
- **The flow of the change, drawn.** Next to **Almena** and **Terminal** there is now **Flow** (`⇧⌘E`), with any agent. It draws who calls what changed, from where it begins: a screen, an address of a server, a command…, and compares before and after: which call is gone and which one is new. Go through it as you would think it: locate, trace, narrow down, understand and reach. It reads TypeScript, JavaScript, Python, Java, Kotlin, Go, Rust, Ruby, C#, PHP, C, C++ and Swift. A call that is only decided when the program runs cannot be seen. It is made on your Mac from the code: it does not ask a model and does not use tokens.
- **Which part of your project it is.** Above the flow you see the scheme of your architecture, such as `M · V · VM`, with the pieces that the change touches lit. Each function also says its part: the `VM` of MVVM, the `I` of VIPER, a service… Almena knows by names, types and folders, tells you which one gave it away, and does not guess when nothing says so. It recognizes MVC, layers of controllers, services and repositories, hexagonal and clean architectures, MVVM, MVVM-C, VIPER, MVP and TCA, one for each module if needed. Pages, components, hooks, routes, jobs, commands, migrations and others also have their name.
- **What you have not looked at, in one line.** When Claude Code or Codex finishes, Almena says which parts have changed, where it can be noticed and how many functions you have not looked at. `⇧⌘E` opens the flow there. Nothing is compulsory, and it does not use tokens.
- **The whole project at a glance.** In the flow, **The whole project** shows its parts and which ones are no longer as you last saw them. Choose a function to read it. It counts what changed with an agent and what you have looked at, and nothing else.
- **Guess first.** Before you see the answer, point at where you think the change is. Your answer is not kept.
- **A new welcome.** It now also teaches the key that draws what has changed.
- **Code with colors, as in your editor.** Keywords, types, calls, texts and comments have their own color in the flow, the review, the Almena view and the file editor, in light and dark. It knows Swift and the most common languages. The editor now has line numbers, and a long line keeps its indentation where the code is only for reading.
- **Panels of the size you want.** Drag the edge of the sessions, the files, the review, the inbox or the code of the flow. Almena remembers it, and a double click brings back the usual size.
- **Zoom in the flow.** Pinch, press `⌘+` and `⌘−`, or use the buttons, and drag to move around. `⌘0` shows it all.
- **The way to the solution.** With Claude Code, the review shows where the agent began, what it searched and read, what it changed and what it said before each change. It includes its helpers. Choose a file to see its changes or open it.
- **In your words.** Write what was happening and why this is the solution. When you or an agent change those files again, your words come back. They stay on your Mac and no agent receives them.
- **What you already know.** Mark each file when you have reviewed it. The review and the files of the project tell you which ones are no longer as you saw them.
- **Tests of Xcode projects.** Press **Xcode tests** when you say what done means. Almena asks Xcode for the scheme and a simulator, and writes the command for you to read and change. It needs Xcode 16 or later.
- **How many tests really ran.** For `xcodebuild`, Almena reads Apple’s own results: passed, failed and skipped. If none ran, it does not count as passed, even if Xcode says “TEST SUCCEEDED”. A failure hidden by a pipe is seen too.
- **Tests that leave the project.** Almena points out when a test file is taken out of the Xcode project or when a scheme changes.
- **What everything passing can hide.** Almena points out when a test is removed, skipped, commented out or expects something else, and when the checks themselves change: the scripts, the `Makefile` or the settings of the tests. It shows what each assertion was and what it is now.
- **It is also in the report.** “3 of 3 checks” now goes with what you should look at, before what passed. A possible key is never copied, only the name of its file.
- **The files of your project, next to the terminal.** Open or hide them with the folder button or `⌘B`. Each file shows whether it is new or changed, and whether the agent has read or edited it in this request. A click opens it, and with a right click you can mention it to the agent.
- **Who is working.** With Claude Code, the helpers that the agent launches appear above the files, with their task and what they do now. Choose one to see only its files.
- **Everything has a button.** The **Panes** button splits the window to the right or down and opens the agent you choose. Each pane has its own buttons to enlarge, hide and close it, and `+` lists all that you can start. The shortcuts are still there.
- **Start with an agent in one click.** A new terminal offers your agents until you write in it.

### Better
- Tests named like `CartTest.java` or `CartTest.kt` count as tests wherever they are.
- Almena has a [license](LICENSE): free to use, also at work.
- The change between the Almena view and the terminal is a switch that you can see, with both names.
- If you open Claude Code by hand in an ordinary terminal, Almena tells you and offers its readable view.
- When you go to the terminal for one answer or a `/` command, the readable view comes back by itself.

### Fixed
- With a mouse, the message field could hide the last line of what you wrote.
- **A commit no longer hides what changed.** The review compares with the moment the task began, whether or not the agent commits. You can still see only what is not committed, or one message.
- A file shows all the reasons to look at it, not only the first one. Lockfiles count too.
- If something cannot be reviewed, or there was work without a commit before the task, Almena says so instead of showing nothing.
- A session no longer looks busy because a helper goes on after the agent has finished.
- Long messages are no longer cut while you write them. The field grows with each line, and `⇧↩` or `⌥↩` starts a new one where the cursor is.

## 0.5.1 · 2026-12-30

### Fixed
- The voice mode of your agents can use the microphone inside Almena. macOS asks you the first time, and Almena does not record or send audio.
- A repository that arrives with its own Git programs, for example in a `.zip`, can no longer run them just because Almena shows its changes. Almena tells you which ones they are and asks first.

### Better
- Almena only keeps the Claude Code status line that you wrote. A command that comes inside a project is not passed on.

## 0.5.0 · 2026-12-29

### New
- **A welcome worth seeing.** More than a hundred thousand points of light, drawn by the graphics chip of your Mac, build the story of Almena, and you learn its keys by pressing them. Move the pointer through it. Skip it with `esc`, or see it again from the Help menu. With Reduce Motion, it stays still.
- **Safety you can check.** The welcome verifies the signature and the protection of the app on your Mac, instead of only promising it.
- **Seven languages.** French, German, Portuguese, Japanese and Chinese join English and Spanish. Is something wrong in yours? Tell us.
- **Limits in sight.** The sidebar shows how much of your Claude Code plan is used and when it renews, and each conversation shows how full its context is. It uses no tokens, and your own status line keeps working.
- **Continue when the limit renews.** If you ask for it, Almena tells the agent to go on at that time. Never by itself.
- **Copies ready to work.** A task in its own worktree takes the ignored files listed in `.worktreeinclude`, such as `.env`, and runs the command that you choose before the agent starts.
- `⌘F` finds text in the readable terminal, with what the agent said, ran and changed.
- Copy a whole answer as the agent wrote it, without extra spaces.
- **Done when…** Write up to three things that a task must meet: a command that Almena runs, or a sentence that you check. The agent receives them too.
- **Proof.** When the agent finishes, Almena runs the commands and tells you once, with the result. Each result belongs to the exact code it checked, and it is outdated as soon as a line changes.
- Send a failed check back to the agent with one click.
- `⌘U` checks the work again.
- **Proof report.** `⇧⌘C` writes what was agreed, what passed, what failed and what nobody checked, with its commit. Edit it, copy it and paste it in your pull request.
- **A terminal you can read.** Claude Code keeps the feel of the terminal, with a clear log: your orders, what it reads and runs, and each change as a diff. Answer permissions with `y` or `n`. The original view is one key away, with `⌘E`, and it uses no extra tokens.
- **Go back in time.** Each message to an agent is a place to return to, with `⌘Y`. You see what that message changed and can leave the files as they were before it. Going back can be undone too.
- **Company while you wait.** In Settings → Appearance, choose who moves while an agent works: a kickflip, a surfer, a golfer, basketball or weightlifting. The discreet dots are still the default.
- **Your projects, your way.** Pin a project at the top of the sidebar, rename it and give it a color and an emoji. Right-click it, or double-click its name.

### Better
- The review shows first what deserves a look, and why: removed or skipped tests, possible keys, database changes, permissions and dependencies.
- The review follows the files while they change.
- A new website in seven languages, where you can try how Almena checks the work.

### Fixed
- When a usage limit or an error stops an agent, Almena tells you and says why. Before, it kept saying that it was working.
- `⌘1–9` and the next and previous session follow the order of the sidebar.
- With several changed files, the review could hide the first lines of the second one.
- When an agent asks whether you trust a folder before it starts, Almena turns on the light instead of saying that it is working, and it no longer writes over that question.
- Dates and times follow the language you choose.
- Many Git questions at the same time no longer freeze the app.

## 0.3.0 · 2026-12-29

First public beta. Nimbo is now **Almena**, with a new name, icon and purpose.

### New
- Inbox of agents that need you, with the reason and the waiting time.
- Tasks that start with the prompt and, if you want, in their own Git worktree.
- Review of changes with comments that go back to the agent.
- Split panes, editable shortcuts and a search that forgives abbreviations.
- English and Spanish.

### Better
- Sessions, notes and layout come back when you reopen the app.

### Fixed
- Agents installed with version managers such as nvm are found, and they receive the environment of your profile.
