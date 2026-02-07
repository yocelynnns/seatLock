-- ============================================
-- SeatLock Database Schema (PostgreSQL)
-- ============================================

-- ---------- ENUM Types ----------
DO $$ BEGIN
  CREATE TYPE booking_status AS ENUM ('PENDING', 'PAID', 'CANCELLED', 'EXPIRED');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE ticket_status AS ENUM ('ISSUED', 'CANCELLED', 'CHECKED_IN');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE seat_status AS ENUM ('AVAILABLE', 'HELD', 'SOLD', 'BLOCKED');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE payment_provider AS ENUM ('CARD', 'PAYNOW', 'CASH', 'OTHER');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- ---------- ORGANIZER ----------
CREATE TABLE IF NOT EXISTS organizer (
  organizer_id BIGSERIAL PRIMARY KEY,
  name VARCHAR(255) NOT NULL,
  email VARCHAR(255) NOT NULL UNIQUE,
  phone VARCHAR(20),
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- ---------- VENUE ----------
CREATE TABLE IF NOT EXISTS venue (
  venue_id BIGSERIAL PRIMARY KEY,
  name VARCHAR(255) NOT NULL,
  address VARCHAR(500) NOT NULL,
  city VARCHAR(100) NOT NULL,
  capacity INT CHECK (capacity > 0),
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- ---------- SEAT ----------
CREATE TABLE IF NOT EXISTS seat (
  seat_id BIGSERIAL PRIMARY KEY,
  venue_id BIGINT NOT NULL REFERENCES venue(venue_id) ON DELETE CASCADE,
  section VARCHAR(100) NOT NULL,
  row_number VARCHAR(10),
  seat_number VARCHAR(50) NOT NULL,
  seat_type VARCHAR(50) DEFAULT 'REGULAR',
  -- row_number must be part of uniqueness in real seating layouts
  CONSTRAINT uq_seat_per_venue UNIQUE (venue_id, section, row_number, seat_number)
);

-- ---------- EVENT ----------
CREATE TABLE IF NOT EXISTS event (
  event_id BIGSERIAL PRIMARY KEY,
  organizer_id BIGINT NOT NULL REFERENCES organizer(organizer_id) ON DELETE RESTRICT,
  venue_id BIGINT NOT NULL REFERENCES venue(venue_id) ON DELETE RESTRICT,
  title VARCHAR(255) NOT NULL,
  description TEXT,
  start_time TIMESTAMP NOT NULL,
  end_time TIMESTAMP,
  location_note VARCHAR(500),
  is_seated_event BOOLEAN DEFAULT TRUE,
  status VARCHAR(50) DEFAULT 'UPCOMING',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- ---------- TICKETTYPE ----------
CREATE TABLE IF NOT EXISTS tickettype (
  ticket_type_id BIGSERIAL PRIMARY KEY,
  name VARCHAR(100) NOT NULL UNIQUE,
  description VARCHAR(255),
  color_code VARCHAR(7) DEFAULT '#3B82F6'
);

-- ---------- EVENT_TICKETTYPE ----------
CREATE TABLE IF NOT EXISTS event_tickettype (
  event_ticket_type_id BIGSERIAL PRIMARY KEY,
  event_id BIGINT NOT NULL REFERENCES event(event_id) ON DELETE CASCADE,
  ticket_type_id BIGINT NOT NULL REFERENCES tickettype(ticket_type_id) ON DELETE RESTRICT,
  price NUMERIC(10,2) NOT NULL CHECK (price >= 0),
  quota INT NOT NULL CHECK (quota >= 0),
  sold_count INT DEFAULT 0 CHECK (sold_count <= quota),
  CONSTRAINT uq_event_tickettype UNIQUE (event_id, ticket_type_id)
);

-- ---------- USER ----------
CREATE TABLE IF NOT EXISTS app_user (
  user_id BIGSERIAL PRIMARY KEY,
  full_name VARCHAR(255) NOT NULL,
  email VARCHAR(255) NOT NULL UNIQUE,
  phone VARCHAR(20),
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  last_login TIMESTAMP
);

-- ---------- TICKETSEAT ----------
CREATE TABLE IF NOT EXISTS ticketseat (
  ticket_seat_id BIGSERIAL PRIMARY KEY,
  event_id BIGINT NOT NULL REFERENCES event(event_id) ON DELETE CASCADE,
  seat_id BIGINT NOT NULL REFERENCES seat(seat_id) ON DELETE RESTRICT,
  status seat_status NOT NULL DEFAULT 'AVAILABLE',
  held_until TIMESTAMP,
  CONSTRAINT uq_ticketseat UNIQUE (event_id, seat_id)
);

-- ---------- BOOKING ----------
CREATE TABLE IF NOT EXISTS booking (
  booking_id BIGSERIAL PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE RESTRICT,
  event_id BIGINT NOT NULL REFERENCES event(event_id) ON DELETE RESTRICT,
  status booking_status NOT NULL DEFAULT 'PENDING',
  total_amount NUMERIC(10,2) NOT NULL CHECK (total_amount >= 0),
  booking_reference VARCHAR(50) UNIQUE,
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMP NOT NULL DEFAULT (NOW() + INTERVAL '15 minutes'),
  paid_at TIMESTAMP,
  CHECK (expires_at > created_at)
);

-- ---------- TICKET ----------
CREATE TABLE IF NOT EXISTS ticket (
  ticket_id BIGSERIAL PRIMARY KEY,
  booking_id BIGINT NOT NULL REFERENCES booking(booking_id) ON DELETE CASCADE,
  event_ticket_type_id BIGINT NOT NULL REFERENCES event_tickettype(event_ticket_type_id) ON DELETE RESTRICT,
  ticket_seat_id BIGINT REFERENCES ticketseat(ticket_seat_id) ON DELETE RESTRICT,
  price_at_purchase NUMERIC(10,2) NOT NULL CHECK (price_at_purchase >= 0),
  status ticket_status NOT NULL DEFAULT 'ISSUED',
  ticket_number VARCHAR(50) UNIQUE,
  issued_at TIMESTAMP NOT NULL DEFAULT NOW(),
  checked_in_at TIMESTAMP,
  CONSTRAINT uq_ticket_seat UNIQUE (ticket_seat_id)
);

-- ---------- PAYMENT ----------
CREATE TABLE IF NOT EXISTS payment (
  payment_id BIGSERIAL PRIMARY KEY,
  booking_id BIGINT NOT NULL UNIQUE REFERENCES booking(booking_id) ON DELETE CASCADE,
  provider payment_provider NOT NULL,
  transaction_ref VARCHAR(255) UNIQUE,
  amount NUMERIC(10,2) NOT NULL CHECK (amount >= 0),
  status VARCHAR(50) DEFAULT 'COMPLETED',
  paid_at TIMESTAMP NOT NULL DEFAULT NOW(),
  metadata JSONB
);

-- ============================================
-- INDEXES for Performance Optimization
-- ============================================

CREATE INDEX IF NOT EXISTS idx_event_start_time ON event(start_time);
CREATE INDEX IF NOT EXISTS idx_event_organizer ON event(organizer_id);
CREATE INDEX IF NOT EXISTS idx_event_venue ON event(venue_id);
CREATE INDEX IF NOT EXISTS idx_event_status ON event(status);

CREATE INDEX IF NOT EXISTS idx_seat_venue ON seat(venue_id);
CREATE INDEX IF NOT EXISTS idx_seat_section ON seat(section);
CREATE INDEX IF NOT EXISTS idx_venue_city ON venue(city);

CREATE INDEX IF NOT EXISTS idx_booking_user ON booking(user_id);
CREATE INDEX IF NOT EXISTS idx_booking_event ON booking(event_id);
CREATE INDEX IF NOT EXISTS idx_booking_status ON booking(status);
CREATE INDEX IF NOT EXISTS idx_booking_created ON booking(created_at);
CREATE INDEX IF NOT EXISTS idx_booking_expires ON booking(expires_at);

CREATE INDEX IF NOT EXISTS idx_ticket_booking ON ticket(booking_id);
CREATE INDEX IF NOT EXISTS idx_ticket_status ON ticket(status);
CREATE INDEX IF NOT EXISTS idx_ticket_number ON ticket(ticket_number);

CREATE INDEX IF NOT EXISTS idx_ticketseat_event_status ON ticketseat(event_id, status);
CREATE INDEX IF NOT EXISTS idx_ticketseat_held_until ON ticketseat(held_until);

CREATE INDEX IF NOT EXISTS idx_event_tickettype_event ON event_tickettype(event_id);
CREATE INDEX IF NOT EXISTS idx_event_tickettype_sold ON event_tickettype(sold_count);

CREATE INDEX IF NOT EXISTS idx_payment_booking ON payment(booking_id);
CREATE INDEX IF NOT EXISTS idx_payment_provider ON payment(provider);
CREATE INDEX IF NOT EXISTS idx_payment_paid_at ON payment(paid_at);

-- ============================================
-- COMPLEX TRANSACTION: Booking Procedure
-- ============================================

CREATE OR REPLACE PROCEDURE create_booking_with_tickets(
  p_user_id BIGINT,
  p_event_id BIGINT,
  p_ticket_requests JSONB,
  OUT p_booking_id BIGINT,
  OUT p_total_amount NUMERIC(10,2),
  OUT p_message TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
  v_event_record event%ROWTYPE;
  v_ticket_request JSONB;
  v_ticket_type_id BIGINT;
  v_quantity INT;
  v_event_ticket_type_id BIGINT;
  v_price NUMERIC(10,2);
  v_quota INT;
  v_sold_count INT;
  v_ticket_seat_id BIGINT;
  v_booking_reference VARCHAR(50);
  v_expires_at TIMESTAMP;
  i INT;
BEGIN
  p_total_amount := 0;
  p_message := '';

  SELECT * INTO v_event_record FROM event WHERE event_id = p_event_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Event not found';
  END IF;

  v_booking_reference :=
    'BK-' || EXTRACT(EPOCH FROM NOW())::BIGINT || '-' || LPAD(FLOOR(RANDOM() * 10000)::TEXT, 4, '0');
  v_expires_at := NOW() + INTERVAL '15 minutes';

  INSERT INTO booking (user_id, event_id, status, total_amount, booking_reference, expires_at)
  VALUES (p_user_id, p_event_id, 'PENDING', 0, v_booking_reference, v_expires_at)
  RETURNING booking_id INTO p_booking_id;

  FOR v_ticket_request IN SELECT * FROM jsonb_array_elements(p_ticket_requests)
  LOOP
    v_ticket_type_id := (v_ticket_request->>'ticket_type_id')::BIGINT;
    v_quantity := (v_ticket_request->>'quantity')::INT;

    SELECT ett.event_ticket_type_id, ett.price, ett.quota, ett.sold_count
      INTO v_event_ticket_type_id, v_price, v_quota, v_sold_count
    FROM event_tickettype ett
    WHERE ett.event_id = p_event_id AND ett.ticket_type_id = v_ticket_type_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Ticket type % not available for this event', v_ticket_type_id;
    END IF;

    IF v_sold_count + v_quantity > v_quota THEN
      RAISE EXCEPTION 'Insufficient quota for ticket type %. Requested: %, Available: %',
        v_ticket_type_id, v_quantity, v_quota - v_sold_count;
    END IF;

    -- Reserve quota immediately (PENDING holds count)
    UPDATE event_tickettype
    SET sold_count = sold_count + v_quantity
    WHERE event_ticket_type_id = v_event_ticket_type_id;

    FOR i IN 1..v_quantity LOOP
      IF v_event_record.is_seated_event THEN
        SELECT ts.ticket_seat_id INTO v_ticket_seat_id
        FROM ticketseat ts
        WHERE ts.event_id = p_event_id
          AND ts.status = 'AVAILABLE'
          AND (ts.held_until IS NULL OR ts.held_until < NOW())
        LIMIT 1
        FOR UPDATE SKIP LOCKED;

        IF NOT FOUND THEN
          RAISE EXCEPTION 'No available seats left';
        END IF;

        UPDATE ticketseat
        SET status = 'HELD', held_until = v_expires_at
        WHERE ticket_seat_id = v_ticket_seat_id;
      ELSE
        v_ticket_seat_id := NULL;
      END IF;

      INSERT INTO ticket (
        booking_id,
        event_ticket_type_id,
        ticket_seat_id,
        price_at_purchase,
        ticket_number
      ) VALUES (
        p_booking_id,
        v_event_ticket_type_id,
        v_ticket_seat_id,
        v_price,
        'TICKET-' || EXTRACT(EPOCH FROM clock_timestamp())::BIGINT || '-' || LPAD(FLOOR(RANDOM() * 1000000)::TEXT, 6, '0')
      );
    END LOOP;

    p_total_amount := p_total_amount + (v_price * v_quantity);
  END LOOP;

  UPDATE booking
  SET total_amount = p_total_amount
  WHERE booking_id = p_booking_id;

  p_message := 'Booking created successfully. Reference: ' || v_booking_reference;
END;
$$;

-- ============================================
-- Wrapper function for Node.js (single SELECT)
-- ============================================
-- pg (node-postgres) cannot run multi-statement prepared queries like:
-- DO $$ ... $$; SELECT ...
-- This wrapper lets the backend do ONE query:
-- SELECT * FROM create_booking_with_tickets_fn(...)
CREATE OR REPLACE FUNCTION create_booking_with_tickets_fn(
  p_user_id BIGINT,
  p_event_id BIGINT,
  p_ticket_requests JSONB
)
RETURNS TABLE (
  booking_id BIGINT,
  total_amount NUMERIC(10,2),
  message TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
  v_booking_id BIGINT;
  v_total NUMERIC(10,2);
  v_msg TEXT;
BEGIN
  CALL create_booking_with_tickets(
    p_user_id,
    p_event_id,
    p_ticket_requests,
    v_booking_id,
    v_total,
    v_msg
  );

  RETURN QUERY
  SELECT v_booking_id, v_total, v_msg;
END;
$$;

-- ============================================
-- VIEWS for Reporting
-- ============================================

CREATE OR REPLACE VIEW event_dashboard AS
SELECT
  e.event_id,
  e.title,
  e.start_time,
  v.name as venue_name,
  o.name as organizer_name,
  COUNT(DISTINCT b.booking_id) as total_bookings,
  COUNT(t.ticket_id) as total_tickets_sold,
  COALESCE(SUM(b.total_amount), 0) as total_revenue,
  ROUND((COUNT(t.ticket_id) * 100.0 / NULLIF(SUM(ett.quota),0)), 2) as quota_utilization_percentage
FROM event e
LEFT JOIN venue v ON e.venue_id = v.venue_id
LEFT JOIN organizer o ON e.organizer_id = o.organizer_id
LEFT JOIN booking b ON e.event_id = b.event_id AND b.status = 'PAID'
LEFT JOIN ticket t ON b.booking_id = t.booking_id
LEFT JOIN event_tickettype ett ON e.event_id = ett.event_id
GROUP BY e.event_id, e.title, e.start_time, v.name, o.name;

CREATE OR REPLACE VIEW seat_availability AS
SELECT
  e.event_id,
  e.title,
  v.name as venue_name,
  ts.status,
  COUNT(*) as seat_count,
  ROUND((COUNT(CASE WHEN ts.status = 'AVAILABLE' THEN 1 END) * 100.0 / COUNT(*)), 2) as availability_percentage
FROM event e
JOIN venue v ON e.venue_id = v.venue_id
JOIN ticketseat ts ON e.event_id = ts.event_id
GROUP BY e.event_id, e.title, v.name, ts.status;

CREATE OR REPLACE VIEW daily_sales_report AS
SELECT
  DATE(b.paid_at) as sale_date,
  COUNT(DISTINCT b.booking_id) as transactions,
  COUNT(t.ticket_id) as tickets_sold,
  SUM(b.total_amount) as daily_revenue,
  AVG(b.total_amount) as avg_transaction_value
FROM booking b
JOIN ticket t ON b.booking_id = t.booking_id
WHERE b.status = 'PAID' AND b.paid_at IS NOT NULL
GROUP BY DATE(b.paid_at)
ORDER BY sale_date DESC;

-- ============================================
-- TRIGGERS for Data Integrity
-- ============================================

-- Update event updated_at
CREATE OR REPLACE FUNCTION update_event_timestamp()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_update_event_timestamp ON event;
CREATE TRIGGER trigger_update_event_timestamp
BEFORE UPDATE ON event
FOR EACH ROW
EXECUTE FUNCTION update_event_timestamp();

-- Release held seats when booking expires/cancelled
CREATE OR REPLACE FUNCTION release_expired_seats()
RETURNS TRIGGER AS $$
BEGIN
  IF (OLD.status = 'PENDING' AND NEW.status IN ('EXPIRED', 'CANCELLED')) THEN
    UPDATE ticketseat ts
    SET status = 'AVAILABLE', held_until = NULL
    FROM ticket t
    WHERE t.booking_id = NEW.booking_id
      AND t.ticket_seat_id = ts.ticket_seat_id
      AND ts.status = 'HELD';
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_release_expired_seats ON booking;
CREATE TRIGGER trigger_release_expired_seats
AFTER UPDATE ON booking
FOR EACH ROW
EXECUTE FUNCTION release_expired_seats();

-- Release reserved quota (sold_count) if booking is EXPIRED/CANCELLED
CREATE OR REPLACE FUNCTION release_reserved_quota()
RETURNS TRIGGER AS $$
BEGIN
  IF (OLD.status = 'PENDING' AND NEW.status IN ('EXPIRED', 'CANCELLED')) THEN
    UPDATE event_tickettype ett
    SET sold_count = GREATEST(0, sold_count - x.qty)
    FROM (
      SELECT t.event_ticket_type_id, COUNT(*)::INT AS qty
      FROM ticket t
      WHERE t.booking_id = NEW.booking_id
      GROUP BY t.event_ticket_type_id
    ) x
    WHERE ett.event_ticket_type_id = x.event_ticket_type_id;

    UPDATE ticket
    SET status = 'CANCELLED'
    WHERE booking_id = NEW.booking_id
      AND status = 'ISSUED';
  END IF;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_release_reserved_quota ON booking;
CREATE TRIGGER trigger_release_reserved_quota
AFTER UPDATE ON booking
FOR EACH ROW
EXECUTE FUNCTION release_reserved_quota();

-- NOTE:
-- Booking expiry needs an app cron or admin call to set PENDING -> EXPIRED
-- e.g. UPDATE booking SET status='EXPIRED' WHERE status='PENDING' AND expires_at < NOW();
