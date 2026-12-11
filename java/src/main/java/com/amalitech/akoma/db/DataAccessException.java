package com.amalitech.akoma.db;

/**
 * An unexpected database failure, wrapped so callers are not forced to handle the checked
 * {@link java.sql.SQLException}. The original exception is always kept as the cause.
 */
public class DataAccessException extends RuntimeException {

  private static final long serialVersionUID = 1L;

  public DataAccessException(String message, Throwable cause) {
    super(message, cause);
  }
}
