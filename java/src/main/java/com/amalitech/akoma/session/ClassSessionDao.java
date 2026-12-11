package com.amalitech.akoma.session;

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

  List<ClassSession> findAll();

  /** Returns false when no class has that id. */
  boolean update(ClassSession session);

  /** Returns false when no class has that id. */
  boolean delete(int sessionId);
}
