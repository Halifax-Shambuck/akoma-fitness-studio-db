package com.amalitech.akoma.db;

import java.lang.reflect.InvocationHandler;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.sql.Connection;
import java.sql.SQLException;
import javax.sql.DataSource;

/**
 * Gives a test one database transaction that is rolled back when the test ends, so tests run
 * against the real seeded database without ever changing it.
 *
 * <p>The DAOs open and close a connection per call. Here every call receives the same
 * connection, with auto-commit off and its close() disabled, so all of a test's work stays in
 * one transaction until {@link #close()} rolls it back.
 */
public final class TransactionPerTest implements AutoCloseable {

  private final Connection connection;

  private TransactionPerTest(Connection connection) {
    this.connection = connection;
  }

  public static TransactionPerTest begin() throws SQLException {
    Connection connection = DatabaseSettings.fromEnvironment().toDataSource().getConnection();
    connection.setAutoCommit(false);
    return new TransactionPerTest(connection);
  }

  public DataSource dataSource() {
    Connection unclosable = proxy(Connection.class, (proxy, method, args) ->
        "close".equals(method.getName()) ? null : forward(method, connection, args));
    return proxy(DataSource.class, (proxy, method, args) -> {
      if ("getConnection".equals(method.getName())) {
        return unclosable;
      }
      throw new UnsupportedOperationException("Not needed by the tests: " + method.getName());
    });
  }

  @Override
  public void close() throws SQLException {
    try {
      connection.rollback();
    } finally {
      connection.close();
    }
  }

  private static <T> T proxy(Class<T> type, InvocationHandler handler) {
    return type.cast(
        Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[] {type}, handler));
  }

  // Rethrows the real failure (for example a PSQLException) instead of reflection's wrapper,
  // so the DAO under test sees exactly what the driver threw.
  private static Object forward(Method method, Object target, Object[] args) throws Throwable {
    try {
      return method.invoke(target, args);
    } catch (InvocationTargetException failure) {
      throw failure.getCause();
    }
  }
}
