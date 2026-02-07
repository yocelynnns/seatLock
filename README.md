# SeatLock — Event Ticketing & Seat Management System

SeatLock is a full-stack event ticketing system for small-to-mid event organizers (campus clubs, community groups, workshops, conferences). It solves common operational issues like **overselling ticket quotas**, **double-booked seats**, and **slow event-day operations** by enforcing data integrity in PostgreSQL and using Redis to support **seat availability caching + temporary seat locking** during booking.

---

## Tech Stack

- **Backend:** Node.js + Express (REST API)
- **Relational DB:** PostgreSQL 15 (normalized schema, constraints, indexes, stored procedure)
- **Advanced DB Tech:** Redis 7 (seat locking + cache for seat availability)
- **Frontend:** React (minimal UI for booking + payment + analytics display)
- **DevOps:** Docker + Docker Compose

---

## System Architecture (High-level)

Client (React)
  ↓ REST
Backend (Express API)
  ↓ SQL                      ↓ Cache/Lock
PostgreSQL (source of truth) Redis (seat locks + cached available seats)

**Primary user flow**
1) Browse events → 2) Create booking (PENDING) → 3) Pay booking (PAID) → 4) Analytics updates

**Redis role**
- Seat availability list is cached short-term (fast reads)
- Seat locks are stored with TTL to prevent race conditions during concurrent bookings

---

## Project Structure

```

.
├── backend/                 # Express API + tests
├── frontend/                # React UI
├── sql/                     # DB schema + seeds + analytics queries
│   ├── 01_schema.sql
│   ├── 02_seeds.sql
│   └── 03_analytics_queries.sql
├── docker-compose.yml
├── report/                  # Final report
└── presentation/            # Slides

````

---

## How to Run (Docker)

### 1) Start everything
From project root:

```bash
docker compose up --build
````

Services:

* PostgreSQL: `localhost:5433`
* Redis: `localhost:6380`
* Backend API: `http://localhost:3000`
* Frontend: `http://localhost:3001`

### 2) Verify health

```bash
curl http://localhost:3000/api/health
```

---

## Database Initialization

On first startup, Postgres runs scripts automatically (via Docker init):

* `sql/01_schema.sql` — tables, constraints, indexes, views, triggers, stored procedures
* `sql/02_seeds.sql` — sample data: organizers, venues, seats, events, ticket types, sample bookings/payments
* `sql/03_analytics_queries.sql` — reporting queries + EXPLAIN ANALYZE examples

If you need a clean reset:

```bash
docker compose down -v
docker compose up --build
```

---

## Key Features

### SQL (Relational Core)

* Normalized schema (3NF) with strong referential integrity (PK/FK)
* Booking lifecycle: `PENDING → PAID`
* Stored procedure for atomic booking creation (prevents quota oversell)
* Indexing on frequently queried columns
* Analytics views/queries for event performance

### Redis (Advanced Feature)

Redis supports a **primary user flow**:

* **Seat locks:** `SET key value NX EX <ttl>` to avoid multiple users reserving same seat concurrently
* **Seat availability caching:** cached list of available seats per event (short TTL)

---

## REST API Endpoints

### Health

* `GET /api/health`

### Events

* `GET /api/events`
  Returns all events with organizer + venue + **PAID booking_count** and **total_revenue**
* `GET /api/events/:id`
  Event details + ticket types + available seats (if seated)
* `GET /api/events/:id/seats`
  Seat list per event (filterable)

### Booking & Payment

* `POST /api/bookings`
  Creates booking (default: `PENDING`) + tickets
* `POST /api/bookings/:id/pay`
  Creates payment + marks booking `PAID` + updates ticket/seat status

### User Bookings

* `GET /api/users/:id/bookings`

### Admin

* `GET /api/admin/bookings`
  Lists latest bookings with payment info

### Analytics

* `GET /api/analytics/events/:id`

---

## Demo Flow

1. Open frontend (`http://localhost:3001`) and view events list
2. Select an event → check ticket types + availability
3. Click **Book Now** (creates PENDING booking)
4. Click **Pay Now** (marks booking PAID; creates payment record)
5. Go back to events list → **booking_count** and **total_revenue** increase for the event
6. Run analytics endpoint or SQL query outputs to show reporting
7. Show `EXPLAIN ANALYZE` (performance proof) and indexes

---

## Running Analytics Queries (SQL)

Connect to Postgres container from host:

```bash
psql -h localhost -p 5433 -U seatlock_user -d seatlock
```

Then run:

```sql
\i /docker-entrypoint-initdb.d/03_analytics_queries.sql
```

(Alternatively, you can copy queries from `sql/03_analytics_queries.sql` and run them manually.)

---

## Testing

### Backend unit/API tests (Jest + Supertest)

Inside backend folder:

```bash
cd backend
npm install
npm test
```

Note: For Jest tests, the Express app should be exportable without auto-listening on port 3000.

---

## Notes / Limitations

* Payment is simulated (no real payment gateway); it demonstrates the correct DB state transitions and integrity.
* UI is intentionally minimal (UI/UX polish is not graded). Focus is on database correctness and performance.

---

## Author

Yocelyn Theona Setiawan — Specialist Diploma in Computing (Database Systems & Management)