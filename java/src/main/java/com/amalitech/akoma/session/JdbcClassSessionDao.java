package com.amalitech.akoma.session;

import com.amalitech.akoma.db.DataAccessException;
import com.amalitech.akoma.db.SqlExceptionTranslator;
import java.net.URI;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Types;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import javax.sql.DataSource;

/**
 * Scheduled classes over JDBC. Every statement is a fixed SQL text with ? placeholders; values
 * only ever travel as parameters, so no input can change the meaning of a statement.
 */
public final class JdbcClassSessionDao implements ClassSessionDao {

  private static final String IN_PERSON = "IN_PERSON";
  private static final String VIRTUAL = "VIRTUAL";

  private static final String INSERT_SQL = """
      INSERT INTO class_session
        (class_type_id, trainer_id, starts_at, capacity, delivery_mode, join_url)
      VALUES (?, ?, ?, ?, ?, ?)
      RETURNING session_id, class_type_id, trainer_id, starts_at, capacity,
                delivery_mode, join_url
      """;
  private static final String SELECT_BY_ID_SQL = """
      SELECT session_id, class_type_id, trainer_id, starts_at, capacity, delivery_mode, join_url
      FROM class_session
      WHERE session_id = ?
      """;
  private static final String SELECT_BY_START_SQL = """
      SELECT session_id, class_type_id, trainer_id, starts_at, capacity, delivery_mode, join_url
      FROM class_session
      WHERE starts_at = ?
      ORDER BY session_id
      """;
  private static final String SELECT_ALL_SQL = """
      SELECT session_id, class_type_id, trainer_id, starts_at, capacity, delivery_mode, join_url
      FROM class_session
      ORDER BY starts_at, session_id
      """;
  private static final String UPDATE_SQL = """
      UPDATE class_session
      SET class_type_id = ?, trainer_id = ?, starts_at = ?, capacity = ?,
          delivery_mode = ?, join_url = ?
      WHERE session_id = ?
      """;
  private static final String DELETE_SQL = """
      DELETE FROM class_session
      WHERE session_id = ?
      """;

  private final DataSource dataSource;

  public JdbcClassSessionDao(DataSource dataSource) {
    this.dataSource = dataSource;
  }

  @Override
  public ClassSession create(NewClassSession newSession) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(INSERT_SQL)) {
      statement.setInt(1, newSession.classTypeId());
      statement.setInt(2, newSession.trainerId());
      statement.setObject(3, newSession.startsAt());
      statement.setInt(4, newSession.capacity());
      bindDelivery(statement, 5, 6, newSession.delivery());
      try (ResultSet row = statement.executeQuery()) {
        if (!row.next()) {
          throw new DataAccessException("Scheduling a class returned no row");
        }
        return toSession(row);
      }
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("schedule class at " + newSession.startsAt(), failure);
    }
  }

  @Override
  public Optional<ClassSession> findById(int sessionId) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(SELECT_BY_ID_SQL)) {
      statement.setInt(1, sessionId);
      try (ResultSet row = statement.executeQuery()) {
        return row.next() ? Optional.of(toSession(row)) : Optional.empty();
      }
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("find class " + sessionId, failure);
    }
  }

  @Override
  public List<ClassSession> findStartingAt(OffsetDateTime startsAt) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(SELECT_BY_START_SQL)) {
      statement.setObject(1, startsAt);
      try (ResultSet rows = statement.executeQuery()) {
        return toSessions(rows);
      }
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("find classes starting at " + startsAt, failure);
    }
  }

  @Override
  public List<ClassSession> findAll() {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(SELECT_ALL_SQL);
        ResultSet rows = statement.executeQuery()) {
      return toSessions(rows);
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("list classes", failure);
    }
  }

  @Override
  public boolean update(ClassSession session) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(UPDATE_SQL)) {
      statement.setInt(1, session.classTypeId());
      statement.setInt(2, session.trainerId());
      statement.setObject(3, session.startsAt());
      statement.setInt(4, session.capacity());
      bindDelivery(statement, 5, 6, session.delivery());
      statement.setInt(7, session.sessionId());
      return statement.executeUpdate() == 1;
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("update class " + session.sessionId(), failure);
    }
  }

  @Override
  public boolean delete(int sessionId) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(DELETE_SQL)) {
      statement.setInt(1, sessionId);
      return statement.executeUpdate() == 1;
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("delete class " + sessionId, failure);
    }
  }

  // Exhaustive switch over the sealed Delivery type: no default, so a new variant is a
  // compile error here until it is mapped to its columns.
  private static void bindDelivery(PreparedStatement statement, int modeIndex, int joinUrlIndex,
      Delivery delivery) throws SQLException {
    switch (delivery) {
      case Delivery.InPerson() -> {
        statement.setString(modeIndex, IN_PERSON);
        statement.setNull(joinUrlIndex, Types.VARCHAR);
      }
      case Delivery.Virtual(URI joinUrl) -> {
        statement.setString(modeIndex, VIRTUAL);
        statement.setString(joinUrlIndex, joinUrl.toString());
      }
    }
  }

  private static List<ClassSession> toSessions(ResultSet rows) throws SQLException {
    List<ClassSession> sessions = new ArrayList<>();
    while (rows.next()) {
      sessions.add(toSession(rows));
    }
    return List.copyOf(sessions);
  }

  private static ClassSession toSession(ResultSet row) throws SQLException {
    return new ClassSession(
        row.getInt("session_id"),
        row.getInt("class_type_id"),
        row.getInt("trainer_id"),
        row.getObject("starts_at", OffsetDateTime.class),
        row.getInt("capacity"),
        toDelivery(row.getString("delivery_mode"), row.getString("join_url")));
  }

  // Package-private so the unit test can feed it rows the database's CHECKs would never allow.
  static Delivery toDelivery(String mode, String joinUrl) {
    return switch (mode) {
      case IN_PERSON -> new Delivery.InPerson();
      case VIRTUAL -> new Delivery.Virtual(toJoinUrl(joinUrl));
      default -> throw new DataAccessException("Unknown delivery mode in database: " + mode);
    };
  }

  private static URI toJoinUrl(String joinUrl) {
    if (joinUrl == null) {
      throw new DataAccessException("A virtual class was stored without a join URL");
    }
    try {
      return URI.create(joinUrl);
    } catch (IllegalArgumentException malformed) {
      throw new DataAccessException("A virtual class has a malformed join URL", malformed);
    }
  }
}
