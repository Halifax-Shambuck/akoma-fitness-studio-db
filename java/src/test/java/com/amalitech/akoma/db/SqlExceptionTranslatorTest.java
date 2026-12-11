package com.amalitech.akoma.db;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.SQLException;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class SqlExceptionTranslatorTest {

  @ParameterizedTest
  @ValueSource(strings = {"23505", "23514", "23001", "23503"})
  void integrityViolationsBecomeRuleViolations(String sqlState) {
    SQLException failure = new SQLException("refused", sqlState);

    DataAccessException translated = SqlExceptionTranslator.translate("save it", failure);

    assertInstanceOf(RuleViolationException.class, translated);
  }

  @Test
  void otherFailuresStayGeneralDataAccessFailures() {
    SQLException failure = new SQLException("connection refused", "08001");

    DataAccessException translated = SqlExceptionTranslator.translate("save it", failure);

    assertEquals(DataAccessException.class, translated.getClass());
  }

  @Test
  void aRefusalMessageLeavesOutTheRefusedValues() {
    SQLException failure = new SQLException(
        "duplicate key value: (email)=(kwame.o@example.com) already exists", "23505");

    DataAccessException translated = SqlExceptionTranslator.translate("create member", failure);

    assertAll(
        () -> assertFalse(translated.getMessage().contains("kwame.o@example.com")),
        () -> assertTrue(translated.getMessage().contains("create member")),
        () -> assertSame(failure, translated.getCause()));
  }

  @Test
  void translationKeepsTheCauseAndSaysWhatWasAttempted() {
    SQLException failure = new SQLException("connection refused", "08001");

    DataAccessException translated = SqlExceptionTranslator.translate("list members", failure);

    assertAll(
        () -> assertSame(failure, translated.getCause()),
        () -> assertTrue(translated.getMessage().contains("list members")));
  }
}
