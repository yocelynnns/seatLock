-- Database Tests for SeatLock

-- Test 1: Verify Normalization
SELECT 
  table_name,
  COUNT(*) as column_count
FROM information_schema.columns 
WHERE table_schema = 'public'
GROUP BY table_name
ORDER BY table_name;

-- Test 2: Check Constraints
SELECT 
  tc.table_name, 
  tc.constraint_name, 
  tc.constraint_type
FROM information_schema.table_constraints tc
WHERE tc.table_schema = 'public'
ORDER BY tc.table_name, tc.constraint_type;

-- Test 3: Test Booking Procedure
DO $$
DECLARE
  booking_id BIGINT;
  total_amount NUMERIC;
  message TEXT;
BEGIN
  CALL create_booking_with_tickets(
    1, -- user_id
    1, -- event_id
    '[{"ticket_type_id": 2, "quantity": 2}]'::JSONB,
    booking_id,
    total_amount,
    message
  );
  
  RAISE NOTICE 'Test Result: Booking ID=%, Amount=%, Message=%', 
    booking_id, total_amount, message;
END $$;

-- Test 4: Verify No Double Booking
SELECT 
  ts.ticket_seat_id,
  COUNT(t.ticket_id) as ticket_count
FROM ticketseat ts
LEFT JOIN ticket t ON ts.ticket_seat_id = t.ticket_seat_id
GROUP BY ts.ticket_seat_id
HAVING COUNT(t.ticket_id) > 1;

-- Test 5: Check Quota Enforcement
SELECT 
  ett.event_ticket_type_id,
  ett.quota,
  ett.sold_count,
  (ett.quota - ett.sold_count) as remaining
FROM event_tickettype ett
WHERE ett.sold_count > ett.quota;