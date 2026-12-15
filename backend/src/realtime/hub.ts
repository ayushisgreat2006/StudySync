import type { Server } from 'socket.io';

let ioRef: Server | null = null;

export function setIo(io: Server): void {
  ioRef = io;
}

export function getIo(): Server | null {
  return ioRef;
}

export function userRoom(userId: string): string {
  return `user:${userId}`;
}

export function pairRoom(pairId: string): string {
  return `pair:${pairId}`;
}

export function conversationRoom(conversationId: string): string {
  return `conversation:${conversationId}`;
}

/** Every device of one user. */
export function emitToUser(userId: string, event: string, payload: unknown): void {
  ioRef?.to(userRoom(userId)).emit(event, payload);
}

/** Both users of a pair, all devices. */
export function emitToPair(pairId: string, event: string, payload: unknown): void {
  ioRef?.to(pairRoom(pairId)).emit(event, payload);
}

export function emitToConversation(conversationId: string, event: string, payload: unknown): void {
  ioRef?.to(conversationRoom(conversationId)).emit(event, payload);
}

export function emitToDevice(userId: string, deviceId: string, event: string, payload: unknown): void {
  ioRef?.to(userRoom(userId)).to(`device:${deviceId}`).emit(event, payload);
}

export function serverNow(): number {
  return Date.now();
}
