package com.amalitech.akoma.db;

import java.util.Optional;

/**
 * The database refused a change because it would break a business rule: a constraint, a
 * restricted delete, or a rule trigger such as class capacity. Carries the rule's name so the
 * caller can tell, for example, a full class from a duplicate email.
 */
public class RuleViolationException extends DataAccessException {

  private static final long serialVersionUID = 1L;

  private final String violatedRule;

  public RuleViolationException(String message, String violatedRule, Throwable cause) {
    super(message, cause);
    this.violatedRule = violatedRule;
  }

  /** The name of the constraint or rule that refused the change, when the database gave one. */
  public Optional<String> violatedRule() {
    return Optional.ofNullable(violatedRule);
  }
}
