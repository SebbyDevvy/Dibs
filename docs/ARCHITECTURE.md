# How it's built

One SwiftUI app for Mac, iPhone and iPad, with no packages.

| Folder | Holds |
|---|---|
| `App/` | The app itself, who is signed in, and `AppConfig` with the values to change in your own copy |
| `Model/` | Plain values such as `Project` and `Card`, filters, grouping, the roadmap, and `BoardStore` |
| `GitHub/` | The `BoardService` interface and the GitHub version of it |
| `Markdown/` | Reading, showing and editing Markdown |
| `Views/` | The screens |
| `Demo/` | A made-up project, also used by tests and previews |

## How a change travels

1. A view asks `BoardStore` for an `Edit`.
2. The store changes the card at once, so the screen follows, and remembers how to undo it.
3. Saves go to the `BoardService` one after another.
4. If a save fails, the card goes back and a message says why.

A refresh that arrives meanwhile doesn't undo changes that are still being saved.
Saving a description first checks that nobody else changed it, and asks when somebody did.

## Loading

The first load gets every card, in a few parts side by side. After that the app asks only for what changed.
It loads everything again every 30 minutes and when you choose Refresh, because GitHub doesn't report every kind of removal.
The last copy is kept on the device by `SnapshotCache`.

## GitHub details that are easy to miss

- Some fields, such as Priority, can belong to the *organization* instead of the project. They look the same, but
  are saved through the issue. `Field.issueFieldID` is set on those.
- Labels, assignees, milestone and type belong to the issue, so a draft doesn't have them.
- Saved views and filters use GitHub's filter language. `FilterQuery` reads it on the device, so filtering is instant.

## Connecting other tools

None of these are built yet. They come in two kinds, and it helps to keep them apart.

**A place where tasks live, such as ClickUp.** Write another `BoardService`. The views and the store know nothing about
GitHub's network calls, so most of the work is turning that tool's lists, fields and statuses into `Project`, `Field` and `Card`.
`DemoService` is the shortest example. Two things still assume GitHub: `AppModel`, which picks the service, and the sign-in screen.

**Something a task refers to, such as Figma, Sentry or Canva.** The task stays where it is. The app would spot such a link in a
description or comment and show it as a small card: a picture of the design, or an error with how often it happened.
This would need a small interface of its own, roughly:

```swift
protocol LinkSource {
    /// Whether this source knows the address.
    func canPreview(_ url: URL) -> Bool
    /// The title, picture and state to show.
    func preview(_ url: URL) async throws -> LinkPreview
}
```

`MarkdownView` is where the links appear. Starting a task from a Sentry error could use the same source.

For either kind:

- Each connection is off until someone turns it on, and says what it reads.
- Tokens go in the Keychain through `TokenStore`, with one entry for each service.
- An open source app can't keep a client secret. If a service's sign-in needs one, start with a token that people paste in.
