package com.amalitech.akoma.db;

/**
 * An unexpected database failure, wrapped so callers are not forced to handle the checked
 * {@link java.sql.SQLException}. When a lower-level exception caused it, that exception is kept
 * as the cause.
 */
public class DataAccessException extends RuntimeException {

  private static final long serialVersionUID = 1L;

  public DataAccessException(String message, Throwable cause) {
    super(message, cause);
  }

  /** For data the database returned that breaks an assumption, with no exception behind it. */
  public DataAccessException(String message) {
    super(message);
  }
}
