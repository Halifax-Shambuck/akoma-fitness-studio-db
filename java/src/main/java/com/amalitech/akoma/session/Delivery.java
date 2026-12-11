package com.amalitech.akoma.session;

import java.net.URI;
import java.util.Objects;

/**
 * How a class is delivered. A closed set of variants: a virtual class always carries its join
 * link and an in-person class never has one, mirroring the database rule
 * {@code class_session_join_url_iff_virtual}. Adding a variant later (for example hybrid) makes
 * every exhaustive switch over it fail to compile until it is handled.
 */
public sealed interface Delivery {

  record InPerson() implements Delivery {
  }

  record Virtual(URI joinUrl) implements Delivery {

    public Virtual {
      Objects.requireNonNull(joinUrl, "joinUrl");
    }
  }
}
