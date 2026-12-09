package efti.domain

import klite.Converter

data class DangerousGoods(val code: String) {
  init {
    // ADR dangerous-goods category is one character, optionally followed by a letter ("1a").
    // Longer values reach the DB as a `character varying(2)` and fail the insert with a generic 500 (E5).
    require(code.length in 1..2) { "dangerousGoods code must be 1 or 2 characters (ADR category), got '$code'" }
  }

  companion object {
    val EXTREME = DangerousGoods("0")
    val HIGH = DangerousGoods("1")
    val EXPLOSIVES = DangerousGoods("1a")
    val MEDIUM = DangerousGoods("2")
    val LOW = DangerousGoods("3")
    val PACKAGING = DangerousGoods("4")

    init {
      Converter.use { DangerousGoods(it) }
    }
  }

  override fun toString() = code
}
