# Universal Classification Assistant - Windows app

A Tauri window that starts the Python backend (frozen with PyInstaller) on a private local port and
shows the app. Needs internet only for the book lookups (Open Library, LoC, Crossref, OpenAlex, Google Books).

```
backend/     the existing app (Flask + HTML/JS) + run_server.py (packaged entry point)
ui/          splash page shown while the backend starts
src-tauri/   Rust shell: starts/stops the backend, opens the window
store/       build-msix.ps1 (Store package), bump-version.py
.github/workflows/windows.yml   test -> freeze backend -> installer + MSIX
```

## One-time setup
1. Create a GitHub repo and push this folder to it.
2. Repo -> Settings -> Secrets and variables -> Actions -> **Variables**: add
   `MSIX_IDENTITY_NAME`, `MSIX_PUBLISHER`, `MSIX_PUBLISHER_DISPLAY`
   (copy exactly from Partner Center -> your app -> Product identity).
3. Actions tab -> "Windows build" -> Run workflow.

## Outputs (Actions -> the run -> Artifacts)
- `UCA-Windows-Installer`: normal installer `.exe` (per-user, no admin needed). Use this to test first.
- `UCA-Store-MSIX`: unsigned `.msix` for Partner Center (Microsoft signs it on submission).

## New version
`python store/bump-version.py 1.0.1`, commit, push (or push a `v1.0.1` tag). The Store needs a higher
version for every upload.

## Where your data lives
Local catalogue: `%APPDATA%\com.pinchezmedia254.universalclassificationassistant\local_catalogue.json`
(Store version: inside the app's package data folder). Back it up to keep your records.

## Changing the cataloguing app
Edit files in `backend/` (classifier.py, knowledge.py, app.js ...), run `python -m unittest discover -s tests`
there, commit and push - the workflow rebuilds everything.
