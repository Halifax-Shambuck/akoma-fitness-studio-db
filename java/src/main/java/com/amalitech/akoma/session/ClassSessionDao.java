package com.amalitech.akoma.session;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;

/**
 * Create, read, update and delete for scheduled classes. A change the database refuses on a
 * business rule raises {@link com.amalitech.akoma.db.RuleViolationException} naming the rule,
 * for example {@code session_capacity_covers_bookings} when capacity would drop below the
 * places already booked, or {@code booking_session_fk} when deleting a class with bookings.
 */
public interface ClassSessionDao {

  ClassSession create(NewClassSession newSession);

  Optional<ClassSession> findById(int sessionId);

  /**
   * Returns the classes that start at that moment. A list, because a start time is not unique:
   * different trainers can teach at the same time.
   */
  List<ClassSession> findStartingAt(OffsetDateTime startsAt);

  /**
   * Loads every class, unpaged, in start order. Fine for a studio's timetable; a date-range
   * lookup should replace this before callers need only part of the schedule.
   */
  List<ClassSession> findAll();

  /** Returns false when no class has that id. */
  boolean update(ClassSession session);

  /** Returns false when no class has that id. */
  boolean delete(int sessionId);
}
