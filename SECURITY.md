# Security

## Report a problem

Please do not open a public issue. Use [**Report a vulnerability**](https://github.com/gtrujillov/almena/security/advisories/new), in English or Spanish: only the maintainer sees it. Tell what happens, how to repeat it and which version you use. Fixes go into the latest version.

## What Almena protects

| Risk | What Almena does |
| --- | --- |
| Your code or your conversations leave the Mac through Almena | It has no account, server or analytics. Its only connection asks GitHub, once a day, whether there is a new version, and you can turn it off |
| A project runs something just because you open it | Almena turns off the hooks and the file monitor of Git when it looks at changes. It asks before Git runs any other program that the repository brings. It only runs the commands that you wrote |
| A command in the terminal does something behind your back | Programs cannot read or write your clipboard through the terminal. Only web links open, and a link whose text may differ from its address asks first |
| Another user of the Mac replaces an agent | Almena only starts programs that belong to you or to the system and that nobody else can modify |
| Other users read your sessions | Sessions, copies of files and messages from the agents are in folders that only your user can open |
| Almena changes your setup | It passes its settings when it starts an agent. It does not edit your files |

## What it does not protect

- **What the agent sends.** The agent talks to its own provider with your account. The code it reads can travel there, as in any terminal.
- **What the agent does.** An agent runs with your permissions and receives the environment of your shell, with the keys you export there. Its own permissions and sandbox are what limit it. Read before you accept.
- **A Mac that is already compromised.** A program that runs as you can read the same as you.
- **Saved text.** Prompts, notes and copies of files are private to your user, but Almena does not encrypt them. FileVault does.
- **The origin of the app.** The beta is not notarized by Apple. Its signature proves that the files have not changed, not who made them. Download it only from [Releases](https://github.com/gtrujillov/almena/releases) and compare its SHA-256.

## How it is built

- Few dependencies, all fixed to an exact version or commit: [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) for the terminal, and [tree-sitter](https://github.com/tree-sitter/tree-sitter) with the grammars of thirteen languages to draw the flow of the code.
- The program that reads the code of a project to draw its flow is apart from the app. macOS does not let it use the network, write, start other programs or open files outside that project. The code that it reads stays in memory, and no agent receives it. To know what you have looked at, Almena keeps the name and a fingerprint of some functions in its own folder, never their code.
- The hardened runtime of macOS is on.
- The actions that build it are fixed to an exact commit, and the ones that check changes cannot write to the repository.
