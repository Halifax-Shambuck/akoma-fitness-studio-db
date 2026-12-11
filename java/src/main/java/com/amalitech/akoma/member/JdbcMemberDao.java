package com.amalitech.akoma.member;

import com.amalitech.akoma.db.DataAccessException;
import com.amalitech.akoma.db.SqlExceptionTranslator;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import javax.sql.DataSource;

/**
 * Members over JDBC. Every statement is a fixed SQL text with ? placeholders; values only ever
 * travel as parameters, so no input can change the meaning of a statement.
 */
public final class JdbcMemberDao implements MemberDao {

  private static final String INSERT_SQL = """
      INSERT INTO member (full_name, email, phone)
      VALUES (?, ?, ?)
      RETURNING member_id, full_name, email, phone, registered_at
      """;
  private static final String SELECT_BY_ID_SQL = """
      SELECT member_id, full_name, email, phone, registered_at
      FROM member
      WHERE member_id = ?
      """;
  private static final String SELECT_BY_EMAIL_SQL = """
      SELECT member_id, full_name, email, phone, registered_at
      FROM member
      WHERE email = ?
      """;
  private static final String SELECT_ALL_SQL = """
      SELECT member_id, full_name, email, phone, registered_at
      FROM member
      ORDER BY full_name, member_id
      """;
  private static final String UPDATE_SQL = """
      UPDATE member
      SET full_name = ?, email = ?, phone = ?
      WHERE member_id = ?
      """;
  private static final String DELETE_SQL = """
      DELETE FROM member
      WHERE member_id = ?
      """;

  private final DataSource dataSource;

  public JdbcMemberDao(DataSource dataSource) {
    this.dataSource = dataSource;
  }

  @Override
  public Member create(NewMember newMember) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(INSERT_SQL)) {
      statement.setString(1, newMember.fullName());
      statement.setString(2, newMember.email().value());
      statement.setString(3, newMember.phone());
      try (ResultSet row = statement.executeQuery()) {
        if (!row.next()) {
          throw new DataAccessException("Creating a member returned no row");
        }
        return toMember(row);
      }
    } catch (SQLException failure) {
      // No email in the message: it is personal data, and messages end up in logs.
      throw SqlExceptionTranslator.translate("create member", failure);
    }
  }

  @Override
  public Optional<Member> findById(int memberId) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(SELECT_BY_ID_SQL)) {
      statement.setInt(1, memberId);
      try (ResultSet row = statement.executeQuery()) {
        return row.next() ? Optional.of(toMember(row)) : Optional.empty();
      }
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("find member " + memberId, failure);
    }
  }

  @Override
  public Optional<Member> findByEmail(EmailAddress email) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(SELECT_BY_EMAIL_SQL)) {
      statement.setString(1, email.value());
      try (ResultSet row = statement.executeQuery()) {
        return row.next() ? Optional.of(toMember(row)) : Optional.empty();
      }
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("find member by email", failure);
    }
  }

  @Override
  public List<Member> findAll() {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(SELECT_ALL_SQL);
        ResultSet rows = statement.executeQuery()) {
      List<Member> members = new ArrayList<>();
      while (rows.next()) {
        members.add(toMember(rows));
      }
      return List.copyOf(members);
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("list members", failure);
    }
  }

  @Override
  public boolean update(Member member) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(UPDATE_SQL)) {
      statement.setString(1, member.fullName());
      statement.setString(2, member.email().value());
      statement.setString(3, member.phone());
      statement.setInt(4, member.memberId());
      return statement.executeUpdate() == 1;
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("update member " + member.memberId(), failure);
    }
  }

  @Override
  public boolean delete(int memberId) {
    try (Connection connection = dataSource.getConnection();
        PreparedStatement statement = connection.prepareStatement(DELETE_SQL)) {
      statement.setInt(1, memberId);
      return statement.executeUpdate() == 1;
    } catch (SQLException failure) {
      throw SqlExceptionTranslator.translate("delete member " + memberId, failure);
    }
  }

  private static Member toMember(ResultSet row) throws SQLException {
    return new Member(
        row.getInt("member_id"),
        row.getString("full_name"),
        new EmailAddress(row.getString("email")),
        row.getString("phone"),
        row.getObject("registered_at", OffsetDateTime.class));
  }
}
