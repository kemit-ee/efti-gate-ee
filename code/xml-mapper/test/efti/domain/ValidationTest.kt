package efti.domain

import org.junit.jupiter.api.Assertions.assertDoesNotThrow
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Test

/**
 * E5: the DB has `character(1)` for transportMode and `character varying(2)` for dangerousGoods.
 * Before these init blocks, a longer value reached the DB and failed the insert with a generic 500.
 */
class ValidationTest {
  @Test fun modeRejectsLongerThanOneChar() {
    assertThrows(IllegalArgumentException::class.java) { Mode("12") }
    assertThrows(IllegalArgumentException::class.java) { Mode("road") }
    assertThrows(IllegalArgumentException::class.java) { Mode("") }
  }

  @Test fun modeRejectsNonDigit() {
    assertThrows(IllegalArgumentException::class.java) { Mode("a") }
    assertThrows(IllegalArgumentException::class.java) { Mode(" ") }
  }

  @Test fun modeAcceptsSingleDigit() {
    assertDoesNotThrow { Mode("0") }
    assertDoesNotThrow { Mode("5") }
    assertDoesNotThrow { Mode("9") }
  }

  @Test fun dangerousGoodsRejectsLongerThanTwo() {
    assertThrows(IllegalArgumentException::class.java) { DangerousGoods("12a") }
    assertThrows(IllegalArgumentException::class.java) { DangerousGoods("extreme") }
    assertThrows(IllegalArgumentException::class.java) { DangerousGoods("") }
  }

  @Test fun dangerousGoodsAcceptsOneOrTwo() {
    assertDoesNotThrow { DangerousGoods("0") }
    assertDoesNotThrow { DangerousGoods("1a") }
  }
}
