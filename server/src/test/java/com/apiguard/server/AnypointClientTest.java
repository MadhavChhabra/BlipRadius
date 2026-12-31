package com.apiguard.server;

import com.apiguard.server.anypoint.AnypointClient;
import com.apiguard.server.anypoint.AnypointCredentials;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Function;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.IntStream;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/// Runs the real client against a local HTTP server that pages the way Anypoint does.
class AnypointClientTest {

    private record Reply(int status, String body) {
    }

    private final Map<String, AtomicInteger> hits = new ConcurrentHashMap<>();
    private Function<URI, Reply> api = uri -> new Reply(404, "{}");
    private HttpServer server;
    private AnypointClient client;

    @BeforeEach
    void start() throws IOException {
        server = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
        server.setExecutor(Executors.newCachedThreadPool());
        server.createContext("/", exchange -> {
            URI uri = exchange.getRequestURI();
            hits.computeIfAbsent(uri.getPath(), k -> new AtomicInteger()).incrementAndGet();
            exchange.getRequestBody().readAllBytes();
            Reply reply = uri.getPath().endsWith("/oauth2/token") && !rejectLogin
                    ? new Reply(200, "{\"access_token\":\"t\",\"expires_in\":3600}")
                    : api.apply(uri);
            byte[] body = reply.body().getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(reply.status(), body.length == 0 ? -1 : body.length);
            exchange.getResponseBody().write(body);
            exchange.close();
        });
        server.start();
        AnypointCredentials creds = new AnypointCredentials("id", "a-secret-value", "", "");
        client = new AnypointClient("http://127.0.0.1:" + server.getAddress().getPort(), 1000, 2, creds);
    }

    private boolean rejectLogin;

    @AfterEach
    void stop() {
        server.stop(0);
    }

    private static int param(URI uri, String name, int fallback) {
        var m = Pattern.compile("[?&]" + name + "=(\\d+)").matcher(uri.toString());
        return m.find() ? Integer.parseInt(m.group(1)) : fallback;
    }

    /// Rows [offset, offset + limit) of [total], never more than [cap] at once.
    private static String rows(URI uri, int total, int cap, Function<Integer, String> row) {
        int offset = param(uri, "offset", 0);
        int end = Math.min(total, offset + Math.min(cap, param(uri, "limit", 100)));
        return IntStream.range(Math.min(offset, end), end).mapToObj(row::apply).collect(Collectors.joining(",", "[", "]"));
    }

    @Test
    void readsManagedApisBeyondTheFirstPage() {
        api = uri -> new Reply(200, "{\"total\":149,\"assets\":" + rows(uri, 149, 100,
                i -> "{\"assetId\":\"api-" + i + "\",\"exchangeAssetName\":\"API " + i + "\",\"apis\":[{\"id\":" + i + "}]}") + "}");

        List<Map<String, Object>> apis = client.apis("org", "env");

        assertEquals(149, apis.size());
        assertEquals("api-148", apis.get(148).get("assetId"));
        assertEquals("API 148", apis.get(148).get("exchangeAssetName"), "the display name sits on the asset");
    }

    @Test
    void readsEveryContractWhenTheServerCapsThePageLower() {
        api = uri -> new Reply(200, "{\"total\":45,\"contracts\":"
                + rows(uri, 45, 20, i -> "{\"id\":" + i + "}") + "}");

        assertEquals(45, client.contracts("org", "env", "1").size());
    }

    @Test
    void readsEveryExchangePageAndKeepsTheFilesOfEachAsset() {
        api = uri -> new Reply(200, rows(uri, 1300, 250, i -> "{\"groupId\":\"g\",\"assetId\":\"a" + i
                + "\",\"version\":\"1.0.0\",\"name\":\"A\",\"icon\":\"big\",\"files\":[{\"classifier\":\"oas\","
                + "\"packaging\":\"zip\",\"externalLink\":\"http://x/" + i + "\"}]}"));

        List<Map<String, Object>> assets = client.exchangeAssets("org");

        assertEquals(1300, assets.size());
        assertFalse(assets.get(0).containsKey("icon"), "only what the sync reads is kept in memory");
        assertEquals(List.of(new AnypointClient.AssetFile("oas", "zip", "http://x/1299")),
                assets.get(1299).get("files"));
    }

    @Test
    void aServerErrorIsRetriedButARefusalIsNot() {
        AtomicInteger calls = new AtomicInteger();
        api = uri -> calls.incrementAndGet() == 1
                ? new Reply(503, "")
                : new Reply(200, "{\"total\":1,\"contracts\":[{\"id\":1}]}");
        assertEquals(1, client.contracts("org", "env", "1").size(), "one bad answer must not lose the contracts");

        calls.set(0);
        api = uri -> {
            calls.incrementAndGet();
            return new Reply(403, "{\"message\":\"Unauthorized\"}");
        };
        assertFalse(client.canReadApis("org", "env"));
        assertEquals(1, calls.get());
    }

    @Test
    void rejectedCredentialsAreExplainedWithoutLeakingTheSecret() {
        rejectLogin = true;
        api = uri -> new Reply(401, "{\"error\":\"invalid a-secret-value\"}");

        RuntimeException e = assertThrows(RuntimeException.class, () -> client.environments("org"));

        assertEquals("Anypoint did not accept this client ID and secret.", AnypointClient.reason(e));
        assertNull(e.getCause());
        assertEquals(1, hits.get("/accounts/api/v2/oauth2/token").get(), "a wrong secret is not retried");
    }

    @Test
    void theDefaultOrganizationIsAskedForOnce() {
        api = uri -> new Reply(200, "{\"user\":{\"organization\":{\"id\":\"org-1\"}}}");

        assertEquals("org-1", client.defaultOrgId());
        assertEquals("org-1", client.defaultOrgId());
        assertEquals(1, hits.get("/accounts/api/me").get());

        client.invalidate();
        client.defaultOrgId();
        assertTrue(hits.get("/accounts/api/me").get() == 2, "new credentials can belong to another organization");
    }
}
