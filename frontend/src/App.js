// frontend/src/App.js
import React, { useState, useEffect } from 'react';
import axios from 'axios';
import './App.css';

const API_BASE_URL = '/api';

function App() {
  const [events, setEvents] = useState([]);
  const [selectedEvent, setSelectedEvent] = useState(null);
  const [lastBooking, setLastBooking] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  useEffect(() => {
    fetchEvents();
  }, []);

  const fetchEvents = async () => {
    try {
      setLoading(true);
      const response = await axios.get(`${API_BASE_URL}/events`);
      setEvents(response.data);
      setError('');
    } catch (err) {
      setError('Failed to fetch events');
      console.error(err);
    } finally {
      setLoading(false);
    }
  };

  const fetchEventDetails = async (eventId) => {
    const response = await axios.get(`${API_BASE_URL}/events/${eventId}`);
    return response.data;
  };

  const handleEventSelect = async (eventId) => {
    try {
      const data = await fetchEventDetails(eventId);
      setSelectedEvent(data);
      setError('');
    } catch (err) {
      setError('Failed to fetch event details');
      console.error(err);
    }
  };

  // Optimistic update: immediately decrement available_tickets in UI
  const optimisticDecrement = (eventId, ticketTypeId, qty) => {
    setSelectedEvent((prev) => {
      if (!prev || String(prev.event_id) !== String(eventId)) return prev;
      if (!prev.ticket_types) return prev;

      return {
        ...prev,
        ticket_types: prev.ticket_types.map((t) => {
          if (String(t.ticket_type_id) !== String(ticketTypeId)) return t;
          const newAvail = Math.max(0, Number(t.available_tickets) - qty);
          return { ...t, available_tickets: newAvail };
        }),
      };
    });
  };

  const handleBooking = async (eventId, ticketRequests) => {
    try {
      // optimistic UI update first (assumes single ticket request in your current UI)
      const tr = ticketRequests?.[0];
      if (selectedEvent && tr) optimisticDecrement(eventId, tr.ticket_type_id, tr.quantity || 1);

      const bookingData = {
        user_id: 1, // In real app, get from auth
        event_id: eventId,
        ticket_requests: ticketRequests,
      };

      const response = await axios.post(`${API_BASE_URL}/bookings`, bookingData);

      alert(
        `Booking created! Reference: ${response.data.booking_reference} (Status: ${
          response.data.booking?.status || 'PENDING'
        })`
      );

      // store last booking so we can show Pay Now button (include event_id!)
      setLastBooking({
        booking_id: response.data.booking?.booking_id,
        booking_reference: response.data.booking_reference,
        status: response.data.booking?.status || 'PENDING',
        total_amount: response.data.booking?.total_amount,
        event_id: eventId,
      });

      // Refresh events + opened event so UI updates
      await fetchEvents();

      if (selectedEvent && String(selectedEvent.event_id) === String(eventId)) {
        const fresh = await fetchEventDetails(eventId);
        setSelectedEvent(fresh);
      }
    } catch (err) {
      // revert by refetching details if optimistic update happened
      if (selectedEvent && String(selectedEvent.event_id) === String(eventId)) {
        try {
          const fresh = await fetchEventDetails(eventId);
          setSelectedEvent(fresh);
        } catch (_) {}
      }
      alert(`Booking failed: ${err.response?.data?.error || err.message}`);
      console.error(err);
    }
  };

  const handlePayNow = async () => {
    if (!lastBooking?.booking_id) return;

    try {
      // transaction_ref
      const txRef = `PAY-${lastBooking.booking_id}-${Date.now()}`;

      await axios.post(`${API_BASE_URL}/bookings/${lastBooking.booking_id}/pay`, {
        provider: 'CARD',
        transaction_ref: txRef,
        amount: lastBooking.total_amount, // optional
      });

      alert('Payment successful! Booking is now PAID.');
      setLastBooking(null);

      await fetchEvents();

      if (selectedEvent) {
        const fresh = await fetchEventDetails(selectedEvent.event_id);
        setSelectedEvent(fresh);
      }
    } catch (err) {
      alert(`Payment failed: ${err.response?.data?.error || err.message}`);
      console.error(err);
    }
  };

  if (loading) return <div className="loading">Loading events...</div>;

  return (
    <div className="App">
      <header className="header">
        <h1>🎫 SeatLock Event Ticketing System</h1>
        <p>Database Systems and Management - Final Assignment</p>
      </header>

      {error && <div className="error">{error}</div>}

      <main className="main-content">
        <div className="events-section">
          <h2>📅 Upcoming Events</h2>
          <div className="events-grid">
            {events.map((event) => (
              <div key={event.event_id} className="event-card">
                <h3>{event.title}</h3>
                <p>
                  <strong>Venue:</strong> {event.venue_name}
                </p>
                <p>
                  <strong>Date:</strong> {new Date(event.start_time).toLocaleDateString()}
                </p>
                <p>
                  <strong>Time:</strong> {new Date(event.start_time).toLocaleTimeString()}
                </p>

                {/* NOTE: backend returns booking_count + total_revenue (paid only),
                    so frontend should use those names */}
                <p>
                  <strong>Bookings:</strong> {Number(event.booking_count) || 0}
                </p>
                <p>
                  <strong>Revenue:</strong> ${parseFloat(event.total_revenue || 0).toFixed(2)}
                </p>

                <button className="view-details-btn" onClick={() => handleEventSelect(event.event_id)}>
                  View Details
                </button>
              </div>
            ))}
          </div>
        </div>

        {selectedEvent && (
          <div className="event-details">
            <h2>Event Details: {selectedEvent.title}</h2>
            <div className="details-grid">
              <div className="detail-item">
                <strong>Organizer:</strong> {selectedEvent.organizer_name}
              </div>
              <div className="detail-item">
                <strong>Venue:</strong> {selectedEvent.venue_name}
              </div>
              <div className="detail-item">
                <strong>Date & Time:</strong> {new Date(selectedEvent.start_time).toLocaleString()}
              </div>
              <div className="detail-item">
                <strong>Description:</strong> {selectedEvent.description}
              </div>
            </div>

            {/* Show Pay Now only for the same event and only if pending */}
            {lastBooking &&
              String(selectedEvent.event_id) === String(lastBooking.event_id) &&
              lastBooking.status === 'PENDING' && (
                <div style={{ padding: 12, border: '1px solid #ddd', borderRadius: 8, marginBottom: 12 }}>
                  <p>
                    <strong>Pending Booking:</strong> {lastBooking.booking_reference}
                  </p>
                  <p>
                    <strong>Amount:</strong> ${Number(lastBooking.total_amount || 0).toFixed(2)}
                  </p>
                  <button className="book-btn" onClick={handlePayNow}>
                    Pay Now
                  </button>
                </div>
              )}

            <h3>Available Ticket Types</h3>
            <div className="ticket-types">
              {selectedEvent.ticket_types?.map((ticket) => (
                <div key={ticket.event_ticket_type_id} className="ticket-type">
                  <h4>{ticket.ticket_type_name}</h4>
                  <p>
                    <strong>Price:</strong> ${ticket.price}
                  </p>
                  <p>
                    <strong>Available:</strong> {ticket.available_tickets} of {ticket.quota}
                  </p>
                  <button
                    className="book-btn"
                    onClick={() =>
                      handleBooking(selectedEvent.event_id, [{ ticket_type_id: ticket.ticket_type_id, quantity: 1 }])
                    }
                    disabled={ticket.available_tickets <= 0}
                  >
                    {ticket.available_tickets > 0 ? 'Book Now' : 'Sold Out'}
                  </button>
                </div>
              ))}
            </div>

            {selectedEvent.is_seated_event && selectedEvent.available_seats && (
              <>
                <h3>Available Seats</h3>
                <div className="seats-grid">
                  {selectedEvent.available_seats.slice(0, 20).map((seat) => (
                    <div key={seat.ticket_seat_id} className="seat">
                      {seat.section} {seat.row_number}-{seat.seat_number}
                    </div>
                  ))}
                </div>
              </>
            )}
          </div>
        )}

        <div className="analytics-section">
          <h2>📊 System Analytics</h2>
          <div className="analytics-grid">
            <div className="stat-card">
              <h3>Total Events</h3>
              <p className="stat-number">{events.length}</p>
            </div>

            <div className="stat-card">
              <h3>Total Bookings</h3>
              <p className="stat-number">{events.reduce((sum, e) => sum + (Number(e.booking_count) || 0), 0)}</p>
            </div>

            <div className="stat-card">
              <h3>Total Revenue</h3>
              <p className="stat-number">
                ${events.reduce((sum, e) => sum + (parseFloat(e.total_revenue) || 0), 0).toFixed(2)}
              </p>
            </div>

            <div className="stat-card">
              <h3>Avg Booking Value</h3>
              <p className="stat-number">
                $
                {(() => {
                  const totalBookings = events.reduce((sum, e) => sum + (Number(e.booking_count) || 0), 0);
                  const totalRevenue = events.reduce((sum, e) => sum + (parseFloat(e.total_revenue) || 0), 0);
                  return (totalRevenue / Math.max(1, totalBookings)).toFixed(2);
                })()}
              </p>
            </div>
          </div>
        </div>
      </main>

      <footer className="footer">
        <p>Final Assignment Submission - SeatLock Event Ticketing System</p>
        <p>Tech Stack: PostgreSQL, Redis, Node.js, React</p>
      </footer>
    </div>
  );
}

export default App;
