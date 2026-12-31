package com.apiguard.server;

import com.apiguard.core.blast.ManifestLoader;
import com.apiguard.server.anypoint.AnypointClient;
import com.apiguard.server.anypoint.AnypointCredentials;
import com.apiguard.server.anypoint.AnypointSyncService;
import com.apiguard.server.domain.DependencyEdgeEntity;
import com.apiguard.server.repo.ApiRepository;
import com.apiguard.server.repo.DependencyManifestRepository;
import com.apiguard.server.repo.SpecVersionRepository;
import com.apiguard.server.service.ManifestService;
import com.apiguard.server.service.SpecArchiveService;
import com.apiguard.server.service.SpecStore;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.client.HttpClientErrorException;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/// Syncs where part of the organization cannot be read.
@SpringBootTest
class AnypointSyncGapsTest {

    @Autowired
    ManifestService manifests;
    @Autowired
    DependencyManifestRepository manifestRows;
    @Autowired
    ApiRepository apis;
    @Autowired
    SpecVersionRepository specRows;
    @Autowired
    AnypointCredentials creds;
    @Autowired
    SpecStore specStore;
    @Autowired
    SpecArchiveService specArchive;
    @Autowired
    TransactionTemplate tx;

    private final class Org extends AnypointClient {
        /// Environment name to the APIs managed in it.
        final Map<String, List<String>> managed = new LinkedHashMap<>();
        /// API to its contracts, as "consumer" or "consumer:STATUS".
        final Map<String, List<String>> contracts = new HashMap<>();
        final Set<String> deniedEnvironments = new HashSet<>();
        final Set<String> brokenApis = new HashSet<>();
        List<Map<String, Object>> assets = List.of();
        final List<String> downloads = new ArrayList<>();

        Org() {
            super("http://localhost", 1000, 2, creds);
        }

        @Override
        public boolean isEnabled() {
            return true;
        }

        @Override
        public List<Map<String, Object>> environments(String orgId) {
            return managed.keySet().stream().map(n -> Map.<String, Object>of("id", n, "name", n)).toList();
        }

        @Override
        public List<Map<String, Object>> apis(String orgId, String envId) {
            if (deniedEnvironments.contains(envId)) {
                throw HttpClientErrorException.create(HttpStatus.FORBIDDEN, "Forbidden",
                        HttpHeaders.EMPTY, new byte[0], null);
            }
            return managed.get(envId).stream().map(a -> Map.<String, Object>of("id", a, "assetId", a)).toList();
        }

        @Override
        public List<Map<String, Object>> contracts(String orgId, String envId, String api) {
            if (brokenApis.contains(api)) {
                throw new AnypointException("unreadable");
            }
            return contracts.getOrDefault(api, List.of()).stream().map(c -> {
                String[] parts = c.split(":");
                return Map.<String, Object>of("status", parts.length > 1 ? parts[1] : "APPROVED",
                        "application", Map.of("name", parts[0]));
            }).toList();
        }

        @Override
        public List<Map<String, Object>> exchangeAssets(String orgId) {
            return assets;
        }

        @Override
        public List<AssetFile> assetFiles(String groupId, String assetId, String version) {
            throw new AssertionError("the asset list already carries the files of " + assetId);
        }

        @Override
        public synchronized byte[] downloadSpec(String link) {
            downloads.add(link);
            if (link.endsWith(".broken")) {
                return "#%RAML 1.0\ntitle: T\nnot-a-key: 1\n".getBytes(StandardCharsets.UTF_8);
            }
            if (link.endsWith(".swagger")) {
                return "{\"swagger\":\"2.0\",\"info\":{\"title\":\"T\",\"version\":\"1\"},\"paths\":{\"/from-swagger\":{\"get\":{\"responses\":{\"200\":{\"description\":\"ok\"}}}}}}"
                        .getBytes(StandardCharsets.UTF_8);
            }
            return "#%RAML 1.0\ntitle: T\nversion: v1\n/x:\n  get:\n".getBytes(StandardCharsets.UTF_8);
        }

        AnypointSyncService.SyncResult sync() {
            return service(this, 10).sync();
        }
    }

    private AnypointSyncService service(AnypointClient client, int maxSpecs) {
        return new AnypointSyncService(client, manifests, apis, creds, specStore, specArchive, 0, maxSpecs);
    }

    private Org org(String environment) {
        creds.update("cid", "secret", "org", environment);
        return new Org();
    }

    @AfterEach
    void forgetContracts() {
        manifests.syncContracts(Map.of(), true);
        creds.clear();
    }

    private List<String> edgesOf(String consumer) {
        return tx.execute(s -> manifestRows.findByConsumer(consumer)
                .map(m -> m.getEdges().stream().map(AnypointSyncGapsTest::describe).sorted().toList())
                .orElse(null));
    }

    private static String describe(DependencyEdgeEntity e) {
        return e.getApiName() + " " + e.getEndpoint() + (e.getField() == null ? "" : " " + e.getField());
    }

    @Test
    void readsEveryEnvironmentAndSaysWhichAreOutOfReach() {
        Org org = org("");
        org.managed.put("DEV", List.of("hon-a-sapi"));
        org.managed.put("PROD", List.of("hon-b-sapi"));
        org.managed.put("TEST", List.of("hon-c-sapi"));
        org.deniedEnvironments.add("PROD");
        org.contracts.put("hon-a-sapi", List.of("hon-dev-app"));
        org.contracts.put("hon-c-sapi", List.of("hon-test-app"));

        AnypointSyncService.SyncResult r = org.sync();

        assertEquals("DEV and TEST", r.environmentName());
        assertEquals(List.of("hon-a-sapi *"), edgesOf("hon-dev-app"));
        assertEquals(List.of("hon-c-sapi *"), edgesOf("hon-test-app"));
        assertEquals("The Connected App cannot read API Manager in PROD, so consumers there are not on the map.",
                r.note());
        assertNull(manifestRows.findByConsumer("hon-dev-app").orElseThrow().getOwnerTeam(),
                "an environment is not a team");
    }

    @Test
    void aMisspelledEnvironmentIsAnErrorNotAnotherEnvironment() {
        Org org = org("Productoin");
        org.managed.put("DEV", List.of("hon-a-sapi"));
        org.managed.put("Production", List.of());

        RuntimeException e = assertThrows(RuntimeException.class, org::sync);

        assertEquals("There is no environment called Productoin. This organization has DEV and Production.",
                e.getMessage());
    }

    @Test
    void onlyApprovedContractsAreDependencies() {
        Org org = org("DEV");
        org.managed.put("DEV", List.of("hon-a-sapi"));
        org.contracts.put("hon-a-sapi", List.of("hon-ok-app", "hon-waiting-app:PENDING", "hon-gone-app:REVOKED"));

        AnypointSyncService.SyncResult r = org.sync();

        assertEquals(1, r.contracts());
        assertEquals(List.of("hon-ok-app"), r.consumers());
        assertNull(edgesOf("hon-waiting-app"));
        assertNull(edgesOf("hon-gone-app"));
        assertNull(r.note());
    }

    @Test
    void aSecondSyncKeepsWhatARepositoryScanFound() {
        Org org = org("DEV");
        org.managed.put("DEV", List.of("hon-a-sapi", "hon-b-sapi"));
        org.contracts.put("hon-a-sapi", List.of("hon-orders-papi"));
        org.contracts.put("hon-b-sapi", List.of("hon-orders-papi"));
        org.sync();
        manifests.ingestDependency(ManifestLoader.loadDependency("""
                consumer: hon-orders-papi
                owner_team: orders
                depends_on:
                  - api: hon-a-sapi
                    endpoints:
                      - path: "GET /orders"
                        fields: [total]
                """));
        List<String> scanned = List.of("hon-a-sapi GET /orders total", "hon-b-sapi *");
        assertEquals(scanned, edgesOf("hon-orders-papi"), "a scan must not drop the contract it knows nothing about");

        // The repository has not changed, so the next sync skips it.
        org.sync();

        assertEquals(scanned, edgesOf("hon-orders-papi"), "a contract must not replace the fields a scan found");
        assertEquals("orders", manifestRows.findByConsumer("hon-orders-papi").orElseThrow().getOwnerTeam());

        org.contracts.clear();
        org.sync();
        assertEquals(List.of("hon-a-sapi GET /orders total"), edgesOf("hon-orders-papi"));
        manifestRows.delete(manifestRows.findByConsumer("hon-orders-papi").orElseThrow());
    }

    @Test
    void aRevokedContractLeavesTheMapButAnUnreadableOneDoesNot() {
        Org org = org("DEV");
        org.managed.put("DEV", List.of("hon-a-sapi", "hon-b-sapi"));
        org.contracts.put("hon-a-sapi", List.of("hon-first-app"));
        org.contracts.put("hon-b-sapi", List.of("hon-second-app"));
        org.sync();

        org.brokenApis.add("hon-a-sapi");
        AnypointSyncService.SyncResult partial = org.sync();
        assertEquals(List.of("hon-a-sapi *"), edgesOf("hon-first-app"));
        assertEquals("Contracts could not be read for 1 API, so some consumers may be missing.", partial.note());

        org.brokenApis.clear();
        org.contracts.put("hon-a-sapi", List.of("hon-first-app:REVOKED"));
        org.sync();
        assertNull(edgesOf("hon-first-app"));
        assertEquals(List.of("hon-b-sapi *"), edgesOf("hon-second-app"));
    }

    @Test
    void losingAccessToEveryEnvironmentErasesNothing() {
        Org org = org("DEV");
        org.managed.put("DEV", List.of("hon-a-sapi"));
        org.contracts.put("hon-a-sapi", List.of("hon-first-app"));
        org.sync();

        org.deniedEnvironments.add("DEV");
        org.sync();

        assertEquals(List.of("hon-a-sapi *"), edgesOf("hon-first-app"));
    }

    @Test
    void cancellingKeepsWhatWasThere() {
        Org org = org("DEV");
        org.managed.put("DEV", List.of("hon-a-sapi"));
        org.contracts.put("hon-a-sapi", List.of("hon-first-app"));
        org.sync();

        service(org, 10).sync(label -> {
        }, () -> true);

        assertEquals(List.of("hon-a-sapi *"), edgesOf("hon-first-app"));
    }

    @Test
    void readsTheSpecsOfApisWithConsumersFirstAndEachVersionOnce() {
        Org org = org("DEV");
        org.managed.put("DEV", List.of("hon-spec-b", "hon-spec-c"));
        org.contracts.put("hon-spec-c", List.of("hon-first-app"));
        org.assets = List.of(asset("hon-spec-a"), asset("hon-spec-b"), asset("hon-spec-c"));

        AnypointSyncService.SyncResult r = service(org, 2).sync();

        assertEquals(Set.of("hon-spec-c", "hon-spec-b"), Set.copyOf(org.downloads));
        assertEquals(2, r.specs());
        assertEquals("API specs left for the next sync: 1.", r.note());

        org.downloads.clear();
        service(org, 2).sync();
        assertEquals(List.of("hon-spec-a"), org.downloads, "a stored version is not fetched again");
        assertFalse(specStore.latestLabels().isEmpty());
        assertTrue(apis.findByName("hon-spec-a").isPresent());
    }

    @Test
    void readsAnypointsOpenApiCopyWhenTheRamlIsInvalid() {
        Org org = org("DEV");
        org.managed.put("DEV", List.of());
        org.assets = List.of(Map.of("groupId", "g", "assetId", "hon-bad-raml", "version", "1.0.0", "name", "n",
                "files", List.of(new AnypointClient.AssetFile("oas", "zip", "x.swagger"),
                        new AnypointClient.AssetFile("fat-raml", "zip", "x.broken"))));

        AnypointSyncService.SyncResult r = org.sync();

        assertEquals(List.of("x.broken", "x.swagger"), org.downloads);
        assertEquals(1, r.specs());
        assertNull(r.note());
        assertTrue(specRows.findFirstByApi_NameOrderByIdDesc("hon-bad-raml").orElseThrow()
                .getRawSpec().contains("/from-swagger"));
    }

    private static Map<String, Object> asset(String id) {
        return Map.of("groupId", "g", "assetId", id, "version", "1.0.0", "name", id,
                "files", List.of(new AnypointClient.AssetFile("fat-raml", "zip", id)));
    }

    @Test
    void reconnectingDoesNotInheritTheLastConnectionsOrganizationOrEnvironment() {
        creds.update("first", "s", "org-1", "PROD");
        creds.update("second", "s", "", "");

        assertTrue(creds.orgId() == null || creds.orgId().isBlank(), creds.orgId());
        assertTrue(creds.environment() == null || creds.environment().isBlank(), creds.environment());
    }
}
