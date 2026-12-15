# StudySync — build progress

Last update: 2026-12-14

## Read this first

**No command in this repo was run.** This build machine has no shell: every
terminal call failed with "Bash is required but was not found on this Windows
system". So `flutter pub get`, `flutter analyze`, `flutter test`,
`flutter build apk` and `npm run build`/`npm test` have **not** been executed,
and **nothing is committed** (git also needs the shell).

What that means:

- The code was written and checked by reading, not by compiling.
- Expect a small number of analyzer or type errors on the first run.
- The commands below are the exact checks to run. Fix the first error, rerun,
  repeat. Then commit.

The repo you described (Module 1 done, partial Module 2) was **empty** on
disk. So everything here was written from scratch, including the auth and
device layer. There was nothing to audit.

## Status by phase

| Phase | Backend | Flutter | Notes |
|---|---|---|---|
| 1 Backend core, auth, devices, Render | Done | Done | Register/login/refresh rotation, device list, remote logout, `render.yaml` |
| 2 Timer + app foundation | Done | Done (core) | Server-authoritative timer, midnight split, 3 modes, stats, plan, CSV. Foreground service + home widget **not wired** (see gaps) |
| 3 Groups | Done | Done | Invite code, member time, studying-now, daily/weekly leaderboard, seed script |
| 4 Pairs, streaks, chat lock | Done | Done | Mutual minimum consent, freeze, lazy + cron streak, server-side lock (423) |
| 5 Chat | Done (relay + E2EE contract) | Text only | Send/edit/delete-for-everyone/reactions/pin/read/typing. Media and stickers: backend yes, app no. Key agreement: see gap |
| 6 Stealth flow | n/a | Done (core) | Lock icon → quote → double tap → password → lock check. Decoy password. Auto-relock |
| 7 Alarm calls | Done (backend) | Partial | Backend signalling/ICE/FCM exist. Flutter now has alarm call UI: black/white full-screen alarm screen (huge clock, "Wake up", Accept/Dismiss), outgoing "Calling..." screen, in-call screen (elapsed timer, mute/speaker/end). Local "Test alarm call" demo via the timer menu. WebRTC not wired yet (flutter_webrtc commented out). Android native alarm (full-screen intent, FCM data handling, foreground service) not implemented. |
| 8 Security, APK, tunnel | Done | Done | helmet, zod everywhere, rate limits, ownership checks, share scripts. Release APK not built here |

## Known gaps (be honest with yourself)

1. **Signal protocol is not implemented.** Chat payloads are encrypted with
   AES-256-GCM, and the key lives in the Android Keystore. The server only
   ever stores ciphertext, so the API is ready for libsignal. But there is no
   X3DH key agreement or Double Ratchet yet, which means **no forward
   secrecy** and **no key exchange between two phones**. Two devices cannot
   read each other's messages until that step is added. Do not call this
   end-to-end encrypted yet; call it "server-blind".
2. **Mobile call UI missing.** `flutter_webrtc` is in `pubspec.yaml` but not
   used. The alarm screen, ringtone, full-screen intent and ICE plumbing on
   the phone still need writing.
3. **Foreground service / live notification / home widget** are not wired.
   The timer keeps running on the server, so time is never lost, but the
   notification with live seconds is missing.
4. **Drift offline cache** is declared but not used. Only the offline timer
   queue (SharedPreferences) works.
5. **FCM** is off (`ENABLE_PUSH=false`). Needs `google-services.json` plus
   the Gradle google-services plugin. The server side is ready.
6. **Media**: the app does not compress, encrypt or upload files yet.

## How to resume

```powershell
cd C:\path\to\repo
# 1. backend
cd backend
copy .env.example .env      # then fill MONGODB_URI + JWT secrets
npm install
npm run build
npm test

# 2. app
cd ..\flutter
flutter create --platforms=android .   # only if gradlew / wrapper files are missing
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Then commit per phase:

```powershell
git add -A
git commit -m "phase 1-8: backend, app, docs, scripts"
```

## Manual QA checklist

Run these on two real phones after the backend is deployed.

- [ ] Login on 2 devices; timer on A shows on B within ~1s
- [ ] Kill app on A; timer keeps running with notification
- [ ] Subject switch saves the old session
- [ ] Midnight session splits across 2 days
- [ ] Delete on one device disappears on all instantly
- [ ] Airplane-mode start/stop syncs after reconnect
- [ ] Pair streak + server-side chat lock works
- [ ] Quote -> double tap -> password -> chat flow works
- [ ] Delete-for-everyone syncs to both users' devices
- [ ] Alarm call rings with the app closed (voice + video)
- [ ] Media encrypted: Cloudinary only holds unreadable raw blobs

Items 1, 2, 10 and 11 cannot pass until the gaps above are closed.

## Environment check results

Not run — no shell. The user must run `flutter doctor -v`, `node -v`,
`npm -v`, `git --version`, `adb devices` and report the output if something
fails.
