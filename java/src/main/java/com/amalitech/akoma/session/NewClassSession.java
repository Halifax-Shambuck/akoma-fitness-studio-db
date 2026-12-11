package com.amalitech.akoma.session;

import java.time.OffsetDateTime;
import java.util.Objects;

/**
 * What is needed to schedule a class. The id is assigned by the database. Capacity and
 * clash rules are enforced by the database's named constraints.
 */
public record NewClassSession(
    int classTypeId, int trainerId, OffsetDateTime startsAt, int capacity, Delivery delivery) {

  public NewClassSession {
    Objects.requireNonNull(startsAt, "startsAt");
    Objects.requireNonNull(delivery, "delivery");
  }
}
