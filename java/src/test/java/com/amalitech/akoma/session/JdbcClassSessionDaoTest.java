package com.amalitech.akoma.session;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.amalitech.akoma.db.DataAccessException;
import java.net.URI;
import org.junit.jupiter.api.Test;

/**
 * Unit tests for reading a stored delivery mode back. The database's CHECKs stop these bad rows
 * from existing, so they are fed in directly to prove the DAO still fails with its own exception.
 */
class JdbcClassSessionDaoTest {

  @Test
  void aStoredVirtualClassBecomesAVirtualDelivery() {
    Delivery delivery = JdbcClassSessionDao.toDelivery("VIRTUAL", "https://meet.example.com/a");

    assertEquals(new Delivery.Virtual(URI.create("https://meet.example.com/a")), delivery);
  }

  @Test
  void aVirtualClassWithoutALinkFailsAsADataAccessFailure() {
    assertThrows(DataAccessException.class,
        () -> JdbcClassSessionDao.toDelivery("VIRTUAL", null));
  }

  @Test
  void aMalformedLinkFailsAsADataAccessFailureKeepingTheCause() {
    DataAccessException failure = assertThrows(DataAccessException.class,
        () -> JdbcClassSessionDao.toDelivery("VIRTUAL", "https://bad link"));

    assertInstanceOf(IllegalArgumentException.class, failure.getCause());
  }

  @Test
  void anUnknownDeliveryModeFailsAsADataAccessFailure() {
    assertThrows(DataAccessException.class,
        () -> JdbcClassSessionDao.toDelivery("HYBRID", null));
  }
}
