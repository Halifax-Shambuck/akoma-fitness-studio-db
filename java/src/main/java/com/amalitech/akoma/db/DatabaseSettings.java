package com.amalitech.akoma.db;

import java.util.Objects;
import javax.sql.DataSource;
import org.postgresql.ds.PGSimpleDataSource;

/**
 * Where and as whom the application connects. Read from environment variables so that no
 * credential is ever written into the code or committed to git.
 *
 * @param url JDBC URL, for example {@code jdbc:postgresql://localhost:5432/akoma}
 * @param user database login; the application uses the least-privilege role {@code akoma_app}
 * @param password may be null, in which case the driver falls back to the user's pgpass file
 */
public record DatabaseSettings(String url, String user, String password) {

  private static final String URL_VARIABLE = "AKOMA_DB_URL";
  private static final String USER_VARIABLE = "AKOMA_DB_USER";
  private static final String PASSWORD_VARIABLE = "AKOMA_DB_PASSWORD";

  public DatabaseSettings {
    Objects.requireNonNull(url, "url");
    Objects.requireNonNull(user, "user");
  }

  public static DatabaseSettings fromEnvironment() {
    return new DatabaseSettings(
        requireVariable(URL_VARIABLE),
        requireVariable(USER_VARIABLE),
        System.getenv(PASSWORD_VARIABLE));
  }

  public DataSource toDataSource() {
    PGSimpleDataSource dataSource = new PGSimpleDataSource();
    dataSource.setURL(url);
    dataSource.setUser(user);
    if (password != null) {
      dataSource.setPassword(password);
    }
    return dataSource;
  }

  // A record's generated toString would print the password into any log line.
  @Override
  public String toString() {
    return "DatabaseSettings[url=" + url + ", user=" + user + ", password=****]";
  }

  private static String requireVariable(String name) {
    String value = System.getenv(name);
    if (value == null || value.isBlank()) {
      throw new IllegalStateException("Environment variable " + name + " is not set");
    }
    return value;
  }
}
