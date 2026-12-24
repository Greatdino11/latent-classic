# Latent Classic

A film camera for the iPhone 4S. It runs on a phone from 2011 with iOS 6, and it's built with the Mac tools of 2026.

![One rainy street photo from an iPhone 4S, next to the same photo printed on 24 film stocks, from warm Honey to black and white Press.](docs/films.jpg)

<sub>A photo from the phone, printed on all 24 films by the app's own code running in the iOS Simulator.</sub>

This is the small sibling of [Latent](https://github.com/Greatdino11/Latent), my film camera for modern iPhones. You choose one of 24 films, see it live in the viewfinder, and every photo is printed at the full 8 megapixels. The original stays in the app, so you can print it again on another film.

It's written in Objective-C with OpenGL ES 2.0, in about 1,500 lines, and I tested it on a jailbroken iPhone 4S with iOS 6.1.3.

## Building for iOS 6 in 2026

Xcode stopped supporting iOS 6 long ago, but its compiler can still make code for the 4S's processor. Getting that code to run took three fixes:

| Problem | Cause | Fix |
|---|---|---|
| The app wouldn't link | The linker mistook the old SDK's library files for simulator ones, because they also list Intel | [`fix-sdk.py`](Tools/fix-sdk.py) removes the Intel entries |
| It crashed the moment it opened | The linker marks some code addresses wrongly (below) | Build everything as ARM code, never Thumb |
| iOS killed it when you left the app | It was still using the graphics chip in the background | Stop the camera, let the chip finish, and hold queued prints until you return |

**The crash was the hard one.** The 4S's processor has two instruction sets, ARM and Thumb, and the last bit of a code address says which one to use. Today's linker leaves that bit out. Here's a small Thumb function built with Xcode 27.3:

```
00008004 [Thumb] _target        the function
0000c0a4 _pointer: 00008004     the stored address, which should be 00008005
```

So the phone read Thumb code as ARM code and stopped at an illegal instruction. I first fixed only the app's starting point. It crashed again, because Objective-C's method lists hold the same kind of address. Building everything as ARM avoids the problem, and `make check-binary` now fails if any Thumb code gets in.

## How a photo becomes a print

```mermaid
flowchart LR
    A["Latent's film code<br/>(Swift, on a Mac)"] -->|"worked out<br/>ahead of time"| B["24 color tables<br/>128 KB each"]
    C["8 MP photo"] --> D["Glow around<br/>highlights"]
    B --> E["Color, vignette<br/>and grain"]
    D --> E
    E -->|"256 rows<br/>at a time"| F["Finished print"]
```

- **The films are the same as Latent's.** The phone doesn't have to calculate a film's color. A Mac tool compiles Latent's own Swift code and saves the answers as tables ([`Tools/bake`](Tools/bake/main.swift)).
- **Memory is tight.** An 8 MP photo takes 32 MB once it's opened, and the 4S has 512 MB for everything. The app prints in strips of 256 rows, straight into the finished picture, so it needs about two copies of the photo in memory instead of four or five ([`LCDeveloper.m`](Sources/LCDeveloper.m)).
- **The viewfinder uses the same shaders** with simpler grain, to keep up with live video ([`LCFilmRenderer.m`](Sources/LCFilmRenderer.m)).

## Checking the prints

`make test` runs the app's printing code in the iOS Simulator and compares it with the film tables:

- Seven colors on all 24 films match the film's table to within 4 of 255 levels, or a little more next to pure white, where grain can only darken.
- In a full 8 MP print, every strip lands in the right place.
- The photo's orientation and the film's name are saved in the file.

The camera and the screens aren't covered. I tested those by hand on the phone.

## Build it

You need a Mac with Xcode. The first command downloads an old iOS SDK (56 MB) from [theos/sdks](https://github.com/theos/sdks).

```bash
make sdk
make
```

To run the checks, start any iPhone simulator, then:

```bash
make test
```

`make prints PHOTO=photo.jpg OUT=folder` prints one of your own photos on every film.

<details>
<summary><b>Install it on an iPhone 4S</b></summary>

The phone has to be jailbroken, with **OpenSSH** from Cydia. AppSync isn't needed, because the app goes into `/Applications` like a Cydia app.

1. If you never changed the phone's root password, do that first (`passwd` in a terminal on the phone). Every jailbroken iPhone starts with the same one.
2. Put the phone's address in a file named `local.mk`, which git ignores:
   ```
   PHONE = 192.168.x.y
   ```
3. Make a key and copy it to the phone. OpenSSH on iOS 6 only understands RSA keys.
   ```bash
   ssh-keygen -t rsa -b 2048 -f ~/.ssh/id_rsa_iphone4s
   ```
   ```bash
   make copy-key
   ```
4. Install the app, and again after every change:
   ```bash
   make install
   ```

`make launch` opens the app from the Mac while the phone is unlocked. The Makefile turns old SSH algorithms back on for this one connection, because the phone's 2013 OpenSSH needs them. Don't use those settings for anything else.

</details>

<details>
<summary><b>Debugging on the phone</b></summary>

- Crash reports: `/var/mobile/Library/Logs/CrashReporter/LatentClassic_*.plist`
- The app's log: `/var/mobile/Library/LatentClassic/debug.log`. iOS 6 often has no system log to read, so the app keeps its own.
- Original photos: `/var/mobile/Library/LatentClassic/Roll`
- `0xdead10cc` in a crash report means iOS suspended the app while it still held a system file, here the graphics chip's shader cache.

</details>

<details>
<summary><b>What's in this repository</b></summary>

| Path | What's there |
|---|---|
| `Sources/` | The app: camera, viewfinder, roll and printing |
| `Resources/LUTs/`, `Stocks.plist` | The 24 films |
| `Tools/bake.sh` | Rebuilds the films from Latent's code: `make luts LATENT=path/to/Latent` |
| `Tools/simprint/` | Runs the printing code in the simulator, for tests and sample prints |
| `Tools/fix-sdk.py` | Makes the old SDK work with today's linker |

Latent has since gained three films (Physical Gold, Street and Memory) that need more than one table, so they aren't here.

</details>

## Credits

I built Latent Classic with Claude (Anthropic) as a coding partner. Commits it helped with list it as co-author.
