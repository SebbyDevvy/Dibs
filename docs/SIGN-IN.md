# Signing in

The app needs permission to read and change your projects. There are two ways to give it.

## With an access token

This always works and needs no setup.

1. Choose **Open GitHub** on the sign-in screen. The page opens with the right boxes ticked.
2. Create the token and paste it into the app.

It has to be a *classic* token with these permissions:

| Permission | Why |
|---|---|
| `project` | Read and change projects |
| `repo` | Read and change issues, including those in private repositories |
| `read:org` | Find the projects of your organizations |

The token is kept in the Keychain of that device and sent only to GitHub. You can cancel it at any time on
[GitHub's token page](https://github.com/settings/tokens).

## With a one-time code

The app shows a short code, and you type it in on GitHub. Nobody has to make a token.
For this, whoever builds the app registers it with GitHub once:

1. Go to GitHub > Settings > Developer settings > OAuth Apps > **New OAuth App**.
   An organization can own it too, from the organization's settings.
2. Fill in a name and homepage. The callback address isn't used, so your homepage works there.
3. Turn on **Enable Device Flow** and save.
4. Copy the **Client ID** into `gitHubClientID` in `BoardApp/App/AppConfig.swift`.

The client id is not a secret. Don't create a client secret, because the app doesn't need one.

Organizations can block apps they haven't approved. If an organization's projects are missing after signing in,
one of its owners has to approve the app first.
