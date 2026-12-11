package com.amalitech.akoma.member;

import java.time.OffsetDateTime;
import java.util.Objects;

/** A registered member, as stored. */
public record Member(
    int memberId, String fullName, EmailAddress email, String phone, OffsetDateTime registeredAt) {

  public Member {
    Objects.requireNonNull(fullName, "fullName");
    Objects.requireNonNull(email, "email");
    Objects.requireNonNull(phone, "phone");
    Objects.requireNonNull(registeredAt, "registeredAt");
  }

  public Member withPhone(String newPhone) {
    return new Member(memberId, fullName, email, newPhone, registeredAt);
  }
}
