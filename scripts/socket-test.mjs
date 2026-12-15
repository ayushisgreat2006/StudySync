/**
 * Socket smoke test. Fills every socket event with a valid call.
 *
 *   node scripts/socket-test.mjs <socketUrl> <email> <password>
 *
 * Example:
 *   node scripts/socket-test.mjs http://localhost:8080 me@example.com secret123
 *
 * Needs the backend running and the account already registered.
 */
import { io } from 'socket.io-client';

const [url = 'http://localhost:8080', email, password] = process.argv.slice(2);
if (!email || !password) {
  console.error('Usage: node scripts/socket-test.mjs <socketUrl> <email> <password>');
  process.exit(1);
}

const deviceId = `smoke-${Date.now()}`;

async function login() {
  const res = await fetch(`${url}/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      email,
      password,
      device: { deviceId, name: 'Socket smoke test', platform: 'node', appVersion: '1.0.0' },
    }),
  });
  if (!res.ok) throw new Error(`login failed: ${res.status} ${await res.text()}`);
  return res.json();
}

function emitAck(socket, event, payload) {
  return new Promise((resolve) => {
    const timer = setTimeout(() => resolve({ ok: false, error: { message: 'timeout' } }), 6000);
    socket.emit(event, payload, (data) => {
      clearTimeout(timer);
      resolve(data);
    });
  });
}

const { accessToken, user } = await login();

const socket = io(url, {
  transports: ['websocket'],
  auth: { token: accessToken, deviceId },
});

socket.on('connect', async () => {
  console.log('connected as', user.username);

  const sync = await emitAck(socket, 'timer:sync', {});
  console.log('timer:sync ->', sync.ok, 'serverNow', sync.serverNow);

  const started = await emitAck(socket, 'timer:start', { mode: 'stopwatch' });
  console.log('timer:start ->', started.ok, started.timer?.status);

  const paused = await emitAck(socket, 'timer:pause', {});
  console.log('timer:pause ->', paused.ok, paused.timer?.status);

  const resumed = await emitAck(socket, 'timer:resume', {});
  console.log('timer:resume ->', resumed.ok, resumed.timer?.status);

  const stopped = await emitAck(socket, 'timer:stop', {});
  console.log('timer:stop ->', stopped.ok, stopped.result?.seconds);

  const lock = await emitAck(socket, 'chat:join', {});
  console.log('chat:join ->', lock.ok, 'locked:', !lock.lock?.unlocked);

  // Chat send is expected to fail with chat_locked until the daily minimum is met.
  const chat = await emitAck(socket, 'chat:send', {
    clientId: `smoke-${Date.now()}`,
    kind: 'text',
    envelopes: [{ deviceId, ciphertext: 'dGVzdA==', iv: 'AAAAAAAAAAAAAAAA', messageType: 3 }],
  });
  console.log('chat:send ->', chat.ok ? 'sent' : chat.error?.code);

  const call = await emitAck(socket, 'call:invite', { video: false });
  console.log('call:invite ->', call.ok ? `ringing ${call.callId}` : call.error?.message);
  if (call.ok) {
    await emitAck(socket, 'call:cancel', { callId: call.callId });
    console.log('call:cancel -> sent');
  }

  socket.on('presence:updated', (p) => console.log('event presence:updated', p.userId, p.online));
  socket.on('call:invite', (p) => console.log('event call:invite', p.callId));
  socket.on('chat:new', (p) => console.log('event chat:new', p.messageId));

  await new Promise((r) => setTimeout(r, 1500));
  socket.disconnect();
  process.exit(0);
});

socket.on('connect_error', (err) => {
  console.error('connect_error:', err.message);
  process.exit(1);
});
