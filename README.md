# StudySync

A YPT-style study timer for Android, plus a hidden, server-blind chat for two
paired users. The home screen tracks today's study time by subject. Tap a
subject to start or pause it. The timer menu has an Appearance setting for
system, light and dark mode.

### Rolling out chat and partner alarms

Deploy the backend first, then update both phones. Each partner needs to open
unlocked chat once to register a public key. New text messages use a NaCl box
per registered device. Older messages still need the original local key.
The key directory is trusted. There is no independent identity verification
or forward secrecy.

Tap the alarm icon in Pair or the chat header to alert your partner. The
sender can cancel. The recipient can dismiss the glowing, ringing alert.
It expires after 45 seconds. Both devices need internet. No audio session,
microphone permission or TURN provider is required. For the
closed-app test configure Firebase below and allow notifications. Android
may display a heads-up notification instead of opening the full-screen UI.
Verify incoming alarms with the second device unlocked, locked and offline.
A force-stopped app cannot receive alarms until reopened.

### Gestures, attachments and stickers

- Swipe horizontally between main tabs or use the bottom bar. The timer's
  Subjects and To-do area keeps its own horizontal paging.
- Swipe a message right to reply, double-tap to toggle a heart or hold to
  choose a reaction. The system motion setting controls transitions.
- Tap + to pick a photo, video, audio clip or document under 10 MB. Confirm
  before sending. Files are encrypted locally with AES-GCM, uploaded as raw
  ciphertext and referenced inside the encrypted device boxes. The recipient
  taps to download and verify the file. Images open in the app. Other files
  open in an Android viewer chosen by the user. Decrypted copies for external
  viewing use the private app cache and are cleaned on a later launch after
  an hour. Opening an external viewer locks the chat. Set a Cloudinary
  retention policy because chat deletion does not purge remote uploads.
- Tap the smiley, then Create to turn an image into a compressed static WebP
  sticker. Tap to send or hold to remove. The device stores up to 24 custom
  stickers per account. The Emoji tab inserts an emoji at the cursor.
- Use the import button to add Telegram pack names or addstickers links.
  Scroll horizontally between packs or vertically through all stickers.
  Reimport an old mixed pack to include its previously skipped animations.
  Each pack supports up to 120 stickers. Update both phones before sending.
- Imported WebP, TGS and WebM stickers travel as encrypted Telegram file
  references. On a cache miss the phone requests the file ID from the
  authenticated backend, so the backend can see which art it fetches.
  Set TELEGRAM_BOT_TOKEN on the server. The backend converts VP9 video to
  looping WebP with its packaged FFmpeg and expands TGS for Lottie playback.
  Cloudinary is optional for stickers.
- Double-tap the Focus quote to set up a separate chat password. In the chat
  menu, use Change chat password with the current password, or Edit profile
  for your display name. The login password stays unchanged.
- Under Set alarm tone, choose Alarm name to customize the local label
  displayed alongside the time on this phone and its lock screen.

- `backend/` — Node 20 + TypeScript, Express, Socket.IO, Mongoose on MongoDB Atlas M0, deployed on Render free.
- `flutter/` — Flutter app, Material 3, Riverpod, go_router, Dio, socket_io_client.
- `scripts/` — PowerShell helpers (APK share over a tunnel, socket smoke test).
- `docs/` — Postman collection and the REST/socket table.

> Read `PROGRESS.md` first. It lists exactly what is finished and what is not.

---

## 1. Run the backend on your PC

```powershell
cd backend
Copy-Item .env.example .env
notepad .env          # set MONGODB_URI, JWT_SECRET, JWT_REFRESH_SECRET
npm install
npm run build
npm test
npm run dev
```

Check it: open http://localhost:8080/health — you should see `{"ok":true,...}`.

Optional dummy data for groups:

```powershell
# in backend\.env set ENABLE_DUMMY_DATA=true first
npm run seed
```

---

## 2. Deploy on Render in 10 steps

1. Push this repo to GitHub (private is fine).
2. Go to https://dashboard.render.com and sign in with GitHub.
3. Click **New +** → **Web Service**.
4. Pick your repository.
5. Settings:
   - Root directory: `backend`
   - Runtime: **Node**
   - Build command: `npm ci && npm run build`
   - Start command: `npm start`
   - Instance type: **Free**
6. Add environment variables (Environment tab):
   `MONGODB_URI`, `JWT_SECRET`, `JWT_REFRESH_SECRET`, `CORS_ORIGIN=*`,
   plus the optional ones from the table below.
7. Create the MongoDB Atlas M0 cluster at https://cloud.mongodb.com, make a
   database user, and allow access from anywhere (`0.0.0.0/0` — M0 only).
   Copy the connection string into `MONGODB_URI`. Keep `/studysync` in the path.
8. Click **Create Web Service** and wait for "Live".
9. Open `https://YOUR-APP.onrender.com/health`. It must answer `ok: true`.
10. Use that https URL as `API_BASE_URL` and `SOCKET_URL` in the app.

The free instance sleeps after ~15 minutes of no traffic. The first request
then takes ~30 s. The app reconnects on its own; the timer is stored in Mongo,
so no time is lost.

---

## 3. Where each external key goes

Never commit secrets. Real values go in `backend/.env` on your PC and in the
Render Environment tab. That file is git-ignored.

| Service | Where to get it | Where it goes |
|---|---|---|
| MongoDB Atlas M0 | cloud.mongodb.com → Connect → Drivers | `MONGODB_URI` |
| JWT secrets | any long random string (`openssl rand -hex 32`) | `JWT_SECRET`, `JWT_REFRESH_SECRET` |
| Firebase service account | console.firebase.google.com → Project settings → Service accounts → Generate new private key | Paste the **whole JSON on one line** into `FCM_SERVICE_ACCOUNT_JSON` |
| Firebase Android config | same console → Project settings → Your apps → Android → `google-services.json` | Save as `flutter/android/app/google-services.json`. Not committed. |
| Cloudinary | cloudinary.com → Dashboard → Account details | `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, `CLOUDINARY_API_SECRET`, and set `ENABLE_MEDIA=true` |
| Telegram sticker bot token | @BotFather → your own bot → API token | Set `TELEGRAM_BOT_TOKEN` in the backend environment only. |


Firebase is optional. With `FCM_SERVICE_ACCOUNT_JSON` empty, the server runs
and logs `[fcm] disabled`. Gradle includes Firebase Messaging only if the
Android config file exists at build time. Use the same Firebase project
for both clients and the backend. Allow notifications and full-screen
incoming calls in Android settings where available.

---

## 4. Run the app on your phone from Windows (USB + adb)

### a. Check the tools

```powershell
flutter doctor -v
node -v
npm -v
git --version
adb devices
```

`adb devices` must list your phone with the word `device`. If it says
`unauthorized`, accept the USB debugging prompt on the phone.

### b. Use your PC's LAN IP (phone and PC on the same Wi-Fi)

```powershell
ipconfig            # find IPv4 Address, e.g. 192.168.1.20
Test-NetConnection 192.168.1.20 -Port 8080
```

Then, from `flutter\`:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8080 --dart-define=SOCKET_URL=http://192.168.1.20:8080
```

If it cannot connect, allow Node through the Windows firewall:

```powershell
New-NetFirewallRule -DisplayName "StudySync 8080" -Direction Inbound -LocalPort 8080 -Protocol TCP -Action Allow
```

### c. Or use adb reverse (no LAN needed, USB only)

```powershell
adb reverse tcp:8080 tcp:8080
flutter run --dart-define=API_BASE_URL=http://localhost:8080 --dart-define=SOCKET_URL=http://localhost:8080
```

`adb reverse` must be re-run after the phone reboots or the cable is pulled.

### d. Point at Render instead

```powershell
flutter run --dart-define=API_BASE_URL=https://YOUR-APP.onrender.com --dart-define=SOCKET_URL=https://YOUR-APP.onrender.com
```

---

## 5. Build the release APK and share it

### a. Create the keystore once (PowerShell)

```powershell
New-Item -ItemType Directory -Force -Path "$env:USERPROFILE\studysync-keys"
keytool -genkey -v -keystore "$env:USERPROFILE\studysync-keys\studysync.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias studysync
```

`keytool` is part of the JDK that ships with Android Studio. If it is not
found, use the full path, for example
`& "$env:JAVA_HOME\bin\keytool.exe" -genkey ...`.

### b. Tell Gradle about it

```powershell
Copy-Item flutter\android\key.properties.example flutter\android\key.properties
notepad flutter\android\key.properties
```

Fill in the three passwords and the full `storeFile` path with forward
slashes, e.g. `C:/Users/You/studysync-keys/studysync.jks`.

Both `key.properties` and `*.jks` are git-ignored.

### c. Build

```powershell
cd flutter
flutter build apk --release --split-per-abi
```

Output: `flutter\build\app\outputs\flutter-apk\app-release.apk`
(or `app-arm64-v8a-release.apk` when split per ABI).

### d. Share it over a temporary link

```powershell
# one time: install cloudflared
winget install --id Cloudflare.cloudflared

cd ..   # repo root
powershell -ExecutionPolicy Bypass -File .\scripts\share-apk.ps1
```

The script copies the APK to `.\share\studysync.apk`, starts a static server
on port 8000, opens a Cloudflare quick tunnel and prints
`https://xxxx.trycloudflare.com/studysync.apk`.

The link is **temporary**. It changes every run. Your PC must stay on, awake
and online. The backend itself stays on Render, so the app keeps working after
you close the share.

---

## 6. Troubleshooting (Windows)

| Problem | Fix |
|---|---|
| `flutter` is not recognized | Add `C:\path\to\flutter\bin` to PATH, close and reopen PowerShell. |
| `keytool` is not recognized | Use Android Studio's JBR: `& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" ...` |
| `flutter doctor` says Android licenses not accepted | Run `flutter doctor --android-licenses` and accept all. |
| `adb` is not recognized | Use `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`, or add that folder to PATH. |
| `adb devices` is empty | Enable Developer options and USB debugging, use a data cable, accept the RSA prompt, try `adb kill-server` then `adb devices`. |
| App says "Cannot reach the server" | Phone and PC on the same Wi-Fi, correct LAN IP, firewall rule added, backend running on `0.0.0.0:8080`. |
| Socket connects, then drops | The free Render instance slept or the phone changed network. The app reconnects; pull to refresh. |
| `google-services.json is missing` | Use the Android config from the same Firebase project, or omit it for foreground alarms only. |
| Gradle needs java 17 | In Android Studio: Settings → Build → Gradle → Gradle JDK → 17. |

---

## 7. Documentation

- `docs/API.md` — every REST route and socket event in one table.
- `docs/StudySync.postman_collection.json` — import into Postman, run Auth → Login, the token is saved for you.
- `scripts/socket-test.mjs` — `node scripts/socket-test.mjs http://localhost:8080 you@example.com password123`

## 8. Design rules used

- Server-authoritative timer: only `startedAt` and `accumulatedMs` are stored. Elapsed is `serverNow - startedAt`. No tick loops on the server.
- One active timer per user, enforced by a unique partial index.
- Midnight-spanning sessions split into one row per local day.
- Streaks are idempotent: computed lazily on request and by cron every 15 minutes.
- Chat lock is checked on the server for both REST and sockets. HTTP 423 = locked.
- The server never stores plaintext, media, or tokens in logs.
