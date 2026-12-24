# Contributing

## Report a problem or an idea

Choose **Send Feedback** in the app. It's in the menu with your name, in the Mac's Help menu and on the sign-in screen.
It opens a new issue on GitHub with the version and device filled in, and nothing is sent until you post it.

For a security problem, follow [SECURITY.md](SECURITY.md) instead. Everyone here follows the [code of conduct](CODE_OF_CONDUCT.md).

## Set up

1. Open `Dibs.xcodeproj` in Xcode 27.2 or later. There is nothing else to install.
2. Press Run. The demo project works without an account or a network.

A Mac build needs no signing details. For an iPhone or iPad, see `Config/Local.example.xcconfig`.

## Test

Press ⌘U, or run:

```bash
xcodebuild test -project Dibs.xcodeproj -scheme Dibs -destination 'platform=macOS'
```

The tests use a stand-in for GitHub and never touch the network. Please add one for each bug you fix.

`LiveTests` is off by default. It reads one real project and changes nothing. To use it, set
`TEST_RUNNER_DIBS_PROJECT` to a project's id and `TEST_RUNNER_DIBS_ENDPOINT` to a local address that
passes requests to GitHub with your sign-in. Refuse anything that starts with `mutation` there, so a mistake can't change your board.

`Demo/Previews.swift` has a preview of each main screen. Look at your change on a Mac, an iPhone and an iPad, in light and dark.

## Style

- SwiftUI and Foundation only. Please open an issue before you add a package.
- Say what a thing is for in one short comment. Skip comments that repeat the code.
- Words on screen are short and plain. Say what happened and what to do next.
- Find fields by their kind, never by their name. People name their fields differently and in different languages.
- Never put a token, a private project's name or a real person's details in code, tests or screenshots.

## Send a change

Keep a pull request to one thing, say what you checked, and add a picture if it changes how something looks.
GitHub runs the Mac tests and an iPhone and iPad build on each one.
