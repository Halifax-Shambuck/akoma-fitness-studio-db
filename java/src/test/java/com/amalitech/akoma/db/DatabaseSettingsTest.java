package com.amalitech.akoma.db;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class DatabaseSettingsTest {

  private static final String URL = "jdbc:postgresql://localhost:5432/akoma";

  @Test
  void toStringNeverRevealsThePassword() {
    DatabaseSettings settings = new DatabaseSettings(URL, "akoma_app", "s3cret-value");

    String printed = settings.toString();

    assertAll(
        () -> assertFalse(printed.contains("s3cret-value")),
        () -> assertTrue(printed.contains("akoma_app")));
  }

  @Test
  void urlIsRequired() {
    NullPointerException failure = assertThrows(NullPointerException.class,
        () -> new DatabaseSettings(null, "akoma_app", null));

    assertTrue(failure.getMessage().contains("url"));
  }
}
