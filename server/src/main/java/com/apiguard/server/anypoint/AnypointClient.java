package com.apiguard.server.anypoint;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpHeaders;
import org.springframework.stereotype.Component;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.HttpServerErrorException;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientResponseException;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Supplier;

@Component
public class AnypointClient {

    private static final Logger log = LoggerFactory.getLogger(AnypointClient.class);

    private final AnypointCredentials creds;
    private final RestClient http;
    private final String baseUrl;

    private String cachedToken;
    private Instant tokenExpiry = Instant.EPOCH;
    private volatile String cachedOrgId;

    private static final int MAX_RETRIES = 5;
    private final int maxRetries;
    private final long minIntervalNanos;
    private final Object throttleLock = new Object();
    private long nextAllowedNanos = System.nanoTime();

    private final AtomicBoolean rateLimited = new AtomicBoolean(false);

    public AnypointClient(
            @Value("${apiguard.anypoint.base-url:https://anypoint.mulesoft.com}") String baseUrl,
            @Value("${apiguard.anypoint.max-requests-per-second:16}") int maxRps,
            @Value("${apiguard.anypoint.max-retries:5}") int maxRetries,
            AnypointCredentials creds) {
        this.creds = creds;
        this.baseUrl = baseUrl;
        this.maxRetries = maxRetries > 0 ? maxRetries : MAX_RETRIES;
        this.minIntervalNanos = 1_000_000_000L / Math.max(1, maxRps);

        org.springframework.http.client.SimpleClientHttpRequestFactory rf =
                new org.springframework.http.client.SimpleClientHttpRequestFactory();
        rf.setConnectTimeout(10_000);
        rf.setReadTimeout(30_000);
        this.http = RestClient.builder().baseUrl(baseUrl).requestFactory(rf).build();

        creds.setOnChange(this::invalidate);
    }

    public synchronized void invalidate() {
        cachedToken = null;
        tokenExpiry = Instant.EPOCH;
        cachedOrgId = null;
    }

    public String baseUrl() {
        return baseUrl;
    }

    public boolean isEnabled() {
        return creds.isConfigured();
    }

    public synchronized String token() {
        if (cachedToken != null && Instant.now().isBefore(tokenExpiry)) {
            return cachedToken;
        }
        if (!creds.isConfigured()) {
            throw new AnypointException("Anypoint credentials are not set.");
        }
        Map<String, Object> resp = login(creds.clientId(), creds.clientSecret());
        cachedToken = resp.get("access_token").toString();
        long expiresIn = resp.get("expires_in") instanceof Number n ? n.longValue() : 3000;
        tokenExpiry = Instant.now().plusSeconds(Math.max(60, expiresIn - 60));
        return cachedToken;
    }

    /// Checks the credentials against Anypoint.
    public void verify(String clientId, String clientSecret) {
        login(clientId, clientSecret);
    }

    @SuppressWarnings("unchecked")
    private Map<String, Object> login(String clientId, String clientSecret) {
        Map<String, Object> resp;
        try {
            resp = withRetry(true, () -> http.post()
                    .uri("/accounts/api/v2/oauth2/token")
                    .body(Map.of("grant_type", "client_credentials",
                            "client_id", clientId, "client_secret", clientSecret))
                    .retrieve()
                    .body(Map.class));
        } catch (HttpClientErrorException.BadRequest | HttpClientErrorException.Unauthorized
                 | HttpClientErrorException.Forbidden e) {
            throw new RejectedException();
        }
        if (resp == null || resp.get("access_token") == null) {
            throw new AnypointException("Anypoint token request returned no access_token");
        }
        return resp;
    }

    /// The organization the Connected App belongs to, cached per set of credentials.
    public String defaultOrgId() {
        String known = cachedOrgId;
        if (known == null) {
            known = readDefaultOrgId();
            cachedOrgId = known;
        }
        return known;
    }

    @SuppressWarnings("unchecked")
    private String readDefaultOrgId() {
        Map<String, Object> me = get("/accounts/api/me", Map.class);
        if (me == null) {
            throw new AnypointException("Could not read /accounts/api/me");
        }
        Object user = me.get("user");
        if (user instanceof Map<?, ?> u) {
            Object org = u.get("organization");
            if (org instanceof Map<?, ?> o && o.get("id") != null) {
                return o.get("id").toString();
            }
            Object orgId = u.get("organizationId");
            if (orgId != null) {
                return orgId.toString();
            }
        }
        throw new AnypointException("Could not determine default org id from /accounts/api/me");
    }

    @SuppressWarnings("unchecked")
    public List<Map<String, Object>> environments(String orgId) {
        Map<String, Object> resp = get("/accounts/api/organizations/" + orgId + "/environments", Map.class);
        List<Map<String, Object>> out = new ArrayList<>();
        if (resp != null && resp.get("data") instanceof List<?> data) {
            for (Object o : data) {
                if (o instanceof Map<?, ?> m) {
                    out.add((Map<String, Object>) m);
                }
            }
        }
        return out;
    }

    private static final int API_MANAGER_PAGE = 100;

    /// Every API instance in the environment. API Manager returns at most 100 assets a page.
    @SuppressWarnings("unchecked")
    public List<Map<String, Object>> apis(String orgId, String envId) {
        List<Map<String, Object>> out = new ArrayList<>();
        for (Map<String, Object> asset : pages(environmentPath(orgId, envId) + "/apis", "assets")) {
            if (asset.get("apis") instanceof List<?> instances) {
                for (Object api : instances) {
                    if (api instanceof Map<?, ?> apiMap) {
                        Map<String, Object> m = new java.util.HashMap<>((Map<String, Object>) apiMap);
                        m.putIfAbsent("assetId", asset.get("assetId"));
                        m.putIfAbsent("exchangeAssetName", asset.get("exchangeAssetName"));
                        out.add(m);
                    }
                }
            }
        }
        return out;
    }

    public List<Map<String, Object>> contracts(String orgId, String envId, String apiInstanceId) {
        return pages(environmentPath(orgId, envId) + "/apis/" + apiInstanceId + "/contracts", "contracts");
    }

    /// Whether these credentials may read API Manager in the environment.
    public boolean canReadApis(String orgId, String envId) {
        try {
            get(environmentPath(orgId, envId) + "/apis?limit=1&offset=0", Map.class);
            return true;
        } catch (RuntimeException e) {
            if (isDenied(e)) {
                return false;
            }
            throw e;
        }
    }

    private static String environmentPath(String orgId, String envId) {
        return "/apimanager/api/v1/organizations/" + orgId + "/environments/" + envId;
    }

    @SuppressWarnings("unchecked")
    private List<Map<String, Object>> pages(String path, String key) {
        List<Map<String, Object>> out = new ArrayList<>();
        int offset = 0;
        while (true) {
            Map<String, Object> resp = get(path + "?limit=" + API_MANAGER_PAGE + "&offset=" + offset, Map.class);
            if (resp == null || !(resp.get(key) instanceof List<?> rows) || rows.isEmpty()) {
                return out;
            }
            for (Object row : rows) {
                if (row instanceof Map<?, ?> m) {
                    out.add((Map<String, Object>) m);
                }
            }
            offset += rows.size();
            boolean last = resp.get("total") instanceof Number total
                    ? offset >= total.intValue()
                    : rows.size() < API_MANAGER_PAGE;
            if (last) {
                return out;
            }
        }
    }

    private static final int EXCHANGE_PAGE = 250;
    private static final int EXCHANGE_MAX_PAGES = 40;
    private static final int EXCHANGE_PARALLEL_PAGES = 5;

    /// Every API asset in Exchange. There is no total and a page takes seconds, so pages are read
    /// in small parallel batches until one comes back short.
    public List<Map<String, Object>> exchangeAssets(String orgId) {
        Map<String, Map<String, Object>> byAsset = new java.util.LinkedHashMap<>();
        ExecutorService pool = Executors.newFixedThreadPool(EXCHANGE_PARALLEL_PAGES);
        try {
            for (int page = 0; page < EXCHANGE_MAX_PAGES; page += EXCHANGE_PARALLEL_PAGES) {
                List<Future<List<Map<String, Object>>>> wave = new ArrayList<>();
                for (int i = 0; i < EXCHANGE_PARALLEL_PAGES; i++) {
                    int offset = (page + i) * EXCHANGE_PAGE;
                    wave.add(pool.submit(() -> exchangePage(orgId, offset)));
                }
                boolean last = false;
                for (Future<List<Map<String, Object>>> f : wave) {
                    List<Map<String, Object>> assets = await(f);
                    for (Map<String, Object> asset : assets) {
                        byAsset.putIfAbsent(asset.get("groupId") + ":" + asset.get("assetId"), asset);
                    }
                    last |= assets.size() < EXCHANGE_PAGE;
                }
                if (last) {
                    return new ArrayList<>(byAsset.values());
                }
            }
            log.warn("Exchange holds more than {} APIs; the rest were not read.",
                    EXCHANGE_MAX_PAGES * EXCHANGE_PAGE);
            return new ArrayList<>(byAsset.values());
        } finally {
            pool.shutdownNow();
        }
    }

    // Pages are over a megabyte, so keep only the fields the sync uses.
    private List<Map<String, Object>> exchangePage(String orgId, int offset) {
        List<?> raw = get("/exchange/api/v2/assets?organizationId=" + orgId
                + "&types=rest-api&types=http-api&types=rest-api-spec&types=soap-api"
                + "&limit=" + EXCHANGE_PAGE + "&offset=" + offset, List.class);
        List<Map<String, Object>> out = new ArrayList<>();
        if (raw != null) {
            for (Object o : raw) {
                if (o instanceof Map<?, ?> asset) {
                    Map<String, Object> slim = new java.util.HashMap<>();
                    for (String key : List.of("groupId", "assetId", "version", "name")) {
                        slim.put(key, asset.get(key));
                    }
                    if (asset.get("files") instanceof List<?>) {
                        slim.put("files", filesOf(asset));
                    }
                    out.add(slim);
                }
            }
        }
        return out;
    }

    private static <T> T await(Future<T> f) {
        try {
            return f.get();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new AnypointException("The Exchange read was interrupted.");
        } catch (ExecutionException e) {
            throw e.getCause() instanceof RuntimeException r ? r : new AnypointException(String.valueOf(e.getCause()));
        }
    }

    public record ExchangeDep(String assetId, String name) {
    }

    @SuppressWarnings("unchecked")
    public List<ExchangeDep> exchangeAssetDependencies(String groupId, String assetId, String version) {
        Map<String, Object> asset = get("/exchange/api/v2/assets/" + groupId + "/" + assetId + "/" + version, Map.class);
        List<ExchangeDep> deps = new ArrayList<>();
        if (asset != null && asset.get("dependencies") instanceof List<?> list) {
            for (Object d : list) {
                if (d instanceof Map<?, ?> dm && dm.get("assetId") != null) {
                    deps.add(new ExchangeDep(dm.get("assetId").toString(), str(dm.get("name"))));
                }
            }
        }
        return deps;
    }

    public record AssetFile(String classifier, String packaging, String externalLink) {
    }

    @SuppressWarnings("unchecked")
    public List<AssetFile> assetFiles(String groupId, String assetId, String version) {
        Map<String, Object> asset = get("/exchange/api/v2/assets/" + groupId + "/" + assetId + "/" + version, Map.class);
        return asset == null ? List.of() : filesOf(asset);
    }

    private static List<AssetFile> filesOf(Map<?, ?> asset) {
        List<AssetFile> out = new ArrayList<>();
        if (asset.get("files") instanceof List<?> list) {
            for (Object f : list) {
                if (f instanceof Map<?, ?> fm) {
                    out.add(new AssetFile(str(fm.get("classifier")), str(fm.get("packaging")),
                            str(fm.get("externalLink"))));
                }
            }
        }
        return out;
    }

    public byte[] downloadSpec(String externalLink) {
        if (externalLink == null || externalLink.isBlank()) {
            return null;
        }
        try {
            // File storage is not the Anypoint API, so the request limit does not apply.
            return withRetry(false, () -> http.get()
                    .uri(java.net.URI.create(externalLink))
                    .retrieve()
                    .body(byte[].class));
        } catch (RuntimeException ex) {
            log.debug("Exchange spec download failed for {}: {}", externalLink, ex.getMessage());
            return null;
        }
    }

    private <T> T get(String uri, Class<T> type) {
        token(); // Fetched up front so a token failure is not retried again as a failed read.
        return withRetry(true, () -> http.get().uri(uri).headers(this::auth).retrieve().body(type));
    }

    private void auth(HttpHeaders headers) {
        headers.setBearerAuth(token());
        headers.set("Accept", "application/json");
    }

    public boolean wasRateLimited() {
        return rateLimited.get();
    }

    public void resetRateLimitFlag() {
        rateLimited.set(false);
    }

    private void throttle() {
        long waitNanos;
        synchronized (throttleLock) {
            long now = System.nanoTime();
            long start = Math.max(now, nextAllowedNanos);
            nextAllowedNanos = start + minIntervalNanos;
            waitNanos = start - now;
        }
        if (waitNanos > 0) {
            try {
                Thread.sleep(waitNanos / 1_000_000L, (int) (waitNanos % 1_000_000L));
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        }
    }

    private static final int MAX_FAULT_RETRIES = 2;

    private <T> T withRetry(boolean throttled, Supplier<T> call) {
        int attempt = 0;
        int faults = 0;
        while (true) {
            if (throttled) {
                throttle();
            }
            try {
                return call.get();
            } catch (HttpClientErrorException.TooManyRequests e) {
                rateLimited.set(true);
                if (attempt >= maxRetries) {
                    throw e;
                }
                long waitMs = retryAfterMillis(e, attempt);
                log.warn("Anypoint rate limit hit; backing off {} ms (retry {}/{})", waitMs, attempt + 1, maxRetries);
                sleepMs(waitMs);
                attempt++;
            } catch (HttpServerErrorException | ResourceAccessException e) {
                // Retry dropped connections, or one failure would lose an API's consumers.
                if (faults >= MAX_FAULT_RETRIES || neverConnected(e)) {
                    throw e;
                }
                sleepMs(400L << faults++);
            }
        }
    }

    private static boolean neverConnected(RuntimeException e) {
        return e.getCause() instanceof java.net.ConnectException
                || e.getCause() instanceof java.net.UnknownHostException;
    }

    public static boolean isDenied(Throwable e) {
        return e instanceof HttpClientErrorException.Forbidden
                || e instanceof HttpClientErrorException.Unauthorized;
    }

    /// Readable reason for a failed call. Never includes the response body.
    public static String reason(Throwable e) {
        if (e instanceof AnypointException) {
            return e.getMessage();
        }
        if (isDenied(e)) {
            return "The Connected App is not allowed to read this.";
        }
        if (e instanceof HttpClientErrorException.TooManyRequests) {
            return "Anypoint limited the request rate.";
        }
        if (e instanceof RestClientResponseException r) {
            return "Anypoint answered with an error (" + r.getStatusCode().value() + ").";
        }
        if (e instanceof ResourceAccessException) {
            return "Anypoint could not be reached.";
        }
        return "Anypoint sent an answer that could not be read.";
    }

    private static long retryAfterMillis(HttpClientErrorException e, int attempt) {
        HttpHeaders h = e.getResponseHeaders();
        if (h != null) {
            Long fromRetryAfter = parseSeconds(h.getFirst("Retry-After"));
            if (fromRetryAfter != null) {
                return clampWait(fromRetryAfter * 1000L);
            }
            Long reset = parseSeconds(h.getFirst("x-ratelimit-reset"));
            if (reset != null) {
                long secs = reset - Instant.now().getEpochSecond();
                if (secs > 0 && secs < 300) {
                    return clampWait(secs * 1000L);
                }
            }
        }

        return clampWait(1000L * (1L << Math.min(attempt + 1, 5)));
    }

    private static Long parseSeconds(String value) {
        if (value == null || value.isBlank()) {
            return null;
        }
        try {
            return Long.parseLong(value.trim());
        } catch (NumberFormatException ex) {
            return null;
        }
    }

    private static long clampWait(long ms) {
        return Math.max(500L, Math.min(ms, 30_000L));
    }

    private static void sleepMs(long ms) {
        try {
            Thread.sleep(ms);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    static String str(Object o) {
        return o == null ? null : o.toString();
    }

    public static final class RejectedException extends AnypointException {
        RejectedException() {
            super("Anypoint did not accept this client ID and secret.");
        }
    }

    public static class AnypointException extends RuntimeException {
        public AnypointException(String message) {
            super(message);
        }
    }
}
