package com.amalitech.akoma.member;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class EmailAddressTest {

  @ParameterizedTest
  @ValueSource(strings = {"kwame.o@example.com", "KWAME.O@EXAMPLE.COM", "  Kwame.O@Example.com "})
  void everySpellingOfAnAddressBecomesTheSameValue(String typed) {
    assertEquals("kwame.o@example.com", new EmailAddress(typed).value());
  }
}
