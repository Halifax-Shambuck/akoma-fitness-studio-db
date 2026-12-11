package com.amalitech.akoma.member;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.amalitech.akoma.db.RuleViolationException;
import com.amalitech.akoma.db.TransactionPerTest;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

/** Runs against the seeded database; every test is rolled back. */
class JdbcMemberDaoIntegrationTest {

  private static final EmailAddress KWAME = new EmailAddress("kwame.o@example.com");
  private static final int UNKNOWN_ID = -1;

  private TransactionPerTest transaction;
  private MemberDao members;

  @BeforeEach
  void beginTransaction() throws SQLException {
    transaction = TransactionPerTest.begin();
    members = new JdbcMemberDao(transaction.dataSource());
  }

  @AfterEach
  void rollBack() throws SQLException {
    transaction.close();
  }

  @Test
  void createStoresTheMemberWithAnIdAndRegistrationTime() {
    NewMember newMember = newMember("ama.test@example.com");

    Member created = members.create(newMember);

    assertAll(
        () -> assertTrue(created.memberId() > 0),
        () -> assertEquals("Test Member", created.fullName()),
        () -> assertEquals(newMember.email(), created.email()),
        () -> assertEquals("0240000123", created.phone()));
  }

  @Test
  void findByIdReadsBackWhatWasCreated() {
    Member created = members.create(newMember("read.back@example.com"));

    assertEquals(created, members.findById(created.memberId()).orElseThrow());
  }

  @Test
  void findByIdIsEmptyForAnUnknownMember() {
    assertTrue(members.findById(UNKNOWN_ID).isEmpty());
  }

  @Test
  void findByEmailFindsTheSeededMemberWhicheverCaseIsTyped() {
    Member kwame = members.findByEmail(new EmailAddress("KWAME.O@Example.com")).orElseThrow();

    assertEquals(KWAME, kwame.email());
  }

  @Test
  void findByEmailIsEmptyForAnUnknownEmail() {
    assertTrue(members.findByEmail(new EmailAddress("nobody@example.com")).isEmpty());
  }

  @Test
  void findAllIncludesTheSeededMembers() {
    assertTrue(members.findAll().stream().anyMatch(member -> member.email().equals(KWAME)));
  }

  @Test
  void updateChangesTheStoredPhone() {
    Member created = members.create(newMember("new.phone@example.com"));

    boolean updated = members.update(created.withPhone("0559999999"));

    assertAll(
        () -> assertTrue(updated),
        () -> assertEquals("0559999999",
            members.findById(created.memberId()).orElseThrow().phone()));
  }

  @Test
  void updateReportsAnUnknownMember() {
    Member unknown = new Member(UNKNOWN_ID, "Nobody", new EmailAddress("nobody@example.com"),
        "0240000125", OffsetDateTime.now());

    assertFalse(members.update(unknown));
  }

  @Test
  void deleteRemovesAMemberWithNoHistory() {
    Member created = members.create(newMember("short.stay@example.com"));

    boolean deleted = members.delete(created.memberId());

    assertAll(
        () -> assertTrue(deleted),
        () -> assertTrue(members.findById(created.memberId()).isEmpty()));
  }

  @Test
  void deleteReportsAnUnknownMember() {
    assertFalse(members.delete(UNKNOWN_ID));
  }

  @Test
  void aNameContainingSqlIsStoredAsPlainText() {
    String hostileName = "Robert'); DROP TABLE member; --";

    Member created = members.create(
        new NewMember(hostileName, new EmailAddress("bobby@example.com"), "0240000124"));

    assertEquals(hostileName, members.findById(created.memberId()).orElseThrow().fullName());
  }

  @Test
  void anExistingEmailInAnyCaseIsRefused() {
    NewMember duplicate =
        new NewMember("Kwame Again", new EmailAddress("KWAME.O@EXAMPLE.COM"), "0201234567");

    RuleViolationException refusal =
        assertThrows(RuleViolationException.class, () -> members.create(duplicate));

    assertEquals("member_email_unique", refusal.violatedRule().orElseThrow());
  }

  @ParameterizedTest
  @ValueSource(strings = {"244332211", "02443322110", "02443x2211"})
  void aMalformedPhoneIsRefused(String phone) {
    NewMember badPhone = new NewMember("Bad Phone", new EmailAddress("bad@example.com"), phone);

    RuleViolationException refusal =
        assertThrows(RuleViolationException.class, () -> members.create(badPhone));

    assertEquals("member_phone_format", refusal.violatedRule().orElseThrow());
  }

  @Test
  void aMemberWithHistoryCannotBeDeleted() {
    Member kwame = members.findByEmail(KWAME).orElseThrow();

    RuleViolationException refusal =
        assertThrows(RuleViolationException.class, () -> members.delete(kwame.memberId()));

    // Kwame has both plan history and bookings; whichever RESTRICT key PostgreSQL checks first
    // refuses the delete, so either history table's foreign key is a correct answer.
    assertTrue(refusal.violatedRule().orElseThrow().endsWith("_member_fk"));
  }

  private static NewMember newMember(String email) {
    return new NewMember("Test Member", new EmailAddress(email), "0240000123");
  }
}
