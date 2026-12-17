import { assertEquals, assertStringIncludes } from "jsr:@std/assert";
import { operatorEndpointUrl, operatorEndpointUrlOk } from "../_shared/operatorEndpointUrl.ts";

Deno.test("operator endpoint accepts HTTPS and plaintext loopback validation URLs", () => {
  for (const url of [
    "https://scanner.example/scan",
    "https://scanner.example:8443/scan",
    "http://127.0.0.1:8080/scan",
    "http://localhost:8080/scan",
    "http://[::1]:8080/scan",
  ]) {
    assertEquals(operatorEndpointUrlOk(url), true, url);
    assertEquals(operatorEndpointUrl(url), url);
  }
});

Deno.test("operator endpoint refuses plaintext non-loopback and smuggled URL parts", () => {
  for (const url of [
    "http://scanner.example/scan",
    "http://192.0.2.10/scan",
    "https://user:pass@scanner.example/scan",
    "https://user@scanner.example/scan",
    "https://@scanner.example/scan",
    "https://scanner.example/scan?x=1",
    "https://scanner.example/scan#fragment",
    " https://scanner.example/scan",
    "https://scanner.example/scan ",
    "ftp://scanner.example/scan",
    "not-a-url",
    "https:scanner.example/scan",
    "https:////scanner.example/scan",
    "",
  ]) {
    assertEquals(operatorEndpointUrlOk(url), false, url);
    assertEquals(operatorEndpointUrl(url), null);
  }
});

Deno.test("operator endpoint hostname parsing cannot disguise loopback", () => {
  assertEquals(operatorEndpointUrlOk("http://localhost.evil.example/scan"), false);
  assertEquals(operatorEndpointUrlOk("http://127.0.0.1.evil.example/scan"), false);
  assertEquals(operatorEndpointUrlOk("http://128.0.0.1/scan"), false);
});

Deno.test("attachment scanning validates its endpoint before any scanner fetch", async () => {
  const source = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertStringIncludes(source, "operatorEndpointUrl(configuredScanUrl)");
  assertStringIncludes(source, "if (configuredScanUrl) return json({ error: 'server_config' }, 500)");
  const validation = source.indexOf("operatorEndpointUrl(configuredScanUrl)");
  const scannerFetch = source.indexOf("fetch(scanUrl");
  assertEquals(validation >= 0, true);
  assertEquals(scannerFetch > validation, true);
});
