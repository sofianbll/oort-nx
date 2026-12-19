# Oort NX documentation

Each folder answers one question. Start from the [project README](../README.md) to use the app; come here to understand or change it.

| Folder | Question it answers | Read it when |
|---|---|---|
| [how-it-works/](how-it-works/) | How does the app work today? | You want to understand an area before touching it. |
| [working-on-it/](working-on-it/) | How do I build, change and check it? | You are about to write code, run checks or release. |
| [history/](history/) | Why is it like this, and what was measured? | You need the evidence behind a past decision. Never needed to understand the present. |
| [guides/](guides/README.md) | How does a player install and use it, on each system? | You change what a player sees, or release a version. |
| [media/](media/) | How should screenshots be prepared? | You need to make a publishable illustration. |

The guides in `how-it-works/` and `working-on-it/` are in Italian, except `development.md`.

## how-it-works/

| File | Contents |
|---|---|
| [architecture.md](how-it-works/architecture.md) | Every area of the app, its parts, its rules and its data on disk. |
| [keymap.md](how-it-works/keymap.md) | Launcher bindings, screen priority and controller button names. |
| [flows.md](how-it-works/flows.md) | The main paths end to end: launch, library, Play, Add Game, saves, mods, settings, updates. |
| [steam.md](how-it-works/steam.md) | The Steam integration in full. |
| [pc-protocol.md](how-it-works/pc-protocol.md) | The Windows and Linux shell's contract with the Swift companion. |
| [phone-library.md](how-it-works/phone-library.md) | Android cloud-library protocol, synthetic companion and checks. |
| [achievements.md](how-it-works/achievements.md) | Local Switch achievements and how to add a title. |

## working-on-it/

| File | Contents |
|---|---|
| [development.md](working-on-it/development.md) | Prerequisites, builds, tests, CI and releases. |
| [pc.md](working-on-it/pc.md) | Windows and Linux source builds, packages and probes. |
| [perso-release-notes.md](working-on-it/perso-release-notes.md) | French release-notes template for the fork. |
| [conventions.md](working-on-it/conventions.md) | Where new code goes and the recipe for each kind of change. |
| [change-criteria.md](working-on-it/change-criteria.md) | The criteria of a visual or a core change, with check, source and reason. |
| [components.md](working-on-it/components.md) | Shared Selene components, presets and states. |
| [file-map.md](working-on-it/file-map.md) | One line per file of the project. |
| [validation.md](working-on-it/validation.md) | What the maintainer has tried in the app, and what still waits. |
| [architecture-map.md](working-on-it/architecture-map.md) | Entry point to the LikeC4 model, import checks and where new code goes. |
| [branch-rules.md](working-on-it/branch-rules.md) | Proposed rules for branches, tags and required checks. Not applied on GitHub. |

## history/

| Folder | Contents |
|---|---|
| [engine-upgrades/](history/engine-upgrades/README.md) | One dated note per nxnative re-pin, with the checklist every re-pin follows. |
| [reviews/](history/reviews/) | Dated measurements and probes that back a choice described in the guides. |

## Reading order for a change

1. [AGENTS.md](../AGENTS.md), the project's rules.
2. [architecture.md](how-it-works/architecture.md), then [conventions.md](working-on-it/conventions.md).
3. [flows.md](how-it-works/flows.md), and the area's own document if it has one (for example [steam.md](how-it-works/steam.md)).
4. The files, through [file-map.md](working-on-it/file-map.md).
