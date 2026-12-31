# Privacy

Last updated: 31 December 2026

**What you copy stays on your Mac.** CopyAttic has no account, no ads, no tracking and no internet connection. Arjin Joshi never receives anything you copy or anything about how you use the app.

You don't have to take that on trust. CopyAttic runs in the macOS App Sandbox and doesn't have the permission an app needs to use the network. You can check it yourself:

```bash
codesign -d --entitlements - /Applications/CopyAttic.app
```

The list has no `com.apple.security.network` entry.

## What is saved

- text, links, images, and the names and locations of files you copy (not the files themselves)
- when you copied each one, how often, and which app was in front
- words found in copied images, so you can search for them. This is done on your Mac
- your settings

It is all kept in one folder that only your user account can open:

`~/Library/Containers/io.github.arjinjoshi.CopyAttic/`

## What is not saved

- anything an app marks as private, as most password managers do
- anything copied while an app on the "Never save copies from" list is in front. Apple Passwords, Keychain Access, 1Password, Bitwarden, Dashlane, LastPass, KeePassXC and Proton Pass are on it from the start
- anything copied while CopyAttic is paused
- single copies larger than 50 MB

An app that neither marks its copies nor is on your list is treated like any other app. If a password does get saved, delete that item and add the app to the list.

## How long it is kept

30 days, unless you choose something else. You can pick 1, 7 or 90 days, your own number, or never. Pinned items stay until you delete or unpin them. **Delete Everything** clears the whole history at any time.

Deleted text is overwritten in the history file, not just hidden. The history is left out of Time Machine backups, so deleted copies don't live on there.

## What to know about security

The history is not encrypted separately. Someone who can use your Mac while you are logged in can open CopyAttic and see it, just as they could see your documents. [FileVault](https://support.apple.com/guide/mac-help/mh11785/mac) protects it when your Mac is off, so it is a good idea to have that switched on.

## macOS permissions

| Permission | Why | Needed? |
|---|---|---|
| Clipboard ("Paste from Other Apps") | To save what you copy | Yes, on versions of macOS that ask |
| Accessibility | To press ⌘V for you when you choose an item | Only for "Paste straight away" |
| Input Monitoring | To notice ⌘V so the next item can be loaded | Only for "Paste One by One" |

CopyAttic watches for ⌘V only while it is pasting one by one. Other keys are ignored, and no key press is ever saved.
