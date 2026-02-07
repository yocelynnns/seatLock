// Redis-based seat locking mechanism (fixed: no bogus TTL cleanup, no KEYS)
const redis = require('redis');

class SeatLockManager {
  constructor() {
    this.client = redis.createClient({
      url: process.env.REDIS_URL || 'redis://localhost:6379',
    });

    this.client.on('error', (err) => {
      console.error('Redis Seat Lock Error:', err);
    });

    this.lockDuration = 300; // 5 minutes in seconds
  }

  async connect() {
    if (!this.client.isOpen) await this.client.connect();
  }

  getSeatLockKey(eventId, seatId) {
    return `seat_lock:${eventId}:${seatId}`;
  }

  getAvailabilityKey(eventId) {
    return `event_availability:${eventId}`;
  }

  async lockSeat(eventId, seatId, userId) {
    const key = this.getSeatLockKey(eventId, seatId);
    const lockData = JSON.stringify({
      userId,
      lockedAt: new Date().toISOString(),
      expiresAt: new Date(Date.now() + this.lockDuration * 1000).toISOString(),
    });

    try {
      const result = await this.client.set(key, lockData, {
        NX: true,
        EX: this.lockDuration,
      });

      if (result === 'OK') {
        await this.client.del(this.getAvailabilityKey(eventId));
        return true;
      }
      return false;
    } catch (error) {
      console.error('Error locking seat:', error);
      return false;
    }
  }

  async unlockSeat(eventId, seatId) {
    const key = this.getSeatLockKey(eventId, seatId);

    try {
      await this.client.del(key);
      await this.client.del(this.getAvailabilityKey(eventId));
      return true;
    } catch (error) {
      console.error('Error unlocking seat:', error);
      return false;
    }
  }

  async isSeatLocked(eventId, seatId) {
    const key = this.getSeatLockKey(eventId, seatId);

    try {
      const data = await this.client.get(key);
      if (!data) return { locked: false };

      const lockInfo = JSON.parse(data);
      return {
        locked: true,
        userId: lockInfo.userId,
        lockedAt: lockInfo.lockedAt,
        expiresAt: lockInfo.expiresAt,
      };
    } catch (error) {
      console.error('Error checking seat lock:', error);
      return { locked: false };
    }
  }

  // FIX: use SCAN instead of KEYS
  async getLockedSeats(eventId) {
    try {
      const pattern = this.getSeatLockKey(eventId, '*');
      const lockedSeats = [];

      for await (const key of this.client.scanIterator({ MATCH: pattern, COUNT: 200 })) {
        const data = await this.client.get(key);
        if (!data) continue;

        const lockInfo = JSON.parse(data);
        const parts = key.split(':'); // seat_lock:<eventId>:<seatId>
        const seatId = parts[2];

        lockedSeats.push({
          seatId: parseInt(seatId, 10),
          userId: lockInfo.userId,
          lockedAt: lockInfo.lockedAt,
          expiresAt: lockInfo.expiresAt,
        });
      }

      return lockedSeats;
    } catch (error) {
      console.error('Error getting locked seats:', error);
      return [];
    }
  }

  async cacheEventAvailability(eventId, availableSeats) {
    const key = this.getAvailabilityKey(eventId);

    try {
      await this.client.setEx(key, 30, JSON.stringify(availableSeats));
      return true;
    } catch (error) {
      console.error('Error caching availability:', error);
      return false;
    }
  }

  async getCachedAvailability(eventId) {
    const key = this.getAvailabilityKey(eventId);

    try {
      const data = await this.client.get(key);
      return data ? JSON.parse(data) : null;
    } catch (error) {
      console.error('Error getting cached availability:', error);
      return null;
    }
  }

  async clearAllLocksForEvent(eventId) {
    try {
      const pattern = this.getSeatLockKey(eventId, '*');
      let count = 0;

      for await (const key of this.client.scanIterator({ MATCH: pattern, COUNT: 200 })) {
        await this.client.del(key);
        count++;
      }

      await this.client.del(this.getAvailabilityKey(eventId));
      return count;
    } catch (error) {
      console.error('Error clearing event locks:', error);
      return 0;
    }
  }

  async getLockStatistics() {
    try {
      const pattern = 'seat_lock:*:*';
      const stats = {
        totalLocks: 0,
        locksByEvent: {},
        recentLocks: [],
      };

      for await (const key of this.client.scanIterator({ MATCH: pattern, COUNT: 200 })) {
        stats.totalLocks++;

        const parts = key.split(':');
        if (parts.length !== 3) continue;

        const eventId = parts[1];
        stats.locksByEvent[eventId] = (stats.locksByEvent[eventId] || 0) + 1;

        if (stats.recentLocks.length < 10) {
          const data = await this.client.get(key);
          if (data) {
            const lockInfo = JSON.parse(data);
            stats.recentLocks.push({
              eventId,
              seatId: parts[2],
              userId: lockInfo.userId,
              lockedAt: lockInfo.lockedAt,
              expiresAt: lockInfo.expiresAt,
            });
          }
        }
      }

      return stats;
    } catch (error) {
      console.error('Error getting lock statistics:', error);
      return { totalLocks: 0, locksByEvent: {}, recentLocks: [] };
    }
  }

  async disconnect() {
    if (this.client.isOpen) await this.client.quit();
  }
}

let seatLockManager = null;

function getSeatLockManager() {
  if (!seatLockManager) seatLockManager = new SeatLockManager();
  return seatLockManager;
}

module.exports = {
  SeatLockManager,
  getSeatLockManager,
};
