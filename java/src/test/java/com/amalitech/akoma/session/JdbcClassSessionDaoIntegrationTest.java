package com.amalitech.akoma.session;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.amalitech.akoma.db.RuleViolationException;
import com.amalitech.akoma.db.TransactionPerTest;
import java.net.URI;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

/** Runs against the seeded database; every test is rolled back. */
class JdbcClassSessionDaoIntegrationTest {

  private static final OffsetDateTime FULL_CLASS_START = OffsetDateTime.parse("2025-02-07T12:00Z");
  private static final OffsetDateTime FREE_SLOT = OffsetDateTime.parse("2025-03-03T07:00Z");
  private static final URI JOIN_URL = URI.create("https://meet.example.com/akoma/test");
  private static final int UNKNOWN_ID = -1;

  private TransactionPerTest transaction;
  private ClassSessionDao sessions;
  private ClassSession fullClass;

  @BeforeEach
  void beginTransaction() throws SQLException {
    transaction = TransactionPerTest.begin();
    sessions = new JdbcClassSessionDao(transaction.dataSource());
    fullClass = sessions.findStartingAt(FULL_CLASS_START).getFirst();
  }

  @AfterEach
  void rollBack() throws SQLException {
    transaction.close();
  }

  @Test
  void aVirtualClassKeepsItsJoinLink() {
    ClassSession created = sessions.create(newSession(10, new Delivery.Virtual(JOIN_URL)));

    ClassSession readBack = sessions.findById(created.sessionId()).orElseThrow();

    assertEquals(new Delivery.Virtual(JOIN_URL), readBack.delivery());
  }

  @Test
  void anInPersonClassHasNoJoinLink() {
    ClassSession created = sessions.create(newSession(10, new Delivery.InPerson()));

    assertInstanceOf(Delivery.InPerson.class, created.delivery());
  }

  @Test
  void findStartingAtReturnsTheSeededClassAtThatTime() {
    List<ClassSession> found = sessions.findStartingAt(FULL_CLASS_START);

    assertAll(
        () -> assertEquals(1, found.size()),
        () -> assertEquals(8, found.getFirst().capacity()));
  }

  @Test
  void findStartingAtIsEmptyWhenNoClassStartsThen() {
    assertTrue(sessions.findStartingAt(FREE_SLOT).isEmpty());
  }

  @Test
  void findByIdIsEmptyForAnUnknownClass() {
    assertTrue(sessions.findById(UNKNOWN_ID).isEmpty());
  }

  @Test
  void updateRaisesCapacity() {
    boolean updated = sessions.update(fullClass.withCapacity(12));

    assertAll(
        () -> assertTrue(updated),
        () -> assertEquals(12, sessions.findById(fullClass.sessionId()).orElseThrow().capacity()));
  }

  @Test
  void deleteRemovesAClassNobodyBooked() {
    ClassSession created = sessions.create(newSession(10, new Delivery.InPerson()));

    boolean deleted = sessions.delete(created.sessionId());

    assertAll(
        () -> assertTrue(deleted),
        () -> assertTrue(sessions.findById(created.sessionId()).isEmpty()));
  }

  @Test
  void deleteReportsAnUnknownClass() {
    assertFalse(sessions.delete(UNKNOWN_ID));
  }

  @Test
  void capacityCannotDropBelowThePlacesBooked() {
    RuleViolationException refusal = assertThrows(RuleViolationException.class,
        () -> sessions.update(fullClass.withCapacity(7)));

    assertEquals("session_capacity_covers_bookings", refusal.violatedRule().orElseThrow());
  }

  @Test
  void aClassWithBookingsCannotBeDeleted() {
    RuleViolationException refusal = assertThrows(RuleViolationException.class,
        () -> sessions.delete(fullClass.sessionId()));

    assertEquals("booking_session_fk", refusal.violatedRule().orElseThrow());
  }

  @Test
  void aTrainerCannotLeadTwoClassesAtOnce() {
    NewClassSession clash = new NewClassSession(fullClass.classTypeId(), fullClass.trainerId(),
        fullClass.startsAt(), 8, new Delivery.InPerson());

    RuleViolationException refusal =
        assertThrows(RuleViolationException.class, () -> sessions.create(clash));

    assertEquals("class_session_trainer_not_double_booked", refusal.violatedRule().orElseThrow());
  }

  @ParameterizedTest
  @ValueSource(ints = {0, -1})
  void capacityMustBePositive(int capacity) {
    RuleViolationException refusal = assertThrows(RuleViolationException.class,
        () -> sessions.create(newSession(capacity, new Delivery.InPerson())));

    assertEquals("class_session_capacity_positive", refusal.violatedRule().orElseThrow());
  }

  @Test
  void aVirtualClassNeedsAnHttpsLink() {
    Delivery insecure = new Delivery.Virtual(URI.create("http://meet.example.com/akoma"));

    RuleViolationException refusal = assertThrows(RuleViolationException.class,
        () -> sessions.create(newSession(10, insecure)));

    assertEquals("class_session_join_url_https", refusal.violatedRule().orElseThrow());
  }

  private NewClassSession newSession(int capacity, Delivery delivery) {
    return new NewClassSession(
        fullClass.classTypeId(), fullClass.trainerId(), FREE_SLOT, capacity, delivery);
  }
}
