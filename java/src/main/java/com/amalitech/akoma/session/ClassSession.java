package com.amalitech.akoma.session;

import java.time.OffsetDateTime;
import java.util.Objects;

/** One scheduled occurrence of a class, as stored. */
public record ClassSession(
    int sessionId,
    int classTypeId,
    int trainerId,
    OffsetDateTime startsAt,
    int capacity,
    Delivery delivery) {

  public ClassSession {
    Objects.requireNonNull(startsAt, "startsAt");
    Objects.requireNonNull(delivery, "delivery");
  }

  public ClassSession withCapacity(int newCapacity) {
    return new ClassSession(sessionId, classTypeId, trainerId, startsAt, newCapacity, delivery);
  }
}
