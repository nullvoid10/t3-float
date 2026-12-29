# T3 Float

A small always-on-top tab for macOS that shows what [T3 Code](https://github.com/pingdotgg/t3code) is doing while you do something else.
Unofficial, not made by the T3 Code team.

![Preview](docs/preview.png)

https://github.com/user-attachments/assets/779f9610-bc8e-467e-974b-0e1c69a60aad

- The tab counts threads that need you, failed, are working, or are done.
- Click it for the full list. Click a thread to open it in T3 Code.
- Drag it anywhere; it snaps to the nearest side of that screen.
- When a thread finishes or needs you, a label slides out for a few seconds.
- Right-click for the chime, opening at login, and quitting.

"Done" means finished and not opened yet, the same as the unread mark in T3 Code's sidebar.

## Build

Needs macOS 15 or later, Xcode with Swift 6, and T3 Code on the same Mac.

```sh
git clone https://github.com/nullvoid10/t3-float.git
cd t3-float
./build.sh --install
```

`./build.sh --install` builds the app, puts it in `~/Applications` and opens it. `swift test` runs
the tests. `T3_FLOAT_DEMO=list "dist/T3 Float.app/Contents/MacOS/T3 Float"` shows made-up threads
(also `busy`, `finish`, `quiet`, `closed`).

## How it connects

It follows the T3 Code server on this Mac (`~/.t3/userdata/server-runtime.json`) with a read-only
session made by `t3 auth session issue --scope orchestration:read`, saved in
`~/Library/Application Support/T3 Float/`. Revoke it in T3 Code under Settings → Sharing & access.
The status rules in `Sources/FloatCore` follow T3 Code's `threadStatus.ts` and `models.ts`.
