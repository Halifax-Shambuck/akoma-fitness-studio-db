package com.amalitech.akoma.db;

import java.sql.SQLException;
import org.postgresql.util.PSQLException;
import org.postgresql.util.ServerErrorMessage;

/**
 * Turns a checked {@link SQLException} into an unchecked exception that says what was being
 * attempted, keeping the original as the cause.
 */
public final class SqlExceptionTranslator {

  // SQLSTATE class 23 is "integrity constraint violation": the database refused on a rule.
  private static final String INTEGRITY_VIOLATION_CLASS = "23";

  private SqlExceptionTranslator() {
  }

  // The server's own text is left out of the message because it can echo the values that were
  // refused (an email, a phone); it stays available in the cause for whoever debugs the failure.
  public static DataAccessException translate(String action, SQLException failure) {
    String sqlState = failure.getSQLState();
    if (sqlState != null && sqlState.startsWith(INTEGRITY_VIOLATION_CLASS)) {
      String rule = violatedRule(failure);
      String named = rule == null ? "an unnamed rule" : rule;
      return new RuleViolationException(
          "Could not " + action + ": refused by " + named, rule, failure);
    }
    return new DataAccessException("Could not " + action, failure);
  }

  private static String violatedRule(SQLException failure) {
    if (failure instanceof PSQLException postgresFailure) {
      ServerErrorMessage detail = postgresFailure.getServerErrorMessage();
      return detail == null ? null : detail.getConstraint();
    }
    return null;
  }
}
