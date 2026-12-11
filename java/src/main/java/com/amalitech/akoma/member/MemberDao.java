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

  List<Member> findAll();

  /** Returns false when no member has that id. */
  boolean update(Member member);

  /** Returns false when no member has that id. */
  boolean delete(int memberId);
}
