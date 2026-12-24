# Signing in

The app needs permission to read and change your projects. There are two ways to give it.

## With an access token

This needs no setup.

1. Enter the organization your projects are in, using its name from `github.com/name`.
2. Choose **Open GitHub**. The page opens with the permissions below filled in.
3. Under **Repository access**, choose the repositories on your board. Cards from any other private repository stay hidden.
4. Create the token and paste it into the app.

This makes a *fine-grained* token, which reaches only that organization and does only what's listed:

| Permission | Level | Why |
|---|---|---|
| Projects (organization) | Read and write | Read and change projects |
| Issues | Read and write | Read, change and comment on issues |
| Pull requests | Read and write | Show pull requests and comment on them |
| Issue Types (organization) | Read | Offer the types when you make a task |
| Metadata | Read | GitHub requires it |

If your organization uses issue fields, also add **Issue Fields** (organization, read). GitHub's link can't fill that one in.

- The token lasts 90 days unless you pick something else. After that, the app asks you to sign in again.
- An organization can ask an owner to approve each token. Until then the app finds no projects.
- One token covers one organization. To switch, sign out and connect again.

The token is kept in the Keychain of that device and sent only to GitHub. You can cancel it at any time on
[GitHub's token page](https://github.com/settings/personal-access-tokens).

### Projects in a personal account

GitHub doesn't let fine-grained tokens open these yet. Choose **Make a Classic Token** instead and paste that. It has the
permissions `project`, `repo` and `read:org`, and reaches every repository and organization you can, so keep it to when you need it.

## With a one-time code

The app shows a short code, and you type it in on GitHub. Nobody has to make a token.
For this, whoever builds the app registers it with GitHub once:

1. Go to GitHub > Settings > Developer settings > OAuth Apps > **New OAuth App**.
   An organization can own it too, from the organization's settings.
2. Fill in a name and homepage. The callback address isn't used, so your homepage works there.
3. Turn on **Enable Device Flow** and save.
4. Copy the **Client ID** into `gitHubClientID` in `Dibs/App/AppConfig.swift`.

The client id is not a secret. Don't create a client secret, because the app doesn't need one.

Organizations can block apps they haven't approved. If an organization's projects are missing after signing in,
one of its owners has to approve the app first.
