# Latent Classic

A small film camera for an iPhone 4S on iOS 6 (jailbroken). It's a cut-down sibling of Latent: the same 24 film
stocks, baked from Latent's own Swift code, printed on the 4S's GPU.

- Live viewfinder with the stock applied (LUT, halation glow, vignette, grain), tap to focus, front/back flip.
- A strip of all 24 stocks, each chip showing how it prints skin, sky, foliage, red and yellow.
- Optional orange date stamp, bottom right like a 90s compact.
- Every shot is printed at full 8 MP and saved to the Camera Roll. The camera's original JPEG stays in the app, so
  in **Roll** you can open any frame, try it on other stocks, and print it again.

Out of scope: RAW, depth/portrait, Metal, long exposures, Photographic Styles.

## How it works

| Part | Where |
|---|---|
| Stock baking (Mac) | `Tools/bake/main.swift` compiles together with Latent's `FilmStock.swift` and `LUT.swift` and calls `LUT.transform` for every cell of a 32×32×32 table. The table's input is the 4S's JPEG colour, and it follows Latent's path for JPEG sources: sRGB → linear, the stock's exposure bias, expand toward scene light, then the film curve. Output: `Resources/LUTs/<id>.lut` (raw 1024×32 RGBA) and `Resources/Stocks.plist` (grain, halation, bloom, vignette, colour chart). |
| GPU printing | `Sources/LCFilmRenderer.m`: OpenGL ES 2.0 shaders. Highlights are thresholded into a 1/8-size mask and blurred (halation and bloom), then one pass does the LUT lookup, glow, vignette and grain. |
| Full-size develop | `Sources/LCDeveloper.m`: decodes the JPEG, uploads it, and prints in strips of 256 rows into a small framebuffer, reading each strip straight into the output. Peak memory is roughly the photo twice (~65 MB for 8 MP) instead of four or five copies. Keeps EXIF and orientation. |
| Camera | `Sources/LCCameraViewController.m`: AVFoundation Photo preset, video frames go to GL through a `CVOpenGLESTextureCache`. |
| Roll | `Sources/LCRoll.m` keeps originals in `Library/LatentClassic/Roll`. On a jailbroken phone with the app in `/Applications` that's `/var/mobile/Library/LatentClassic/Roll`. |

## Building on a current Mac

Current Xcode can't target iOS 6 from its IDE, but its `clang` and `ld` still produce armv7. They just need an
SDK whose library stubs still include armv7 (iOS 10.3 or older). No Theos and no Homebrew packages needed.

1. **Get an SDK** (one time, about 56 MB):
   ```bash
   make sdk
   ```
   This takes just `iPhoneOS9.3.sdk` from github.com/theos/sdks and runs `Tools/fix-sdk.py`. The script strips the
   Intel entries from the SDK's `.tbd` stubs, because today's linker otherwise reads them as simulator libraries and
   refuses to link. The app still uses only iOS 6 APIs, and the deployment target is 6.0. The build warns
   (`-Wunguarded-availability`) if newer API slips in.
2. **Build**:
   ```bash
   make
   ```
   This gives you `build/Latent.app`: armv7, `LC_VERSION_MIN_IPHONEOS 6.0`, ad-hoc signed (SHA-1 and SHA-256 code
   directories; a jailbroken iOS 6 accepts that).
   Two things in the Makefile are needed for iOS 6 and easy to undo by accident:
   - `-marm` builds all code as ARM, not Thumb. Today's `ld` drops the Thumb bit from armv7 code pointers (the
     `LC_MAIN` entry point and Objective-C method lists), so iOS 6 jumped into Thumb code in ARM mode and crashed at
     launch with SIGILL or SIGSYS.
   - `-fno-objc-msgsend-selector-stubs` keeps message sends in the old form iOS 6's runtime expects.
3. **Re-bake the stocks** after changing them in Latent (needs `~/Developer/Cam`):
   ```bash
   make luts
   ```

## Installing on the 4S

On the phone you need **OpenSSH** (from Cydia). AppSync isn't needed, because the app goes into `/Applications`
like a Cydia app.

1. Put the phone's address in `local.mk`, which isn't committed:
   ```
   PHONE = 192.168.x.y
   ```
2. One time, make an SSH key and copy it to the phone. Old iOS 6 OpenSSH only understands RSA keys, and you'll be
   asked for the phone's root password once:
   ```bash
   ssh-keygen -t rsa -b 2048 -f ~/.ssh/id_rsa_iphone4s
   ```
   ```bash
   make copy-key
   ```
   If the root password is still the factory `alpine`, change it on the phone (`passwd` in a terminal there).
3. Install, or re-install after every change:
   ```bash
   make install
   ```
   This copies the app to `/Applications/Latent.app` and runs `uicache` so the icon appears on the home screen.

`make launch` opens the app from the Mac (through its `latentclassic://` URL). The phone has to be unlocked.

The Makefile's `SSH_OPTS` turns back on the old algorithms (`ssh-rsa`, SHA-1 key exchange, CBC ciphers) that a 2013
OpenSSH needs and a current Mac turns off by default. Only use them for the phone.

To remove the app: `ssh … root@PHONE 'rm -rf /Applications/Latent.app && su mobile -c uicache'`.

## Debugging on the phone

- Crash reports: `/var/mobile/Library/Logs/CrashReporter/LatentClassic_*.plist`.
- The app's own log: `/var/mobile/Library/LatentClassic/debug.log` (develops, stock changes, going to the
  background). It's cleared when it passes 256 KB. Jailbroken iOS 6 often has no syslog to read `NSLog` from.
- iOS kills apps that use the GPU in the background (`0xdead10cc`, "suspended with locked system files ...
  shaders.maps"). When the app leaves the screen, the camera feed stops, the GPU finishes, and queued develops wait
  until it's back (`LCDeveloper -pause/-resume`).
