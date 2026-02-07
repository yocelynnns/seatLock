-- ============================================
-- ADVANCED SQL QUERIES FOR SEATLOCK
-- ============================================

-- 1. COMPLEX JOIN: Event Details with Organizer, Venue, and Ticket Info
SELECT 
  e.event_id,
  e.title,
  o.name as organizer_name,
  o.email as organizer_email,
  v.name as venue_name,
  v.address as venue_address,
  v.capacity,
  COUNT(DISTINCT ett.event_ticket_type_id) as ticket_types_available,
  SUM(ett.quota) as total_tickets_available,
  SUM(ett.sold_count) as tickets_sold,
  ROUND((SUM(ett.sold_count) * 100.0 / NULLIF(SUM(ett.quota), 0)), 2) as sellout_percentage
FROM event e
INNER JOIN organizer o ON e.organizer_id = o.organizer_id
INNER JOIN venue v ON e.venue_id = v.venue_id
LEFT JOIN event_tickettype ett ON e.event_id = ett.event_id
GROUP BY e.event_id, e.title, o.name, o.email, v.name, v.address, v.capacity
ORDER BY e.start_time;

-- 2. LEFT JOIN: All Users with Their Booking History
SELECT 
  u.user_id,
  u.full_name,
  u.email,
  u.created_at as user_since,
  b.booking_id,
  b.booking_reference,
  e.title as event_name,
  b.total_amount,
  b.status as booking_status,
  b.created_at as booking_date,
  COUNT(t.ticket_id) as tickets_purchased
FROM app_user u
LEFT JOIN booking b ON u.user_id = b.user_id
LEFT JOIN event e ON b.event_id = e.event_id
LEFT JOIN ticket t ON b.booking_id = t.booking_id
GROUP BY u.user_id, u.full_name, u.email, u.created_at, 
         b.booking_id, b.booking_reference, e.title, 
         b.total_amount, b.status, b.created_at
ORDER BY u.user_id, b.created_at DESC;

-- 3. All Ticket Types with Event Usage
-- Your previous query used RIGHT JOIN and could drop ticket types with no event mapping.
-- This version keeps ALL ticket types + optional event linkage.
SELECT 
  tt.ticket_type_id,
  tt.name as ticket_type_name,
  tt.description,
  e.event_id,
  e.title as event_name,
  ett.price as event_price,
  ett.quota,
  ett.sold_count,
  (ett.quota - ett.sold_count) as remaining_tickets
FROM tickettype tt
LEFT JOIN event_tickettype ett ON tt.ticket_type_id = ett.ticket_type_id
LEFT JOIN event e ON ett.event_id = e.event_id
ORDER BY tt.name, e.start_time NULLS LAST;

-- 4. AGGREGATION with GROUP BY and HAVING: Popular Events
SELECT 
  e.event_id,
  e.title,
  COUNT(DISTINCT b.booking_id) as total_bookings,
  COUNT(t.ticket_id) as total_tickets_sold,
  SUM(b.total_amount) as total_revenue,
  ROUND(AVG(b.total_amount), 2) as avg_booking_value,
  ROUND((COUNT(t.ticket_id) * 100.0 / NULLIF(SUM(ett.quota), 0)), 2) as capacity_utilization
FROM event e
JOIN booking b ON e.event_id = b.event_id AND b.status = 'PAID'
JOIN ticket t ON b.booking_id = t.booking_id
JOIN event_tickettype ett ON e.event_id = ett.event_id
GROUP BY e.event_id, e.title
HAVING COUNT(t.ticket_id) > 10
   AND SUM(b.total_amount) > 1000
ORDER BY total_revenue DESC;

-- 5. SUBQUERY: Users Who Spend Above Average
SELECT 
  u.user_id,
  u.full_name,
  u.email,
  COUNT(b.booking_id) as total_bookings,
  SUM(b.total_amount) as total_spent,
  ROUND(AVG(b.total_amount), 2) as avg_spent_per_booking
FROM app_user u
JOIN booking b ON u.user_id = b.user_id AND b.status = 'PAID'
GROUP BY u.user_id, u.full_name, u.email
HAVING SUM(b.total_amount) > (
  SELECT AVG(user_total.total_spent)
  FROM (
    SELECT u2.user_id, SUM(b2.total_amount) as total_spent
    FROM app_user u2
    JOIN booking b2 ON u2.user_id = b2.user_id AND b2.status = 'PAID'
    GROUP BY u2.user_id
  ) user_total
)
ORDER BY total_spent DESC;

-- 6. WINDOW FUNCTION: Ranking Events by Revenue
SELECT 
  e.event_id,
  e.title,
  e.start_time,
  v.name as venue_name,
  COALESCE(SUM(b.total_amount), 0) as total_revenue,
  COUNT(DISTINCT b.booking_id) as booking_count,
  RANK() OVER (ORDER BY COALESCE(SUM(b.total_amount), 0) DESC) as revenue_rank,
  DENSE_RANK() OVER (ORDER BY COUNT(DISTINCT b.booking_id) DESC) as popularity_rank,
  ROUND(COALESCE(SUM(b.total_amount), 0) / NULLIF(COUNT(DISTINCT b.booking_id), 0), 2) as revenue_per_booking
FROM event e
LEFT JOIN booking b ON e.event_id = b.event_id AND b.status = 'PAID'
LEFT JOIN venue v ON e.venue_id = v.venue_id
GROUP BY e.event_id, e.title, e.start_time, v.name
ORDER BY total_revenue DESC;

-- 7. COMMON TABLE EXPRESSION (CTE): Monthly Sales Report
WITH monthly_sales AS (
  SELECT 
    DATE_TRUNC('month', b.paid_at) as month,
    e.event_id,
    e.title,
    COUNT(DISTINCT b.booking_id) as bookings,
    COUNT(t.ticket_id) as tickets_sold,
    SUM(b.total_amount) as monthly_revenue,
    ROUND(AVG(b.total_amount), 2) as avg_booking_value
  FROM booking b
  JOIN ticket t ON b.booking_id = t.booking_id
  JOIN event e ON b.event_id = e.event_id
  WHERE b.status = 'PAID' AND b.paid_at IS NOT NULL
  GROUP BY DATE_TRUNC('month', b.paid_at), e.event_id, e.title
),
monthly_summary AS (
  SELECT 
    month,
    SUM(bookings) as total_bookings,
    SUM(tickets_sold) as total_tickets_sold,
    SUM(monthly_revenue) as total_revenue,
    ROUND(AVG(avg_booking_value), 2) as overall_avg_booking
  FROM monthly_sales
  GROUP BY month
)
SELECT 
  TO_CHAR(ms.month, 'Mon YYYY') as month,
  ms.total_bookings,
  ms.total_tickets_sold,
  ms.total_revenue,
  ms.overall_avg_booking,
  ARRAY_AGG(json_build_object(
    'event', m.title,
    'bookings', m.bookings,
    'revenue', m.monthly_revenue
  ) ORDER BY m.monthly_revenue DESC) as event_breakdown
FROM monthly_summary ms
JOIN monthly_sales m ON ms.month = m.month
GROUP BY ms.month, ms.total_bookings, ms.total_tickets_sold, ms.total_revenue, ms.overall_avg_booking
ORDER BY ms.month DESC;

-- 8. PERFORMANCE OPTIMIZATION: Index Analysis
EXPLAIN ANALYZE
SELECT * FROM booking 
WHERE user_id = 1 
  AND status = 'PAID' 
  AND created_at BETWEEN '2025-01-01' AND '2025-12-31';

-- 9. TRANSACTION EXAMPLE: Seat Hold Check (Seated events)
BEGIN;

SELECT ts.ticket_seat_id, s.section, s.row_number, s.seat_number
FROM ticketseat ts
JOIN seat s ON ts.seat_id = s.seat_id
WHERE ts.event_id = 1 
  AND ts.status = 'AVAILABLE'
  AND ts.ticket_seat_id IN (101, 102, 103)
FOR UPDATE;

COMMIT;

-- 10. ANALYTICS: Peak Booking Hours
SELECT 
  EXTRACT(HOUR FROM created_at) as hour_of_day,
  COUNT(*) as bookings_count,
  SUM(total_amount) as revenue,
  ROUND(AVG(total_amount), 2) as avg_booking_value,
  ROUND((COUNT(*) * 100.0 / SUM(COUNT(*)) OVER ()), 2) as percentage_of_total
FROM booking
WHERE status = 'PAID'
GROUP BY EXTRACT(HOUR FROM created_at)
ORDER BY bookings_count DESC;
