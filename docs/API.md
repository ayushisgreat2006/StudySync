# StudySync API

Base URL: `https://YOUR-APP.onrender.com` (or `http://localhost:8080`).
All routes except `/health`, `/auth/register`, `/auth/login` and
`/auth/refresh` need `Authorization: Bearer <accessToken>`.

Errors look like:

```json
{ "error": { "code": "validation_error", "message": "Validation failed", "details": [] } }
```

`423 Locked` means the study minimum for today is not met yet.

## REST routes

| Method | Path | Body / query | Purpose |
|---|---|---|---|
| GET | `/health` | – | Liveness check |
| POST | `/auth/register` | email, username, displayName, password, timezone, device | Create account + first device |
| POST | `/auth/login` | email, password, device | Tokens + user |
| POST | `/auth/refresh` | refreshToken, device | Rotate tokens (reuse revokes the device) |
| POST | `/auth/logout` | – | Revoke this device |
| GET | `/auth/me` | – | Current user |
| PATCH | `/auth/me` | displayName, timezone, dailyGoalMinutes, settings | Update profile |
| PUT | `/auth/chat-password` | password, decoyPassword? | Salted chat password, separate from login |
| POST | `/auth/chat-password/verify` | password | `{ok, mode: real\|decoy}` |
| GET | `/devices` | – | Device list, marks the current one |
| POST | `/devices/push-token` | deviceId, fcmToken | Save push token |
| POST | `/devices/revoke` | deviceId | Remote logout |
| GET | `/subjects` | – | Active subjects |
| POST | `/subjects` | name, color, icon | Create (max 30) |
| PATCH | `/subjects/:id` | any field | Update |
| DELETE | `/subjects/:id` | – | Archive |
| GET | `/topics` | subjectId? | Topics + subtopics |
| POST | `/topics` | subjectId, name, parentId? | Create |
| PATCH | `/topics/:id` | name, done, order | Update or tick |
| DELETE | `/topics/:id` | – | Delete with children |
| GET | `/tasks` | dateKey? | Today's tasks (reordered) |
| POST | `/tasks` | title, subjectId? | Add task |
| PATCH | `/tasks/:id` | title, done, subjectId | Update |
| DELETE | `/tasks/:id` | – | Delete |
| POST | `/tasks/reorder` | dateKey, ids[] | Drag reorder |
| POST | `/tasks/carry-over` | – | Move yesterday's open tasks (idempotent) |
| GET | `/exams` | – | Upcoming exams with `daysLeft` |
| POST | `/exams` | title, dateKey, notes? | Create |
| PATCH | `/exams/:id` | any field | Update |
| DELETE | `/exams/:id` | – | Delete |
| GET | `/timer/active` | – | Active timer + `serverNow` |
| POST | `/timer/start` | mode, subjectId?, targetMinutes?, focusMinutes?, breakMinutes?, rounds? | Start; saves the old session first |
| POST | `/timer/pause` | – | Freeze elapsed time |
| POST | `/timer/resume` | – | Continue |
| POST | `/timer/stop` | – | Stop and write one row per local day |
| POST | `/timer/sync` | clientId, startedAtMs, endedAtMs, mode, subjectId? | Replay an offline session (dedup by clientId) |
| DELETE | `/timer/:id` | – | Discard the active timer without saving |
| GET | `/stats/summary` | – | Today, goal ring, week, subject split |
| GET | `/stats/heatmap` | days? | Daily seconds + level 0-4 |
| GET | `/stats/range` | range=week\|month\|year | Points for the bar chart |
| GET | `/stats/export.csv` | – | CSV download |
| GET | `/groups` | – | My groups |
| POST | `/groups` | name | Create, returns invite code |
| POST | `/groups/join` | inviteCode | Join |
| GET | `/groups/:id` | – | Members, today/week time, studying-now, leaderboards |
| DELETE | `/groups/:id/leave` | – | Leave |
| GET | `/pairs/me` | – | Pair, streak, minimums, lock state, pending request |
| POST | `/pairs/request` | username or email, minMinutes | Ask to pair (auto-accepts a reverse request) |
| POST | `/pairs/accept` | pairId | Accept |
| POST | `/pairs/decline` | pairId | Decline |
| POST | `/pairs/minimum` | minutes | Propose a new minimum |
| POST | `/pairs/minimum/accept` | – | Partner agrees |
| POST | `/pairs/freeze` | dateKey? | Use one streak freeze |
| DELETE | `/pairs` | – | End the pair |
| GET | `/chat/lock` | – | `{paired, unlocked, minMinutes, todaySeconds, remainingSeconds}` |
| GET | `/chat/messages` | before?, limit? | Ciphertext page for THIS device |
| POST | `/chat/messages` | clientId, kind, envelopes[], replyToId?, ttlSeconds? | Send (423 when locked) |
| PATCH | `/chat/messages/:id` | envelopes[] | Edit |
| DELETE | `/chat/messages/:id` | – | Delete for everyone (instant fan-out) |
| POST | `/chat/messages/:id/reaction` | emoji | Toggle reaction |
| POST | `/chat/messages/:id/pin` | pinned | Pin / unpin |
| GET | `/chat/pinned` | – | Pinned messages |
| POST | `/chat/read` | messageIds[] | Read receipts |
| POST | `/chat/delivered` | messageIds[] | Delivery receipts |
| GET | `/chat/search` | q | Always `supported:false` — search runs on the phone |
| POST | `/keys/bundle` | deviceId, registrationId, identityKey, signedPreKey, oneTimePreKeys | Upload public keys |
| GET | `/keys/bundles/:userId` | – | Partner bundles, one per device |
| GET | `/keys/count` | – | Remaining one-time pre-keys |
| GET | `/media/status` | – | `{enabled}` |
| POST | `/media/sign` | resourceType | Signed Cloudinary payload (`raw` only) |
| POST | `/media/destroy` | publicId | Destroy a blob of your pair |
| GET | `/calls/ice-servers` | – | Google STUN + TURN from env |
| POST | `/calls/invite` | video | REST fallback: creates a ringing call + FCM |
| GET | `/calls/:id` | – | Call status |
| POST | `/stickers/import` | setName | Static sticker IDs via the server bot |
| POST | `/stickers/file` | fileId | Static WebP bytes, up to 512 KiB |

## Socket events

Connect with:

```js
io(url, { auth: { token: accessToken, deviceId }, transports: ['websocket'] })
```

Rooms joined automatically: `user:<id>`, `device:<id>`, `pair:<id>`,
`conversation:<id>` (when an active pair exists).

### Client → server

| Event | Payload | Ack | Notes |
|---|---|---|---|
| `timer:sync` | – | `{ok, serverNow, timer}` | Call on every connect; sync the clock |
| `timer:start` | mode, subjectId, targetMinutes… | `{ok, timer, serverNow}` | Same rules as REST |
| `timer:pause` | – | `{ok, timer}` | |
| `timer:resume` | – | `{ok, timer}` | |
| `timer:stop` | – | `{ok, result}` | Writes daily rows |
| `presence:update` | showPresence | – | Broadcasts to the pair |
| `chat:join` | – | `{ok, rooms, lock}` | Refresh rooms + lock |
| `chat:send` | clientId, kind, envelopes[] | `{ok, message}` or `chat_locked` | Server enforces the lock |
| `chat:edit` | messageId, envelopes[] | `{ok}` | |
| `chat:delete` | messageId | `{ok}` | Delete for everyone |
| `chat:reaction` | messageId, emoji | `{ok}` | |
| `chat:pin` | messageId, pinned | `{ok}` | |
| `chat:read` | conversationId, messageIds[] | – | |
| `chat:delivered` | messageIds[] | – | |
| `chat:typing` | conversationId, isTyping | – | |
| `call:invite` | video | `{ok, callId, ringSeconds}` | Also sends a data-only FCM |
| `call:accept` | callId | `{ok}` | |
| `call:reject` | callId | `{ok}` | |
| `call:cancel` | callId | `{ok}` | Caller only |
| `call:offer` | callId, sdp | – | Relay only, never stored |
| `call:answer` | callId, sdp | – | Relay only |
| `call:ice` | callId, candidate | – | Relay only |
| `call:end` | callId | `{ok}` | |

### Server → client

| Event | Payload | When |
|---|---|---|
| `hello` | userId, deviceId, serverNow | On connect |
| `timer:started` / `timer:paused` / `timer:resumed` / `timer:stopped` | `{timer, serverNow}` | Every timer mutation, to all your devices |
| `stats:updated` | `{at}` | After a session is saved or synced |
| `subject:changed` / `task:changed` / `exam:changed` | `{action, id}` | Any change on any of your devices |
| `presence:updated` | userId, online / studying | Pair room |
| `pair:changed` | action, pairId | Request, accept, decline, minimum, freeze |
| `device:changed` / `device:revoked` | deviceId | Login or remote logout |
| `chat:new` | conversationId, messageId, senderId | New ciphertext arrived |
| `chat:edited` / `chat:deleted` / `chat:pinned` | messageId | Synced to all devices |
| `chat:reaction` | messageId, reactions[] | |
| `chat:read` / `chat:delivered` | userId, messageIds | |
| `chat:typing` | userId, isTyping | |
| `call:invite` | callId, callerName, video, ringSeconds | To the pair room |
| `call:accept` / `call:reject` / `call:cancel` / `call:end` | callId | Call lifecycle |
| `call:offer` / `call:answer` / `call:ice` | sdp or candidate | Relay to the other side |

## Background jobs

| Schedule | Job | Safe to repeat? |
|---|---|---|
| Every 15 min | Recompute the last 3 days of streaks for every active pair | Yes, idempotent |
| Every minute | Mark calls ringing longer than 45 s as missed | Yes |
| 22:00 daily | Streak warning push (one per user per day) | Yes |
| 03:30 daily | Stamp `expiresAt` on messages older than 30 days (TTL deletes them) | Yes |
| 04:00 daily | Delete revoked devices idle for 90 days | Yes |

Mongo TTL indexes delete messages, calls (1 day) and notifications (7 days)
automatically.
