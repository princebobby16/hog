# hog

A small, friendly task manager for Windows 11. See what's hogging your memory,
end apps safely, and free up ports and disk space. A pig floats on your desktop
and panics when memory runs low.

![The main window, with each app as a block sized by its memory use](docs/images/apps.png)

## Features

- **Apps:** see memory and CPU use as blocks or a list, with plain-English
  explanations of common programs.
- **Ending apps:** hog asks an app to close first, and only force ends it if you
  confirm. Important Windows processes are locked.
- **Ports:** type a port, such as 8080, to see what's using it and free it.
- **Focus:** tick the apps that distract you, then close them all together.
  hog remembers your list.
- **Clean up:** clear old temp files, browser caches, developer caches and
  Docker storage, and find your biggest files.
- **Floating pig:** live stats in a small window that stays on your desktop when
  you close the main one. It can also start with Windows.

![The floating pig: calm and blue, sweaty and amber, then panicked and red](docs/images/pig.png)

| Memory used | The pig is |
|---|---|
| Under 80% | Calm and blue |
| 80% to just under 90% | Sweaty and amber |
| 90% or more | Panicked and red |

## Screenshots

The numbers in these pictures are made up.

**Ports:** see what's using a port, and free it.

![The Ports screen, showing that Node.js uses port 8080](docs/images/ports.png)

**Focus:** close distracting apps together.

![The Focus screen, asking before it closes three chosen apps](docs/images/focus.png)

**Clean up:** clear caches and logs, one at a time.

![The Clean up screen, listing Docker, browser and developer caches](docs/images/clean.png)

## Build it

You need Windows and:

- [Go](https://go.dev/dl/) 1.27 or newer
- [Flutter](https://docs.flutter.dev/get-started/install/windows), with Dart
  3.10.4 or newer
- Visual Studio with **Desktop development with C++**

From this folder:

```powershell
.\build.ps1
```

If PowerShell blocks the script, use:

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

The app is `app\build\windows\x64\runner\Release\hog.exe`. Keep the whole
`Release` folder together, because hog needs the files beside it.

### Build the installer

1. Install [Inno Setup 6](https://jrsoftware.org/isinfo.php).
2. In `installer\hog.iss`, check that the `Runtime` path matches your version of
   Visual Studio.
3. Build the app, then open `hog.iss` in Inno Setup and press **Compile**.

This creates `installer\output\hog-setup.exe`. It isn't signed, so Windows may
show a warning when you run it.

## Work on it

Build the engine first, then run the app:

```powershell
.\build.ps1 -EngineOnly
cd app
flutter run -d windows
```

Run the tests from the `app` and `engine` folders:

```powershell
flutter test
```

```powershell
go test ./...
```

The engine also works on its own in a terminal. From the `engine` folder:

```powershell
go run . -sort mem -n 15
```

## How it works

| Folder | What's inside |
|---|---|
| `app` | The window and the floating pig, in Flutter |
| `engine` | Everything that reads or changes your computer, in Go |
| `installer` | The Inno Setup script |

The app starts `engine.exe` and they exchange one line of JSON per message over
stdin and stdout. There is no web server, so other programs can't connect to hog
and end your apps.

```text
{"id":1,"method":"ping"}
{"id":1,"result":"pong"}
```

## Safety

- The engine refuses to end protected Windows processes, whatever the app asks.
- Windows reuses process IDs, so hog also checks when a process started before
  ending it.
- Temp files are only deleted if the last scan found them and they are more than
  24 hours old. Files in use are skipped.
- Finding big files only looks. It never deletes them.
- Nothing is ended or deleted until you confirm.

Deleted files don't go to the Recycle Bin, and clearing Docker volumes can
delete databases, so read each question before you confirm.

## Credits

The [Geist](https://github.com/vercel/geist-font) fonts are used under the
[SIL Open Font License](app/assets/fonts/OFL.txt).
