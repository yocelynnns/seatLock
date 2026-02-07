// backend/server.js
require('dotenv').config();

const express = require('express');
const cors = require('cors');
const { Pool } = require('pg');

const app = express();

// -------------------- config --------------------
const PORT = process.env.PORT || 3000;
const DATABASE_URL = process.env.DATABASE_URL;
const FRONTEND_ORIGIN = process.env.FRONTEND_ORIGIN || '*';

if (!DATABASE_URL) {
  console.error('❌ Missing DATABASE_URL in environment.');
  process.exit(1);
}

const pool = new Pool({
  connectionString: DATABASE_URL,
});

// -------------------- middleware --------------------
app.use(cors({
  origin: FRONTEND_ORIGIN === '*' ? false : FRONTEND_ORIGIN,
  credentials: true,
}));
app.use(express.json());

// -------------------- helpers --------------------
async function withTx(fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (e) {
    await client.query('ROLLBACK');
    throw e;
  } finally {
    client.release();
  }
}

function badRequest(res, msg) {
  return res.status(400).json({ error: msg });
}

// =====================================================
// GET /api/events
// Used by your "System Analytics" + event list cards.
// =====================================================
app.get('/api/events', async (req, res) => {
  try {
    const sql = `
      SELECT
        e.event_id,
        e.title,
        e.start_time,
        v.name AS venue_name,

        -- COUNT PAID bookings only
        COUNT(DISTINCT b.booking_id) FILTER (WHERE b.status = 'PAID') AS booking_count,

        COALESCE(SUM(b.total_amount) FILTER (WHERE b.status = 'PAID'), 0) AS total_revenue

      FROM event e
      LEFT JOIN venue v ON v.venue_id = e.venue_id
      LEFT JOIN booking b ON b.event_id = e.event_id
      GROUP BY e.event_id, v.name
      ORDER BY e.start_time ASC;
    `;

    const { rows } = await pool.query(sql);
    return res.json(rows);
  } catch (err) {
    console.error('GET /api/events error:', err);
    return res.status(500).json({ error: 'Failed to fetch events' });
  }
});

// =====================================================
// GET /api/events/:id
// Must return ticket types with available_tickets + optional seats.
// =====================================================
app.get('/api/events/:id', async (req, res) => {
  const eventId = req.params.id;

  try {
    // 1) event core info
    const eventSql = `
      SELECT
        e.event_id,
        e.title,
        e.description,
        e.start_time,
        e.end_time,
        e.is_seated_event,
        o.name AS organizer_name,
        v.name AS venue_name
      FROM event e
      JOIN organizer o ON o.organizer_id = e.organizer_id
      JOIN venue v ON v.venue_id = e.venue_id
      WHERE e.event_id = $1
      LIMIT 1;
    `;
    const eventRes = await pool.query(eventSql, [eventId]);
    if (eventRes.rowCount === 0) {
      return res.status(404).json({ error: 'Event not found' });
    }
    const event = eventRes.rows[0];

    // 2) ticket types for this event (available_tickets = quota - sold_count)
    const ticketTypesSql = `
      SELECT
        ett.event_ticket_type_id,
        ett.ticket_type_id,
        tt.name AS ticket_type_name,
        ett.price,
        ett.quota,
        ett.sold_count,
        GREATEST(0, ett.quota - ett.sold_count) AS available_tickets
      FROM event_tickettype ett
      JOIN tickettype tt ON tt.ticket_type_id = ett.ticket_type_id
      WHERE ett.event_id = $1
      ORDER BY ett.price ASC;
    `;
    const ticketTypesRes = await pool.query(ticketTypesSql, [eventId]);

    // 3) available seats (only if seated event)
    let seats = [];
    if (event.is_seated_event) {
      const seatsSql = `
        SELECT
          ts.ticket_seat_id,
          ts.status,
          ts.held_until,
          s.section,
          s.row_number,
          s.seat_number,
          s.seat_type
        FROM ticketseat ts
        JOIN seat s ON s.seat_id = ts.seat_id
        WHERE ts.event_id = $1
          AND ts.status = 'AVAILABLE'
          AND (ts.held_until IS NULL OR ts.held_until < NOW())
        ORDER BY s.section, s.row_number, s.seat_number
        LIMIT 200;
      `;
      const seatsRes = await pool.query(seatsSql, [eventId]);
      seats = seatsRes.rows;
    }

    return res.json({
      ...event,
      ticket_types: ticketTypesRes.rows,
      available_seats: seats,
    });
  } catch (err) {
    console.error('GET /api/events/:id error:', err);
    return res.status(500).json({ error: 'Failed to fetch event details' });
  }
});

// =====================================================
// POST /api/bookings
// Body: { user_id, event_id, ticket_requests: [{ticket_type_id, quantity}] }
// Uses stored procedure create_booking_with_tickets
// =====================================================
app.post('/api/bookings', async (req, res) => {
  const { user_id, event_id, ticket_requests } = req.body;

  if (!user_id || !event_id) return badRequest(res, 'Missing user_id or event_id');
  if (!Array.isArray(ticket_requests) || ticket_requests.length === 0) {
    return badRequest(res, 'ticket_requests must be a non-empty array');
  }

  for (const tr of ticket_requests) {
    if (!tr.ticket_type_id || !tr.quantity || tr.quantity <= 0) {
      return badRequest(res, 'Each ticket request needs ticket_type_id and positive quantity');
    }
  }

  try {
    const result = await withTx(async (client) => {
      // single statement (no DO $$, no multi-command)
      const out = await client.query(
        `SELECT booking_id, total_amount, message
         FROM create_booking_with_tickets_fn($1::BIGINT, $2::BIGINT, $3::JSONB);`,
        [user_id, event_id, JSON.stringify(ticket_requests)]
      );

      const row = out.rows?.[0];
      if (!row) throw new Error('Failed to create booking');

      const bookingRow = await client.query(
        `SELECT booking_id, booking_reference, status, total_amount, created_at, expires_at, paid_at
         FROM booking
         WHERE booking_id = $1`,
        [row.booking_id]
      );

      return {
        booking: bookingRow.rows[0],
        booking_reference: bookingRow.rows[0]?.booking_reference,
        message: row.message,
      };
    });

    return res.json(result);
  } catch (err) {
    console.error('POST /api/bookings error:', err);
    return res.status(500).json({ error: err.message || 'Booking failed' });
  }
});

// =====================================================
// POST /api/bookings/:id/pay
// Body: { provider, transaction_ref, amount? }
// Inserts payment + sets booking PAID + paid_at
// =====================================================
app.post('/api/bookings/:id/pay', async (req, res) => {
  const bookingId = req.params.id;
  const { provider, transaction_ref, amount } = req.body;

  if (!provider || !transaction_ref) {
    return badRequest(res, 'Missing provider or transaction_ref');
  }

  try {
    const result = await withTx(async (client) => {
      // lock booking row
      const bRes = await client.query(
        `SELECT booking_id, status, total_amount
         FROM booking
         WHERE booking_id = $1
         FOR UPDATE`,
        [bookingId]
      );
      if (bRes.rowCount === 0) throw new Error('Booking not found');

      const booking = bRes.rows[0];

      if (booking.status === 'PAID') {
        // idempotent success
        return { ok: true, booking };
      }
      if (booking.status !== 'PENDING') {
        throw new Error(`Cannot pay booking with status ${booking.status}`);
      }

      // Insert payment (booking_id UNIQUE in schema, transaction_ref UNIQUE)
      const payAmount = amount != null ? Number(amount) : Number(booking.total_amount);

      await client.query(
        `INSERT INTO payment (booking_id, provider, transaction_ref, amount)
         VALUES ($1, $2::payment_provider, $3, $4)`,
        [bookingId, provider, transaction_ref, payAmount]
      );

      const upd = await client.query(
        `UPDATE booking
         SET status = 'PAID', paid_at = NOW()
         WHERE booking_id = $1
         RETURNING booking_id, status, total_amount, paid_at, booking_reference`,
        [bookingId]
      );

      return { ok: true, booking: upd.rows[0] };
    });

    return res.json(result);
  } catch (err) {
    console.error('POST /api/bookings/:id/pay error:', err);
    return res.status(500).json({ error: err.message || 'Payment failed' });
  }
});

// =====================================================
// Admin endpoint to expire old pending bookings
// =====================================================
app.post('/api/admin/expire-bookings', async (req, res) => {
  try {
    const { rows } = await pool.query(`
      UPDATE booking
      SET status = 'EXPIRED'
      WHERE status = 'PENDING'
        AND expires_at < NOW()
      RETURNING booking_id;
    `);

    return res.json({ expired_count: rows.length, expired_booking_ids: rows.map((r) => r.booking_id) });
  } catch (err) {
    console.error('POST /api/admin/expire-bookings error:', err);
    return res.status(500).json({ error: 'Failed to expire bookings' });
  }
});

// -------------------- health --------------------
app.get('/api/health', async (req, res) => {
  try {
    await pool.query('SELECT 1');
    res.json({ ok: true });
  } catch {
    res.status(500).json({ ok: false });
  }
});

// -------------------- start --------------------
app.listen(PORT, () => {
  console.log(`✅ SeatLock backend running on http://localhost:${PORT}`);
});
