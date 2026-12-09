package edelivery

import org.junit.jupiter.api.Assumptions.assumeTrue
import org.junit.jupiter.api.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TurvisConfigTest {
  private fun load(vararg env: Pair<String, String>) = TurvisConfig.load(mapOf("OWN_GATE_ID" to "EU-EE", *env)::get)

  @Test fun `S13 - with nothing but OWN_GATE_ID set, boot fails because Turvis config is mandatory`() {
    // Pre-S13: default mode was LEGACY, so TURVIS_URL / TURVIS_INTERNAL_TOKEN were optional.
    // Post-S13: Turvis is the only crypto path; both are required even when the mode env var is unset.
    val e = assertFailsWith<IllegalStateException> { load() }
    assertTrue(e.message!!.contains("TURVIS_URL"))
  }

  @Test fun `S13 - the Kotlin-level default stays LEGACY so historical direct construction in tests still compiles`() {
    // The Kotlin default on the data class is LEGACY on purpose: edelivery unit tests build
    // `TurvisConfig(keyHandle = ...)` directly and would otherwise all have to pass mode explicitly.
    // Production goes through load() + parse(), which defaults to TURVIS when the env is unset.
    @Suppress("DEPRECATION")
    assertEquals(TurvisIntegrationMode.LEGACY, TurvisConfig(keyHandle = "EU-EE").mode)
    assertEquals(TurvisIntegrationMode.TURVIS, TurvisIntegrationMode.parse(null))
    assertEquals(TurvisIntegrationMode.TURVIS, TurvisIntegrationMode.parse(""))
  }

  // S13: shadowMaxInflight is vestigial — no shadow path to limit. Kept in the struct for
  // binary compatibility. No boot-level bounds-check matters any more.

  private fun turvis(vararg env: Pair<String, String>) = load(
    "TURVIS_URL" to "http://turvis:8080",
    "TURVIS_INTERNAL_TOKEN" to "t",
    *env,
  )

  @Test fun `payload budget defaults to 40 MiB and accepts 1 to 256 only, the answer limit follows from it`() {
    assertEquals(40, turvis().maxPayloadMib)
    assertEquals(40L * 1024 * 1024, turvis().maxPayloadBytes)
    assertEquals(1, turvis("TURVIS_MAX_PAYLOAD_MIB" to "1").maxPayloadMib)
    assertEquals(256, turvis("TURVIS_MAX_PAYLOAD_MIB" to " 256 ").maxPayloadMib)
    assertEquals(40, turvis("TURVIS_MAX_PAYLOAD_MIB" to "").maxPayloadMib)
    listOf("0", "257", "-1", "big", "1.5").forEach { assertFailsWith<IllegalArgumentException>(it) { turvis("TURVIS_MAX_PAYLOAD_MIB" to it) } }
    assertEquals(true, turvis().maxResponseBytes > 40L * 1024 * 1024 * 4 / 3)
  }

  @Test fun `the msh HTTP cap follows the payload budget and never drops below the klite cap`() {
    assumeTrue(System.getenv("BODY_LIMIT_MB") == null, "BODY_LIMIT_MB is set")
    val mib = 1024L * 1024
    val legacyCap = 10 * mib
    assertEquals(legacyCap, legacyPayloadLimit())
    val config = turvis()
    // 40 MiB of incompressible gzip is ~53.4 MiB of base64, plus the envelope and multipart framing.
    assertEquals(40 * mib * 4 / 3 + 2 * mib, config.maxMshBodyBytes)
    assertEquals(config.maxMshBodyBytes, mshBodyLimit(config))
    assertTrue(mshBodyLimit(config) >= 40 * mib * 4 / 3)
    // Turvis's answer to encrypt/sign carries that attachment: it must still fit the bound the client reads.
    assertTrue(config.maxResponseBytes >= config.maxMshBodyBytes)
    val small = turvis("TURVIS_MAX_PAYLOAD_MIB" to "1")
    assertEquals(legacyCap, mshBodyLimit(small))
  }

  @Test fun `S13 - mode parsing accepts turvis or empty only and names legacy or shadow as removed`() {
    assertEquals(TurvisIntegrationMode.TURVIS, TurvisIntegrationMode.parse(null))
    assertEquals(TurvisIntegrationMode.TURVIS, TurvisIntegrationMode.parse(" "))
    assertEquals(TurvisIntegrationMode.TURVIS, TurvisIntegrationMode.parse("turvis"))
    assertEquals(TurvisIntegrationMode.TURVIS, TurvisIntegrationMode.parse("TURVIS"))
    assertEquals("turvis", TurvisIntegrationMode.TURVIS.wire)
    val legacy = assertFailsWith<IllegalStateException> { TurvisIntegrationMode.parse("legacy") }
    assertTrue(legacy.message!!.contains("S13") || legacy.message!!.contains("Turvis exclusively"))
    val shadow = assertFailsWith<IllegalStateException> { TurvisIntegrationMode.parse("Shadow") }
    assertTrue(shadow.message!!.contains("S13") || shadow.message!!.contains("Turvis exclusively"))
    assertFailsWith<IllegalStateException> { TurvisIntegrationMode.parse("on") }
    assertFailsWith<IllegalStateException> { turvis("TURVIS_INTEGRATION_MODE" to "enabled") }
  }

  @Test fun `S13 - turvis mode needs both URL and token, and the token must be dedicated`() {
    assertFailsWith<IllegalStateException> { load("TURVIS_INTEGRATION_MODE" to "turvis") }
    assertFailsWith<IllegalStateException> { load("TURVIS_INTEGRATION_MODE" to "turvis", "TURVIS_URL" to "http://turvis:8080") }
    assertFailsWith<IllegalStateException> { load("TURVIS_INTEGRATION_MODE" to "turvis", "TURVIS_INTERNAL_TOKEN" to "t") }
    assertFailsWith<IllegalStateException> { load("TURVIS_INTEGRATION_MODE" to "turvis", "TURVIS_URL" to "http://turvis:8080", "TURVIS_INTERNAL_TOKEN" to "") }
    val config = turvis()
    assertEquals("http://turvis:8080", config.baseUrl.toString())
    assertEquals("t", config.internalToken)
    // The token must be dedicated.
    assertFailsWith<IllegalStateException> { turvis("INTERNAL_SERVICE_TOKEN" to "t") }
    turvis("INTERNAL_SERVICE_TOKEN" to "other")
  }

  @Test fun `an unusable Turvis URL is refused without echoing it`() {
    for (url in listOf("ftp://user:pass@turvis", "turvis:8080", "/relative/path", "http://", "http://user:pw@a b")) {
      val e = assertFailsWith<IllegalArgumentException>(url) { load("TURVIS_URL" to url, "TURVIS_INTERNAL_TOKEN" to "t") }
      assertEquals(false, e.message!!.contains("pass") || e.message!!.contains("pw") || e.message!!.contains(url))
    }
  }

  @Test fun `OWN_GATE_ID is required for the key handle`() {
    assertFailsWith<IllegalStateException> { TurvisConfig.load(emptyMap<String, String>()::get) }
  }

  @Test fun `the mock host is refused in prod, production and staging`() {
    for (variable in listOf("ENVIRONMENT", "APP_ENV", "DEPLOY_ENV")) {
      for (value in listOf("prod", "PRODUCTION", "Staging")) {
        val env = arrayOf("TURVIS_URL" to "http://turvis-mock:8091", "TURVIS_INTERNAL_TOKEN" to "t", variable to value)
        assertFailsWith<IllegalStateException>("$variable=$value") { load(*env) }
      }
    }
    assertFailsWith<IllegalStateException> { load("TURVIS_URL" to "http://Turvis-Mock:8091", "TURVIS_INTERNAL_TOKEN" to "t", "ENV" to "prod") }
  }

  @Test fun `fully-qualified and differently written forms of the mock host are refused too`() {
    for (host in listOf("turvis-mock.", "TURVIS-MOCK", "turvis-mock.efti", "turvis-mock.svc.cluster.local", "Turvis-Mock.Efti.Svc.", "turvis-mock.example.com")) {
      assertFailsWith<IllegalStateException>(host) { load("TURVIS_URL" to "http://$host:8091", "TURVIS_INTERNAL_TOKEN" to "t", "ENVIRONMENT" to "prod") }
    }
    assertTrue(TurvisConfig.isMockHost("turvis-mock."))
    assertTrue(TurvisConfig.isMockHost("turvis-mock.svc"))
  }

  @Test fun `similar names that are not the mock are not refused`() {
    for (host in listOf("turvis-mocked", "my-turvis-mock", "turvis", "turvis-mock-2", "evil.example", "127.0.0.1")) {
      load("TURVIS_URL" to "http://$host:8091", "TURVIS_INTERNAL_TOKEN" to "t", "ENVIRONMENT" to "prod")
    }
    assertEquals(false, TurvisConfig.isMockHost(null))
  }

  @Test fun `an unparseable URL fails without echoing it`() {
    val e = assertFailsWith<IllegalArgumentException> { load("TURVIS_URL" to "http://user:pw@a b", "TURVIS_INTERNAL_TOKEN" to "t") }
    assertEquals(false, e.message!!.contains("pw"))
  }

  @Test fun `the mock host is allowed outside prod and staging and other hosts are allowed everywhere`() {
    load("TURVIS_URL" to "http://turvis-mock:8091", "TURVIS_INTERNAL_TOKEN" to "t")
    load("TURVIS_URL" to "http://turvis-mock:8091", "TURVIS_INTERNAL_TOKEN" to "t", "ENVIRONMENT" to "dev")
    load("TURVIS_URL" to "http://turvis-mock:8091", "TURVIS_INTERNAL_TOKEN" to "t", "APP_ENV" to "test")
    load("TURVIS_URL" to "http://turvis:8080", "TURVIS_INTERNAL_TOKEN" to "t", "ENVIRONMENT" to "prod")
    load("TURVIS_URL" to "https://turvis.example/turvis-mock", "TURVIS_INTERNAL_TOKEN" to "t", "ENVIRONMENT" to "staging")
    assertTrue(true)
  }

  @Test fun `every environment name that is set counts, so one variable cannot hide another`() {
    assertEquals(setOf("prod", "dev"), TurvisConfig.environments(mapOf("ENVIRONMENT" to " Prod ", "APP_ENV" to "dev")::get))
    assertEquals(setOf("dev"), TurvisConfig.environments(mapOf("ENVIRONMENT" to "", "APP_ENV" to "dev")::get))
    assertEquals(setOf("staging"), TurvisConfig.environments(mapOf("DEPLOY_ENV" to "staging")::get))
    assertEquals(setOf("test", "prod"), TurvisConfig.environments(mapOf("ENV" to "test, PROD")::get))
    assertEquals(emptySet(), TurvisConfig.environments(emptyMap<String, String>()::get))
    assertFailsWith<IllegalStateException> { load("TURVIS_URL" to "http://turvis-mock:8091", "TURVIS_INTERNAL_TOKEN" to "t", "APP_ENV" to "dev", "DEPLOY_ENV" to "prod") }
    assertFailsWith<IllegalStateException> { load("TURVIS_URL" to "http://turvis-mock:8091", "TURVIS_INTERNAL_TOKEN" to "t", "ENV" to "dev,staging") }
  }
}
