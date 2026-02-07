-- ============================================
-- Sample Data for SeatLock Database
-- ============================================

TRUNCATE TABLE organizer, venue, seat, event, tickettype,
          event_tickettype, app_user, ticketseat,
          booking, ticket, payment
RESTART IDENTITY CASCADE;

-- ---------- ORGANIZERS ----------
INSERT INTO organizer (name, email, phone) VALUES
('Tech Conference Singapore', 'info@techconf.sg', '+65 6123 4567'),
('National University Arts Club', 'arts@nus.edu.sg', '+65 6234 5678'),
('Community Music Festival', 'music@communityfest.sg', '+65 6345 6789');

-- ---------- VENUES ----------
INSERT INTO venue (name, address, city, capacity) VALUES
('Singapore Expo Hall 1', '1 Expo Drive, #01-01', 'Singapore', 5000),
('NUS University Hall', '21 Lower Kent Ridge Road', 'Singapore', 1200),
('The Star Theatre', '1 Vista Exchange Green', 'Singapore', 5000),
('Esplanade Concert Hall', '1 Esplanade Drive', 'Singapore', 1600);

-- ---------- SEATS ----------
-- Venue 1: Singapore Expo Hall 1
INSERT INTO seat (venue_id, section, row_number, seat_number, seat_type)
SELECT 1, 'A', 'ROW' || n, n::VARCHAR,
       CASE WHEN n <= 20 THEN 'VIP' ELSE 'REGULAR' END
FROM generate_series(1, 100) n;

INSERT INTO seat (venue_id, section, row_number, seat_number, seat_type)
SELECT 1, 'B', 'ROW' || n, (n)::VARCHAR, 'REGULAR'
FROM generate_series(1, 100) n;

-- Venue 2: NUS University Hall
INSERT INTO seat (venue_id, section, row_number, seat_number, seat_type)
SELECT 2, 'MAIN', 'R' || LPAD(n::VARCHAR, 3, '0'), n::VARCHAR, 'REGULAR'
FROM generate_series(1, 300) n;

-- ---------- TICKET TYPES ----------
INSERT INTO tickettype (name, description, color_code) VALUES
('Early Bird', 'Early bird discount tickets', '#10B981'),
('Standard', 'Regular admission tickets', '#3B82F6'),
('VIP', 'VIP access with premium benefits', '#F59E0B'),
('Student', 'Discounted tickets for students', '#8B5CF6'),
('Group', 'Group tickets (min 5 persons)', '#EC4899');

-- ---------- EVENTS ----------
INSERT INTO event (organizer_id, venue_id, title, description, start_time, end_time, is_seated_event) VALUES
(1, 1, 'AI & Machine Learning Conference 2025',
 'Join industry leaders discussing the future of AI',
 '2025-03-15 09:00:00', '2025-03-15 18:00:00', TRUE),

(2, 2, 'NUS Annual Arts Festival',
 'Celebration of student arts and performances',
 '2025-04-20 19:00:00', '2025-04-20 22:00:00', TRUE),

(3, 4, 'Singapore Community Music Festival',
 'Featuring local bands and international artists',
 '2025-05-10 17:00:00', '2025-05-10 23:00:00', FALSE);

-- ---------- EVENT TICKET TYPES ----------
-- Event 1: AI Conference
INSERT INTO event_tickettype (event_id, ticket_type_id, price, quota) VALUES
(1, 1, 299.00, 100),
(1, 2, 399.00, 300),
(1, 3, 799.00, 50),
(1, 4, 199.00, 100);

-- Event 2: Arts Festival
INSERT INTO event_tickettype (event_id, ticket_type_id, price, quota) VALUES
(2, 2, 25.00, 500),
(2, 4, 15.00, 200);

-- Event 3: Music Festival (non-seated)
INSERT INTO event_tickettype (event_id, ticket_type_id, price, quota) VALUES
(3, 2, 88.00, 1000),
(3, 5, 350.00, 50);

-- ---------- USERS ----------
INSERT INTO app_user (full_name, email, phone) VALUES
('John Tan', 'john.tan@email.com', '+65 9123 4567'),
('Sarah Lim', 'sarah.lim@email.com', '+65 9234 5678'),
('David Wong', 'david.wong@email.com', '+65 9345 6789'),
('Mei Chen', 'mei.chen@email.com', '+65 9456 7890'),
('Alex Koh', 'alex.koh@email.com', '+65 9567 8901');

-- ---------- TICKET SEATS ----------
-- Create ticket seats for seated events only
INSERT INTO ticketseat (event_id, seat_id, status)
SELECT 1, s.seat_id, 'AVAILABLE'
FROM seat s
WHERE s.venue_id = (SELECT venue_id FROM event WHERE event_id = 1);

INSERT INTO ticketseat (event_id, seat_id, status)
SELECT 2, s.seat_id, 'AVAILABLE'
FROM seat s
WHERE s.venue_id = (SELECT venue_id FROM event WHERE event_id = 2);

-- ---------- SAMPLE BOOKINGS ----------
-- Booking 1: John buys 2 Standard tickets for AI Conference
DO $$
DECLARE
  v_booking_id BIGINT;
  v_total_amount NUMERIC(10,2);
  v_message TEXT;
BEGIN
  CALL create_booking_with_tickets(
    1,
    1,
    '[{"ticket_type_id": 2, "quantity": 2}]'::JSONB,
    v_booking_id,
    v_total_amount,
    v_message
  );

  INSERT INTO payment (booking_id, provider, transaction_ref, amount)
  VALUES (
    v_booking_id,
    'CARD',
    'PAY-' || EXTRACT(EPOCH FROM clock_timestamp())::BIGINT
          || '-' || LPAD(FLOOR(RANDOM() * 1000000)::TEXT, 6, '0'),
    v_total_amount
  );

  UPDATE booking
  SET status = 'PAID', paid_at = NOW()
  WHERE booking_id = v_booking_id;
END $$;

-- Booking 2: Sarah buys 1 VIP ticket for AI Conference
DO $$
DECLARE
  v_booking_id BIGINT;
  v_total_amount NUMERIC(10,2);
  v_message TEXT;
BEGIN
  CALL create_booking_with_tickets(
    2,
    1,
    '[{"ticket_type_id": 3, "quantity": 1}]'::JSONB,
    v_booking_id,
    v_total_amount,
    v_message
  );

  INSERT INTO payment (booking_id, provider, transaction_ref, amount)
  VALUES (
    v_booking_id,
    'PAYNOW',
    'PAY-' || EXTRACT(EPOCH FROM clock_timestamp())::BIGINT
          || '-' || LPAD(FLOOR(RANDOM() * 1000000)::TEXT, 6, '0'),
    v_total_amount
  );

  UPDATE booking
  SET status = 'PAID', paid_at = NOW()
  WHERE booking_id = v_booking_id;
END $$;

-- Booking 3: David books 5 Student tickets for Arts Festival (pending)
DO $$
DECLARE
  v_booking_id BIGINT;
  v_total_amount NUMERIC(10,2);
  v_message TEXT;
BEGIN
  CALL create_booking_with_tickets(
    3,
    2,
    '[{"ticket_type_id": 4, "quantity": 5}]'::JSONB,
    v_booking_id,
    v_total_amount,
    v_message
  );
END $$;
