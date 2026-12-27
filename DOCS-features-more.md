# This file holds the rest of the list

You find the main list in [DOCS-features.md](DOCS-features.md).

| feature | how to reach it | expected outcome |
|---|---|---|
| open the last script | start the app with a script imported | that script's hub opens at once (the only script, if none remembered); back = library |
| import a Google Doc | library -> "Link do Google Docs" -> paste -> "Importuj link" | as above; unshared doc shows the "not shared" message (DOCS-contract.md) |
| re-import / newer parser | import the same file again, or open a script whose `meta/<id>` parserVersion is older | "Zaktualizowano parsowanie: <n> … przeniesione, <m> utraconych"; timings, recordings, grades, resume move to the new line indices |
| delete a script | library -> tile trash "Usuń" -> confirm | tile gone, with its prefs, pack, recordings, source, backups |
| only missed lines | hub "Sceny" -> "Tylko nieumiane (n)" | each line whose last first-attempt grade was ✗, with the line before it |
| pure run | rehearse a whole scene/song with every own line "Dobrze" on the first try | its tile in "Sceny"/"Piosenki" shows the "Czysty przebieg" badge (prefs `pureRuns`) |
| custom / cumulative range | "Sceny" -> "Własny zakres…" / "Narastająco…" -> pick lines | rehearsal over that range |

## The app keeps a copy

- The app saves each change to `/sdcard/Sufler` too.
- A wipe of the app leaves that folder.
- The folder holds the same flat files as the app.
- The app asks you once for the right to read all files.
- The list shows a cloud-off sign while that right is off.
- You tap the sign to ask again.
- `scripts/deploy.sh` gives the right with `appops`.
- On start, the app adds each script that it lacks.
- It adds the notes, roles, grades and the place you stopped.
- It adds the line edits, the voice pack, your takes and the old copies.
- It leaves each script that the app has as it is.
- A fresh start never wipes the copy.
- The copy also holds the Firebase key and the `relay` word.
- The app puts them back when the phone drops them.
- So you type nothing again.
- The copy holds plain text, and you took that risk.
- The app saves your sign-in to `/sdcard/kuhy-sync/login.json` too.
- Other apps of mine read the same file.
- On start, the app reads that file and puts your sign-in back.
- It puts back your `relay` word too.
- If the app cannot read that file, it asks you once for the right.

## The phone helps you when the PC fails

- On a phone with the Claude app, you still get your text.
- The sheet and the note tell you who gave it.
- [DOCS-fallback.md](DOCS-fallback.md) tells you the rest.
