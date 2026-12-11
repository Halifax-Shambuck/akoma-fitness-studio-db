package com.amalitech.akoma.member;

import java.util.Locale;
import java.util.Objects;

/**
 * An email address in the one form the database accepts: trimmed and lower case, so that
 * "KWAME.O@example.com" and "kwame.o@example.com" are the same member.
 */
public record EmailAddress(String value) {

  public EmailAddress {
    Objects.requireNonNull(value, "value");
    // Locale.ROOT, because in a Turkish locale "I".toLowerCase() is a dotless ı.
    value = value.strip().toLowerCase(Locale.ROOT);
  }

  @Override
  public String toString() {
    return value;
  }
}
