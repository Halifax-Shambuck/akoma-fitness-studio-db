package com.amalitech.akoma;

import com.amalitech.akoma.db.DatabaseSettings;
import com.amalitech.akoma.db.RuleViolationException;
import com.amalitech.akoma.member.EmailAddress;
import com.amalitech.akoma.member.JdbcMemberDao;
import com.amalitech.akoma.member.Member;
import com.amalitech.akoma.member.MemberDao;
import com.amalitech.akoma.member.NewMember;
import com.amalitech.akoma.session.ClassSession;
import com.amalitech.akoma.session.ClassSessionDao;
import com.amalitech.akoma.session.Delivery;
import com.amalitech.akoma.session.JdbcClassSessionDao;
import com.amalitech.akoma.session.NewClassSession;
import java.net.URI;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.Optional;
import javax.sql.DataSource;

/**
 * Exercises both data-access objects against the seeded database: full create, read, update
 * and delete, then the business rules refusing bad changes. Removes everything it creates, so
 * it can be run repeatedly.
 */
public final class Demo {

  // Rows created by sql/04_seed.sql that the demo relies on. If the seed changes, these are the
  // only lines to update; a missing row stops the demo with a message saying how to restore it.
  private static final EmailAddress SEEDED_MEMBER_WITH_HISTORY =
      new EmailAddress("kwame.o@example.com");
  private static final OffsetDateTime SEEDED_FULL_CLASS_START =
      OffsetDateTime.parse("2025-02-07T12:00Z");
  private static final OffsetDateTime SEEDED_VIRTUAL_CLASS_START =
      OffsetDateTime.parse("2025-02-28T18:00Z");

  private static final String INJECTION_ATTEMPT = "Robert'); DROP TABLE member; --";
  private static final URI DEMO_JOIN_URL = URI.create("https://meet.example.com/akoma/demo");
  private static final int DEMO_CAPACITY = 20;
  private static final int DEMO_CAPACITY_RAISED = 25;
  private static final int CAPACITY_BELOW_BOOKINGS = 5;
  private static final int DAYS_AHEAD = 30;

  private final MemberDao members;
  private final ClassSessionDao sessions;

  public Demo(MemberDao members, ClassSessionDao sessions) {
    this.members = members;
    this.sessions = sessions;
  }

  public static void main(String[] args) {
    DataSource dataSource = DatabaseSettings.fromEnvironment().toDataSource();
    new Demo(new JdbcMemberDao(dataSource), new JdbcClassSessionDao(dataSource)).run();
  }

  public void run() {
    demonstrateMemberCrud();
    demonstrateInjectionIsHarmless();
    demonstrateMemberRules();
    demonstrateSessionCrud();
    demonstrateSessionRules();
  }

  private void demonstrateMemberCrud() {
    section("Member: create, read, update, delete");
    Member created =
        members.create(new NewMember("Demo Member", uniqueDemoEmail("Demo"), "0240000099"));
    show("created (email stored lower case)", created);
    show("read back", members.findById(created.memberId()).orElseThrow());
    show("phone updated", members.update(created.withPhone("0240000098")));
    show("read back", members.findById(created.memberId()).orElseThrow());
    show("deleted", members.delete(created.memberId()));
    show("read after delete", members.findById(created.memberId()));
  }

  private void demonstrateInjectionIsHarmless() {
    section("SQL injection attempt, passed as a parameter");
    Member stored = members.create(
        new NewMember(INJECTION_ATTEMPT, uniqueDemoEmail("bobby"), "0240000097"));
    show("stored the name as plain text", stored.fullName());
    show("member table still there, members", members.findAll().size());
    show("deleted", members.delete(stored.memberId()));
  }

  private void demonstrateMemberRules() {
    section("Member: rules the database enforces");
    attempt("register another member with Kwame's email in capitals", () -> members.create(
        new NewMember("Kwame Again", new EmailAddress("KWAME.O@EXAMPLE.COM"), "0201234567")));
    Member kwame = requireSeeded(members.findByEmail(SEEDED_MEMBER_WITH_HISTORY),
        "member " + SEEDED_MEMBER_WITH_HISTORY);
    attempt("delete Kwame, who has plan and booking history",
        () -> members.delete(kwame.memberId()));
  }

  private void demonstrateSessionCrud() {
    section("Class session: create, read, update, delete (a virtual class)");
    ClassSession template = seededClassStartingAt(SEEDED_VIRTUAL_CLASS_START);
    OffsetDateTime start =
        OffsetDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MINUTES).plusDays(DAYS_AHEAD);
    ClassSession created = sessions.create(new NewClassSession(template.classTypeId(),
        template.trainerId(), start, DEMO_CAPACITY, new Delivery.Virtual(DEMO_JOIN_URL)));
    show("created", created);
    show("capacity raised", sessions.update(created.withCapacity(DEMO_CAPACITY_RAISED)));
    show("read back", sessions.findById(created.sessionId()).orElseThrow());
    show("deleted (nobody had booked)", sessions.delete(created.sessionId()));
    show("read after delete", sessions.findById(created.sessionId()));
  }

  private void demonstrateSessionRules() {
    section("Class session: rules the database enforces");
    ClassSession fullClass = seededClassStartingAt(SEEDED_FULL_CLASS_START);
    show("Strength, 7 Feb 12:00 (8 of 8 booked)", fullClass);
    attempt("lower its capacity to " + CAPACITY_BELOW_BOOKINGS,
        () -> sessions.update(fullClass.withCapacity(CAPACITY_BELOW_BOOKINGS)));
    attempt("delete it while it has bookings", () -> sessions.delete(fullClass.sessionId()));
    attempt("schedule its trainer into a second class at the same time",
        () -> sessions.create(new NewClassSession(fullClass.classTypeId(),
            fullClass.trainerId(), fullClass.startsAt(), fullClass.capacity(),
            new Delivery.InPerson())));
  }

  private ClassSession seededClassStartingAt(OffsetDateTime start) {
    return requireSeeded(sessions.findStartingAt(start).stream().findFirst(),
        "class starting at " + start);
  }

  private static <T> T requireSeeded(Optional<T> found, String description) {
    return found.orElseThrow(() -> new IllegalStateException(
        "Seeded " + description + " not found: rebuild the database with sql/rebuild.sql"));
  }

  // A fresh address on every run, so rerunning the demo never clashes with member_email_unique.
  // The mixed-case domain shows that the email is stored lower case.
  private static EmailAddress uniqueDemoEmail(String prefix) {
    return new EmailAddress(prefix + "." + System.currentTimeMillis() + "@Example.com");
  }

  // A refusal is the expected outcome here, so it is reported, not rethrown. An unexpected
  // success means a rule is broken, so it stops the demo with a non-zero exit, as does any
  // other failure.
  private static void attempt(String description, Runnable change) {
    try {
      change.run();
    } catch (RuleViolationException refusal) {
      String rule = refusal.violatedRule().orElse("an unnamed rule");
      System.out.println("  refused: " + description + "  [rule: " + rule + "]");
      return;
    }
    throw new IllegalStateException("The database should have refused: " + description);
  }

  private static void section(String title) {
    System.out.println();
    System.out.println("== " + title);
  }

  private static void show(String label, Object value) {
    System.out.println("  " + label + ": " + value);
  }
}
