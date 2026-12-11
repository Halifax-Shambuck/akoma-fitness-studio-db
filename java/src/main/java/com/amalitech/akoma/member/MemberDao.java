package com.amalitech.akoma.member;

import java.util.List;
import java.util.Optional;

/**
 * Create, read, update and delete for members. A change the database refuses on a business
 * rule (a duplicate email, a member with booking history) raises
 * {@link com.amalitech.akoma.db.RuleViolationException} naming the rule.
 */
public interface MemberDao {

  Member create(NewMember newMember);

  Optional<Member> findById(int memberId);

  /** Looks a member up by email, their unique natural key. */
  Optional<Member> findByEmail(EmailAddress email);

  /**
   * Loads every member, unpaged, sorted by name and then id. No index supports that order, so
   * the database sorts the whole table: fine for a studio's membership, and a paged lookup should
   * replace this before the list grows large.
   */
  List<Member> findAll();

  /** Returns false when no member has that id. */
  boolean update(Member member);

  /** Returns false when no member has that id. */
  boolean delete(int memberId);
}
