<p align="center"><img src="docs/images/icon.png" width="128" alt="CopyAttic icon: a small attic with a stack of cards"></p>
<h1 align="center">CopyAttic</h1>
<p align="center">Everything you copy on your Mac, kept in one place.<br>Free, open source, under 5 MB, and it never goes online.</p>
<p align="center"><a href="https://github.com/arjinjoshi/CopyAttic/releases/latest"><b>Download for Mac</b></a> · macOS 14 or later · Apple silicon and Intel</p>

![The CopyAttic window with a list of copies on the left and a preview on the right](docs/images/history.jpg)

Your Mac remembers one copy at a time. CopyAttic remembers all of them. Copy as usual with ⌘C, then click the attic in the menu bar, or press ⌃⌘V, and pick what you need. The newest copy is at the top.

## What it does

- **Keeps** text, links, images and files
- **Collects your screenshots** in their own tab, ready to copy and paste
- **Finds** them again, even by the words inside a picture
- **Pins** the ones you use all the time, so they never expire
- **Cleans up** after 30 days, and after 7 for screenshots. You can change both, or choose never
- **Pastes** as plain text, joins several copies into one, or pastes them one by one with ⌘V
- **Skips** copies that password managers mark as private, and any app you put on its list
- **Pauses** for 15 minutes, an hour, or until you say so

| In the menu bar | Search inside images |
|---|---|
| ![The history list open below its menu bar icon](docs/images/menu-bar.jpg) | ![Searching for a word finds a picture that contains it](docs/images/search-images.jpg) |

## Screenshots

![The Screenshots tab, with the newest screenshot selected and shown large on the right](docs/images/screenshots.jpg)

Take a screenshot as you always do, with ⇧⌘3, ⇧⌘4 or ⇧⌘5. It shows up in the **Screenshots** tab by itself, and one click copies the whole picture.

- The first time, click **Allow…** in the tab so CopyAttic may look in the folder where your Mac saves screenshots. Ones that go straight to the clipboard, like ⌃⇧⌘4, don't need this.
- It appears once the small preview in the corner is gone, because that is when macOS saves the file. Swipe the preview to the right to skip the wait.
- Only new screenshots are kept, taken while CopyAttic is running and not paused.
- If you've switched off the date in screenshot names, CopyAttic can't see exactly when one was taken. It then leaves out new ones for an hour after a pause, or after an app on your list was in front, to be safe.
- They are deleted after 7 days. In Settings › Screenshots you can choose 1, 7 or 15 days, 1 or 2 months, your own number, or never. **Clear Screenshots…** removes them all at once.
- Your own files are never changed or deleted. Only CopyAttic's copy is.

## Install

1. Download `CopyAttic-1.1.0.dmg` from [Releases](https://github.com/arjinjoshi/CopyAttic/releases/latest) and open it.
2. Drag CopyAttic to Applications.
3. Open it. **macOS will say it can't check the app.** That is expected the first time, see below.
4. Follow the welcome window. It asks for clipboard access first, because nothing can be saved without it.

**Updating from an older version?** Quit CopyAttic, drag the new one to Applications and choose Replace. Your history stays.

### The warning the first time

Apple checks apps only for developers who pay for its yearly programme, and CopyAttic is a free project that isn't part of it. So macOS stops it once:

1. Close the warning. Don't move the app to the Trash.
2. Open **System Settings › Privacy & Security** and scroll down to the message about CopyAttic.
3. Click **Open Anyway** and confirm. The button is there for about an hour after you tried to open the app, so try again if you don't see it.

These are [Apple's own steps](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unidentified-developer-mh40616/mac), and Apple rightly tells people to be careful with them.

Only do this for a copy you downloaded from this page. To make sure the file is the real one, compare its checksum with the one on the release page:

```bash
shasum -a 256 ~/Downloads/CopyAttic-1.1.0.dmg
```

If you'd rather not, you can [build it yourself](#build-it-yourself) from the code here.

## Keys

| Key | What it does |
|---|---|
| ⌃⌘V | Open or close CopyAttic, from any app. You can change it |
| ↑ ↓ | Move through the list |
| ↩ | Copy the item |
| ⌥↩ | Copy it as plain text |
| ⌘1 to ⌘9 | Copy one of the first nine |
| ⇧↩ | Pick several, then copy them together or paste them one by one |
| ⇥ | Next filter |
| ⌘P | Pin or unpin |
| ⌘⌫ | Delete. ⌘Z brings it back while the message is showing |
| esc | Clear the search, then close |

Just start typing to search.

## Permissions

| macOS asks about | What it is for | Needed? |
|---|---|---|
| Clipboard | Saving what you copy | Yes, on versions of macOS that ask |
| Your screenshots folder | Noticing new screenshots. You choose it yourself, and CopyAttic can only read it | Optional |
| Accessibility | Pasting for you when you click an item | Optional |
| Input Monitoring | Noticing ⌘V while pasting one by one | Optional |

Because CopyAttic isn't registered with Apple, macOS may ask for these again after an update.

## Privacy

What you copy stays on your Mac. There is no account and no tracking, and the app doesn't have the permission it would need to use the internet. The history isn't encrypted separately, so [turn on FileVault](https://support.apple.com/guide/mac-help/mh11785/mac) if you haven't yet. More in [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md).

## Remove it

Choose **Delete Everything…** from the menu, quit CopyAttic, and move it to the Trash. To remove its settings too, delete `~/Library/Containers/io.github.arjinjoshi.CopyAttic`.

## Build it yourself

You need Xcode 26 or later. There is nothing else to install.

```bash
git clone https://github.com/arjinjoshi/CopyAttic.git
cd CopyAttic
./scripts/test.sh        # runs the tests
./scripts/build-app.sh   # makes build/CopyAttic.app
```

`Sources/CopyAtticCore` holds the history, clipboard and search code, and `Sources/CopyAttic` holds the app itself. `scripts/run-demo.sh` opens a separate demo app with made-up copies and its own private clipboard, which is what the pictures here show.

Found a fault or have an idea? [Open an issue](https://github.com/arjinjoshi/CopyAttic/issues).

## Licence

Made by **Arjin Joshi**. Free under the [MIT licence](LICENSE), with [terms and conditions](TERMS.md).

Mac and macOS are trademarks of Apple Inc. CopyAttic is an independent project and is not connected to Apple.
