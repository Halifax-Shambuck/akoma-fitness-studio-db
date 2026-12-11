package com.amalitech.akoma.member;

import java.util.Objects;

/**
 * What is needed to register a member. The id and registration time are assigned by the
 * database, so they are not part of it. Format rules (phone, blank names) are enforced by the
 * database's named constraints, the single authority for them.
 */
public record NewMember(String fullName, EmailAddress email, String phone) {

  public NewMember {
    Objects.requireNonNull(fullName, "fullName");
    Objects.requireNonNull(email, "email");
    Objects.requireNonNull(phone, "phone");
  }
}
