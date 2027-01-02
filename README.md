<p align="center"><img src="assets/icon.png" width="160" alt="Cosmorama"></p>
<h1 align="center">Cosmorama</h1>
<p align="center">Watches your work folder and frees the space and memory<br>that development tools leave behind.</p>
<p align="center"><a href="README.ca.md">Català</a></p>

<p align="center"><a href="https://buy.stripe.com/eVq28qdPi7Mh9o56DX24000"><img src="assets/coffee.svg" width="236" alt="Buy us a coffee"></a></p>

<p align="center"><img src="assets/swallow.png" width="860" alt="A black hole swallowing the leftovers of several projects"></p>

Each project is a planet: the bigger and redder it is, the more space you can recover. When you free it, a black hole swallows the leftovers.

It follows the language of your Mac: Catalan, Spanish, English, French, German or Japanese, and English for the rest. You can pick another one in the app's Language menu. The pictures come from the test folders, so the sizes are small.

## What it can remove

- `node_modules`, `Pods`, `.next`, `.expo`, `.turbo`, `.gradle` and `.cxx`
- Android and iOS `build` folders, Swift's `.build`, Rust's `target` and `.dart_tool`
- The copies of themselves that Chrome, Brave and Edge leave in the temporary folder when they are not closed properly

It can also stop Metro, web servers, Gradle, Kotlin and Watchman once they have been idle for a while. The Agents tab also lists what an agent started over a day ago and left running, such as scripts, small servers and headless browsers. It also lists, without waiting a day, anything that has used more than 20% of a core for half an hour and has outlived whatever started it, and after 10 minutes any headless browser that keeps yours from opening: macOS takes it for the app, so clicking the icon opens no window. A button opens yours without stopping anything, and if someone is connected it says who. After two hours it also lists Firebase and Android emulators and Xcode tests that have outlived whatever started them. Only you can stop those, except for stuck headless browsers, which the autopilot also stops.

A command that only looks something up, such as `simctl list` or `adb devices`, and has done nothing for 10 minutes counts as forgotten: you, the autopilot or "Stop forgotten processes" can stop it.

In the same tab, "Using CPU now" shows what uses the most CPU on the whole Mac, which project or program it belongs to, and whether stopping it would be safe, delicate or dangerous. It is only to look at.

## What it never touches

- A folder it cannot prove will be generated again. The name is not enough: the file that generates it (`package.json`, `Podfile`, `build.gradle`…) must be next to it.
- Anything stored in Git.
- A project with a process working in it, or one you marked "Never touch".
- The copy of any browser that is open.
- Processes that are working or have someone connected, except stuck headless browsers nobody is using.

## What it only removes if you ask

<p align="center"><img src="assets/choose.png" width="760" alt="Choosing which folders of a project to remove"></p>

- Projects you worked on recently (14 days by default).
- `node_modules` without a lockfile, folders missing from `.gitignore`, and builds holding a finished installer (`.apk`, `.ipa`…).

Open a project to choose its folders one by one.

**Everything is checked again right before acting. You have one minute to undo; after that, files are deleted for good, without going through the Trash.**

Sizes are the space you would really get back: data shared with other folders is not counted. Its only connection: when you open it or come back to it, and every hour while it is open, it asks GitHub whether there is a new version, without sending anything about you, and you can turn that off in its menu.

## Hidden files

The "Hidden" tab lists what starts with a dot in your home folder and beside your projects: `.gradle`, `.npm`, `.ssh`… For each one it tells:

- What it is: cache, keys, settings, data, a tool or a leftover.
- Whether it can be deleted, and why. What Cosmorama does not know is never green, and neither is what a process is using.
- Which processes are using it now, and which projects need it, with the proof: a lockfile, a Gradle version or a link. No project listed does not mean that none uses it.
- Its size, measured once a day, and how much it has grown in 30 days.

It is only for looking: nothing is deleted from there. It never reads what is inside a key, only file names.

## Autopilot

<p align="center"><img src="assets/autopilot.png" width="860" alt="Projects as planets around a black hole"></p>

A switch in the window and in the menu bar, off by default. Every minute it checks which agents (Claude Code, Codex) are open and picks up after the ones that have left:

- **Temporary folders of closed sessions.** After an hour, whatever can be generated again. After 3 days without changes, the whole folder.
- **Worktrees in `.claude/worktrees`**, only if nothing is unsaved, every commit is in some branch and there are no files of your own outside Git. Branches stay.
- **Abandoned local EAS builds** in the temporary folder.
- **Build output** of projects an agent worked on in the last 14 days. Never their `node_modules` or `Pods`.
- **Forgotten Metro, servers, Gradle and Kotlin, and hung lookup commands.**
- **Stuck headless browsers**: for half an hour they have used CPU, or done nothing while keeping yours from opening, whatever started them is gone, nobody is connected and no agent is open in the project. If it cannot tell which project they belong to, only you can stop them.

It leaves open sessions alone, as well as projects with an agent or process inside. If it cannot tell whose a folder is, only you can remove it. Undoing a clean-up also stops the autopilot.

The History tab lists every clean-up: when, who did it, what went and how big it was, plus the free disk space and the memory in use before and after. Stopped processes are listed too. It keeps 90 days, on your Mac only.

## Sounds

In the Agents tab you can switch on a sound for when an agent finishes and another for when it needs you: a permission or a question. Both are off by default, and you choose which sound. They work with Claude Code only, while Cosmorama is open.

## Install

**[Download Cosmorama](https://github.com/Brothapps/cosmorama/releases/latest/download/Cosmorama.dmg)**, open the file and drag Cosmorama to Applications. It needs macOS 14 or later and works on Apple Silicon and Intel Macs. It is signed and checked by Apple.

### Build it yourself

It takes one command. It needs macOS 14 or later and the Swift tools (`xcode-select --install`).

```bash
git clone https://github.com/Brothapps/cosmorama.git
cd cosmorama
./build.sh          # creates dist/Cosmorama.app
```

Then drag `dist/Cosmorama.app` to Applications.

## Limits

- An open editor with no process or open file inside the project is not detected as use.
- Idle time only counts while the app is open.

## Development

```bash
A=dist/Cosmorama.app/Contents/MacOS/Cosmorama
$A --report ~/projects                              # what it would do, touching nothing
$A --hidden --sizes ~/projects                     # hidden files, touching nothing
mkdir /tmp/cosmo-test && $A --selftest /tmp/cosmo-test
```

The texts live in `Sources/*/Resources/<language>.lproj`. `python3 tools/strings.py` checks that no translation is missing.

## Related apps

- [Panorama](https://github.com/Brothapps/panorama): your disk as a world you can fly over
- [Diorama](https://github.com/Brothapps/diorama): a tidy Desktop in one click
- [Sonorama](https://github.com/Brothapps/sonorama): volume for each app
- [Botview](https://github.com/Brothapps/botview): what your coding agents are doing

## Contributing

Issues and pull requests are welcome.

## License

[MIT](LICENSE)
