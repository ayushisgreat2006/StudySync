import mongoose from 'mongoose';
const uri = process.env.MONGODB_URI;
await mongoose.connect(uri);
const User = mongoose.model('User', new mongoose.Schema({}, { strict: false }), 'users');
const u = await User.findOne({ email: 'pokimon0000999988887777@gmail.com' }).select('+chatPassword').lean();
console.log(JSON.stringify(u?.chatPassword));
await mongoose.disconnect();
