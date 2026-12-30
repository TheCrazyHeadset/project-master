# Project Master

A small Mac app for projects whose jobs depend on each other. It runs entirely on your Mac: no account, and nothing else to install.

![A project with its timeline open](docs/timeline.png)

## What it does

- **Projects:** a home screen with a card for each project, and a short setup screen for new ones: sections, where the work is done, and dates if you want them.
- **Sections:** make them before or after the jobs, put them in any order, and add subsections inside them.
- **Jobs:** sub jobs to any depth, priority, status, notes, where the work is being done, and a parts list with sources and order status.
- **Prerequisites:** a job stays blocked until everything it needs is completed.
- **Map:** the order jobs can be done in, step by step.
- **Time management tools:** turned on for each project in Settings. A timeline takes the place of the map, with real dates worked out from estimates and prerequisites.
  - Drag a bar to move a job, or its right edge to change the estimate.
  - Jobs start the working day after their prerequisites finish, or on the same day if you allow it.
  - Working days, days off, due dates, milestones and waiting time, such as paint drying.
  - The critical path, and how far every other job can slip.
  - A target finish date, and a saved plan to compare against.

## Install

Needs macOS 14 or later, on Apple silicon or Intel.

1. Download `Project Master.dmg` from [Releases](../../releases) and drag the app into Applications.
2. The app is not notarized by Apple, so macOS blocks it the first time. Open **System Settings > Privacy & Security** and click **Open Anyway**.

## Updates

Once a day the app asks GitHub for the number of the latest release, and tells you on the home screen if it is newer. **Download** fetches it inside the app, checks it against GitHub's checksum and opens it, ready to drag into Applications. Those are the only times it goes online. It sends nothing about you or your projects, and you can turn the daily check off in Settings > General. Your projects are kept separately, so updating doesn't touch them.

## Your data

Each project is one `.projectmaster` file, kept wherever you choose when you create it. Changes are saved to it as you make them.

To use a project on another computer, copy its file there and double-click it, or click **Open file** on the home screen. Don't keep it open on two computers at once.

To move a file later, use the ••• menu on its card, or Settings > Project. Projects made before version 1.2 are in `~/Library/Application Support/Project Master/Projects` until you move them. Deleting a project moves its file to the Trash.

## Build

Needs Xcode 26 or later, for the app icon.

```sh
./build.sh 1.2.6
```

This runs the tests and writes `Project Master.dmg`.
