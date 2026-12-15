import mongoose from 'mongoose';
import { readFileSync } from 'node:fs';

const uri = process.env.MONGODB_URI;
if (!uri) throw new Error('MONGODB_URI missing');

const hash = process.argv[2];
const email = process.argv[3] || 'pokimon0000999988887777@gmail.com';
if (!hash) throw new Error('usage: node set-chat-password.mjs <argon2hash> [email]');

await mongoose.connect(uri);
const User = mongoose.model('User', new mongoose.Schema({}, { strict: false }), 'users');
const res = await User.updateOne({ email }, { $set: { 'chatPassword.hash': hash } });
console.log(JSON.stringify(res));
await mongoose.disconnect();
