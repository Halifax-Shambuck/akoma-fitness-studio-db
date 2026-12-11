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

  public static DataAccessException translate(String action, SQLException failure) {
    String sqlState = failure.getSQLState();
    if (sqlState != null && sqlState.startsWith(INTEGRITY_VIOLATION_CLASS)) {
      return new RuleViolationException(
          "Could not " + action + ": " + failure.getMessage(), violatedRule(failure), failure);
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
