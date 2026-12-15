import jwt from 'jsonwebtoken';
import { readFileSync } from 'node:fs';

const env = Object.fromEntries(
  readFileSync('.env', 'utf8').split(/\n/).filter(l=>l && !l.startsWith('#')).map(l=>l.split('=').map((x,i)=>i===0?x:x.trim())).map(([k,v])=>[k,v])
);

const mongoose = (await import('mongoose')).default;
await mongoose.connect(env.MONGODB_URI);
const User = mongoose.model('User', new mongoose.Schema({}, { strict: false }), 'users');
const u = await User.findOne({ email: 'pokimon0000999988887777@gmail.com' }).lean();
await mongoose.disconnect();

const token = jwt.sign({ sub: String(u._id), deviceId: 'test', jti: 'test' }, env.JWT_SECRET, { expiresIn: '1h' });

const res = await fetch('http://127.0.0.1:8080/auth/chat-password/verify', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + token },
  body: JSON.stringify({ password: 'studysync' }),
});
console.log('status', res.status);
console.log(await res.text());
