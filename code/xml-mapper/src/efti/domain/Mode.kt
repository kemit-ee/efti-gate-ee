package efti.domain

import klite.Converter

data class Mode(val code: String) {
  init {
    // UN/ECE Recommendation 19 — mode of transport is a single digit. Characters other than 0-9
    // reach the DB as a `character(1)` and fail the insert with a generic 500 (E5).
    require(code.length == 1 && code[0] in '0'..'9') { "transportMode must be a single digit (UN/ECE Rec.19), got '$code'" }
  }

  companion object {
    val MARINE = Mode("1")
    val RAIL = Mode("2")
    val ROAD = Mode("3")
    val AIR = Mode("4")
    val WATERWAY = Mode("8")

    init {
      Converter.use { Mode(it) }
    }
  }

  override fun toString() = code
}
