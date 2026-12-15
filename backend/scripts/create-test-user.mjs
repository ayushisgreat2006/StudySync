import mongoose from 'mongoose';
import argon2 from 'argon2';
import dotenv from 'dotenv';
dotenv.config();

const uri = process.env.MONGODB_URI;
await mongoose.connect(uri);

const User = mongoose.model('User', new mongoose.Schema({
  email: { type: String, required: true, unique: true, lowercase: true, trim: true },
  username: { type: String, required: true, unique: true, lowercase: true, trim: true },
  displayName: { type: String, required: true, trim: true },
  passwordHash: { type: String, required: true, select: false },
  timezone: { type: String, default: 'UTC' },
}, { timestamps: true }));

const email = 'test@test.com';
const existing = await User.findOne({ email });
if (existing) { console.log('already exists'); process.exit(0); }
const passwordHash = await argon2.hash('test123', { type: argon2.argon2id });
await User.create({ email, username: 'testuser', displayName: 'Test User', passwordHash, timezone: 'UTC' });
console.log('created test@test.com / test123');
await mongoose.disconnect();
