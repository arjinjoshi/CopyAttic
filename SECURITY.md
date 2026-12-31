# Security

## Reporting a problem

Please don't open a public issue for a security problem. Use **Report a vulnerability** on the [Security tab](https://github.com/arjinjoshi/CopyAttic/security) instead, so it can be fixed before it is widely known. Say what you did, what happened, and which versions of CopyAttic and macOS you use. Please leave real clipboard contents out of the report.

Fixes are made for the latest version only.

## How CopyAttic protects your history

- App Sandbox and Hardened Runtime are on, and there is no network permission
- no code from other projects, only what comes with macOS
- the history folder and its files can only be opened by your user account
- the screenshots folder is opened only after you choose it, and only for reading. Just files that macOS itself marked as screenshots are read, and links are not followed
- copies that apps mark as private are skipped, and the mark is checked both before and after reading
- deleted data is overwritten in the database file
- images are checked for size before they are opened, so a tiny file can't unpack into something huge

## Known limits

- The history is not encrypted separately from your disk.
- An app that doesn't mark passwords as private, and isn't on your list, can't be recognised as a password app.
- CopyAttic is not notarized by Apple. Download it only from this repository's [Releases](https://github.com/arjinjoshi/CopyAttic/releases) page and compare the checksum published there.
