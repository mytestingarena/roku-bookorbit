use it or what ever you want I don't really care

# Book Orbit for Roku

Released into the public domain (see `UNLICENSE`).

A sideloadable Roku channel (BrightScript + SceneGraph) for a self-hosted
[Book Orbit](https://github.com/bookorbit/bookorbit) server. It signs in to your server,
browses your library with cover art and plays audiobooks with resume.

Built against the Book Orbit server source running at the lab (REST API under `/api/v1`).

## What it does

| Area | Behaviour |
| --- | --- |
| Sign-in | Server address + either **username/password** or a **Book Orbit API key** (`bok_...`). Entered in Settings with the Roku on-screen keyboard (works with the Roku phone app keyboard). Stored in the Roku registry. **The password is never stored** - only the revocable refresh token. |
| Library | Menu: Continue, Audiobooks, Ebooks, Comics, Everything, Search. Cover-art grid with endless paging (60 books per page), across every library the account can see. |
| Audiobooks | Plays the book's tracks as a playlist from the saved spot. Resume or start over, +30s / -15s, next/previous chapter, chapter list, sleep timer (15/30/60 min). Position is saved back to Book Orbit every 15 s, on pause, on track change and on exit, so the web/phone apps resume where the Roku stopped. |
| EPUB | Basic **plain-text** reader (HTML is reduced to text and paged). Place is remembered on the Roku only. |
| Comics (CBZ/CBR/CB7) | Simple page viewer served by the server's page endpoint. Place is remembered on the Roku only. |
| PDF / MOBI / other | Not viewable on a Roku; the detail page says so. |

## Install (sideload)

1. On the Roku: Home x3, Up x2, Right, Left, Right, Left, Right -> Developer Settings.
   Enable the installer, set a web-server password, let it reboot.
2. On a PC on the same network open `http://<roku-ip>` (user `rokudev`, the password you set).
3. Upload `bookorbit-roku-1.0.zip` and press **Install**. The channel launches.
4. First launch opens Settings: enter the server address (for example `http://192.168.1.50:3000`),
   pick the sign-in method, sign in, then choose **Done**.

## Remote keys

* Library: arrows, **OK** opens a book, **\*** opens Settings, Back from the grid goes to the menu.
* Player: **OK/Play** pause, **Left/Right** (or rewind/FF) -15 s / +30 s, **Up/Down** next/previous chapter,
  **\*** chapters and sleep timer, **Back** saves and stops.

## Authentication notes

* Password sign-in uses `POST /api/v1/auth/login` with `clientKind: "native"` and keeps the refresh token.
  Access tokens last about 15 minutes. The channel refreshes them before requests and re-checks before it
  starts a track. A long single-file audiobook can outlive one token, because the audio node keeps the
  `Authorization` header it started with. When playback errors the player refreshes the token and resumes from
  the same spot (a brief gap).
* **An API key avoids that entirely.** In Book Orbit: Settings > You > API keys, **Read and write**,
  expiry **never** (writes are needed to save listening position). Choose "API key" as the sign-in method.
* Cover images and page images need the auth header, which a Roku `Poster` can't send, so the channel
  downloads them into `tmp:/` first.

## API used

`POST /auth/login`, `POST /auth/refresh`, `GET /auth/me`, `POST /books/query`, `GET /books/:id`,
`GET /books/:id/thumbnail`, `GET /audiobooks/:id/manifest`, `GET /audiobooks/:id/assets/:assetId/content`,
`GET|PATCH /books/:id/audio-progress`, `GET /epub/:id/info`, `GET /epub/:id/file/*`,
`GET /cbz/files/:fileId/pages[/:n]`. All under `/api/v1`.

The channel changes nothing on the server except the listening position it saves (`PATCH audio-progress`).
No CORS or server setting is needed (a Roku isn't a browser).

## Not verified on a device

Compiled and linted with BrighterScript, and the HTTP/auth layer was run against a mock server in
brs-engine. It has **not** been run on a real Roku or against the live server with a login. First things
to check on the device: grid cover loading while paging, `m4b`/`ogg`/`opus` playback, resume position
accuracy for VBR mp3, and the Authorization header on streaming requests.

## Build

```
npm install
./scripts/package.sh /path/to/output   # lints, then zips manifest/source/components/images
```

Plain BrightScript, no build step beyond zipping.
