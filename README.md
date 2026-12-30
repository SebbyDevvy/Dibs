# Dibs

A fast, native app for [GitHub Projects](https://docs.github.com/issues/planning-and-tracking-with-projects)
on Mac, iPhone and iPad. Plan sprints, move cards and write tasks without leaving the app.
Everything stays on GitHub, so your team can keep using the website next to it.

![The board, with cards in columns by status](docs/images/board.png)

![The roadmap, with one bar per feature across the sprints](docs/images/roadmap.png)

<img src="docs/images/iphone.png" alt="The board on an iPhone" width="280">

## What it does

- **Board, table and roadmap.** Group a board by status, sprint, assignee, label and more, and drag cards between columns.
  The roadmap shows sprints side by side, one bar per feature with its progress, and what isn't planned yet.
- **Insights for sprints.** The work left in a sprint day by day, whether it's ahead or behind, and what each sprint got done
  next to what a sprint usually does. GitHub keeps no history of a project, so this is counted from the cards as they are now.
- **Your saved views.** The views you made on GitHub are in the sidebar with their own filter, grouping, sorting and columns.
- **Filters above the board.** Pick values from menus, or type GitHub's own filter language, such as `is:open label:bug -status:Done`.
- **Full editing.** Title, description, status, dates, numbers, assignees, labels, type and comments. Create tasks, close them and archive them.
- **Markdown.** Tables, code, alerts, images and checklists you can tick. The editor has formatting buttons and a preview.
- **Quick.** The last board opens at once, changes show right away, and a change GitHub refuses is put back with a message.
- **Any project.** Fields are read from the project, so nothing has to be called "Status" or "Sprint".

## Try it

You need a Mac with Xcode 27.2 or later. The app runs on macOS 26, iOS 26 and iPadOS 26 or later.

1. Open `Dibs.xcodeproj` and press Run, or run `scripts/install.sh` to put the app in `/Applications`.
2. Choose **Look Around with a Demo Project** to try it with made-up tasks, or connect GitHub.

To run it on your own iPhone or iPad, copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig` and fill in your team.

## Signing in

The app connects with a GitHub access token that you make and paste in, limited to one organization.
With a GitHub OAuth app it can use a one-time code instead. [docs/SIGN-IN.md](docs/SIGN-IN.md) explains both.

## Privacy

There is no server, no analytics and no account besides your GitHub one.

- The app talks to GitHub, and loads pictures that descriptions and comments link to.
- Your token is kept in the Keychain of that device.
- The last copy of each project you open is kept on the device, so it opens fast. Signing out deletes it.

## Keyboard shortcuts

| Keys | Does |
|---|---|
| ⌘N | New task |
| ⌘R | Refresh everything |
| ⌘1 to ⌘9 | Open a view |
| ⌘F | Search. Return or Escape goes back to the cards |
| Arrow keys | Move between cards on a board or in a table |
| Return | Open the card. The arrow keys then go through the cards with it open |
| ⌘Z and ⇧⌘Z | Undo and redo a change to a card |

## Not there yet

- Adding or renaming fields, options and sprints. Do that on GitHub.
- Reviewing pull requests. The app links to them.
- Notifications.
- Connections to other tools, such as Figma, Sentry, Canva and ClickUp. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#connecting-other-tools) says where they would fit.

## Contributing

Ideas, bug reports and changes are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
