package com.apiguard.server.anypoint;

import com.apiguard.server.domain.ApiEntity;
import com.apiguard.server.repo.ApiRepository;
import com.apiguard.server.service.ManifestService;
import com.apiguard.server.service.SpecArchiveService;
import com.apiguard.server.service.SpecStore;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.Deque;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.function.BooleanSupplier;
import java.util.function.Consumer;
import java.util.function.Function;

@Service
public class AnypointSyncService {

    private static final Logger log = LoggerFactory.getLogger(AnypointSyncService.class);

    private final AnypointClient client;
    private final ManifestService manifestService;
    private final ApiRepository apis;
    private final AnypointCredentials creds;
    private final SpecStore specStore;
    private final SpecArchiveService specArchive;
    private final int maxDependencyLookups;
    private final int maxSpecDownloads;

    public AnypointSyncService(AnypointClient client, ManifestService manifestService,
                               ApiRepository apis, AnypointCredentials creds,
                               SpecStore specStore, SpecArchiveService specArchive,
                               @org.springframework.beans.factory.annotation.Value(
                                       "${apiguard.anypoint.max-dependency-lookups:0}") int maxDependencyLookups,
                               @org.springframework.beans.factory.annotation.Value(
                                       "${apiguard.anypoint.max-spec-downloads:2000}") int maxSpecDownloads) {
        this.client = client;
        this.manifestService = manifestService;
        this.apis = apis;
        this.creds = creds;
        this.specStore = specStore;
        this.specArchive = specArchive;
        this.maxDependencyLookups = maxDependencyLookups;
        this.maxSpecDownloads = maxSpecDownloads;
    }

    /// `environmentName` lists the environments that were read. `note` lists what could not be
    /// read, or is null.
    public record SyncResult(String orgId, String environmentName,
                             int apis, int contracts, int exchangeAssets, int specs, int dependencyEdges,
                             int consumersIngested, boolean rateLimited, String note,
                             List<String> consumers) {
    }

    private record Environment(String id, String name) {
    }

    /// State of one sync run.
    private static final class Run {
        final Consumer<String> phase;
        final BooleanSupplier cancelled;
        final Map<String, Set<String>> apisByConsumer = new LinkedHashMap<>();
        final List<String> gaps = new ArrayList<>();
        boolean contractsComplete = true;

        Run(Consumer<String> phase, BooleanSupplier cancelled) {
            this.phase = phase;
            this.cancelled = cancelled;
        }

        void addDependency(String consumer, String api) {
            apisByConsumer.computeIfAbsent(consumer, k -> new LinkedHashSet<>()).add(api);
        }
    }

    public SyncResult sync() {
        return sync(label -> {
        }, () -> false);
    }

    public SyncResult sync(Consumer<String> phase, BooleanSupplier cancelled) {
        if (!client.isEnabled()) {
            throw new AnypointClient.AnypointException(
                    "Anypoint is not configured. Connect your Connected App (client id + secret) first.");
        }
        client.resetRateLimitFlag();
        Run run = new Run(phase, cancelled);
        String orgId = notBlank(creds.orgId()) ? creds.orgId() : client.defaultOrgId();
        List<Environment> targets = targetEnvironments(orgId);

        phase.accept("Reading Exchange and API Manager");
        ExecutorService background = Executors.newSingleThreadExecutor();
        List<Map<String, Object>> assets;
        List<ManagedInstance> instances;
        int contracts;
        List<Environment> readable = new ArrayList<>();
        try {
            Future<List<Map<String, Object>>> exchange = background.submit(() -> client.exchangeAssets(orgId));
            instances = managedInstances(orgId, targets, readable, run);
            contracts = readContracts(orgId, instances, run);
            assets = exchangeResult(exchange, run);
        } finally {
            background.shutdownNow();
        }

        registerApis(assets, instances);
        exchangeDependencies(assets, run);
        manifestService.syncContracts(run.apisByConsumer, run.contractsComplete);
        int specs = captureSpecs(assets, instances, run);

        boolean rateLimited = client.wasRateLimited();
        if (rateLimited) {
            run.gaps.add("Anypoint limited the request rate. Sync again if anything looks missing.");
        }
        String environmentNames = names(readable);
        int edges = run.apisByConsumer.values().stream().mapToInt(Set::size).sum();
        log.info("Anypoint sync: org={} env={} exchangeAssets={} apis={} contracts={} edges={} consumers={} "
                        + "specs={} rateLimited={} gaps={}",
                orgId, environmentNames, assets.size(), instances.size(), contracts, edges,
                run.apisByConsumer.size(), specs, rateLimited, run.gaps.size());
        return new SyncResult(orgId, environmentNames, instances.size(), contracts, assets.size(), specs,
                edges, run.apisByConsumer.size(), rateLimited,
                run.gaps.isEmpty() ? null : String.join(" ", run.gaps),
                new ArrayList<>(run.apisByConsumer.keySet()));
    }

    public record Access(List<String> readable, List<String> denied) {
    }

    /// Which of the configured environments these credentials can read.
    public Access access(String orgId) {
        List<Environment> targets = targetEnvironments(orgId);
        List<Boolean> allowed = new ArrayList<>();
        inParallel(targets, env -> client.canReadApis(orgId, env.id()), (env, ok, error) -> {
            if (error != null) {
                throw error;
            }
            allowed.add(ok);
        }, () -> false);
        List<String> readable = new ArrayList<>();
        List<String> denied = new ArrayList<>();
        for (int i = 0; i < targets.size(); i++) {
            (allowed.get(i) ? readable : denied).add(targets.get(i).name());
        }
        return new Access(readable, denied);
    }

    /// The configured environment, or all of them when none is set.
    private List<Environment> targetEnvironments(String orgId) {
        List<Environment> all = client.environments(orgId).stream()
                .map(e -> new Environment(AnypointClient.str(e.get("id")), AnypointClient.str(e.get("name"))))
                .toList();
        if (all.isEmpty()) {
            throw new AnypointClient.AnypointException("No environments found for org " + orgId);
        }
        String wanted = creds.environment();
        if (!notBlank(wanted)) {
            return all;
        }
        return all.stream()
                .filter(e -> wanted.equalsIgnoreCase(e.name()) || wanted.equals(e.id()))
                .findFirst()
                .map(List::of)
                .orElseThrow(() -> new AnypointClient.AnypointException(
                        "There is no environment called " + wanted + ". This organization has "
                                + names(all) + "."));
    }

    private static String names(List<Environment> envs) {
        return list(envs.stream().map(Environment::name).toList());
    }

    public static String list(List<String> names) {
        int n = names.size();
        return n < 2 ? String.join("", names)
                : String.join(", ", names.subList(0, n - 1)) + " and " + names.get(n - 1);
    }

    private List<Map<String, Object>> exchangeResult(Future<List<Map<String, Object>>> exchange, Run run) {
        try {
            return exchange.get();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            run.gaps.add("Reading Exchange was interrupted.");
        } catch (ExecutionException e) {
            log.warn("Exchange unavailable: {}", AnypointClient.reason(e.getCause()));
            run.gaps.add("Exchange could not be read. " + AnypointClient.reason(e.getCause()));
        }
        if (maxDependencyLookups > 0) {
            run.contractsComplete = false;
        }
        return List.of();
    }

    private void registerApis(List<Map<String, Object>> assets, List<ManagedInstance> instances) {
        Set<String> known = new HashSet<>(apis.findNames());
        List<ApiEntity> fresh = new ArrayList<>();
        for (Map<String, Object> a : assets) {
            String assetId = AnypointClient.str(a.get("assetId"));
            if (notBlank(assetId) && known.add(assetId)) {
                fresh.add(new ApiEntity(assetId, "exchange", null, blankToNull(AnypointClient.str(a.get("name")))));
            }
        }
        for (ManagedInstance in : instances) {
            if (known.add(in.producer())) {
                fresh.add(new ApiEntity(in.producer(), "anypoint", null, blankToNull(in.displayName())));
            }
        }
        apis.saveAll(fresh);
    }

    private void exchangeDependencies(List<Map<String, Object>> assets, Run run) {
        if (maxDependencyLookups <= 0) {
            return;
        }
        Set<String> apiAssetIds = new HashSet<>();
        for (Map<String, Object> a : assets) {
            String assetId = AnypointClient.str(a.get("assetId"));
            if (assetId != null) {
                apiAssetIds.add(assetId.toLowerCase(Locale.ROOT));
            }
        }
        List<AssetCoord> coords = assets.stream().map(AnypointSyncService::coordOf).filter(Objects::nonNull).toList();
        if (coords.size() > maxDependencyLookups) {
            log.warn("Exchange catalog has {} assets; capping dependency lookups at {} "
                    + "(raise apiguard.anypoint.max-dependency-lookups to fetch all).",
                    coords.size(), maxDependencyLookups);
            coords = coords.subList(0, maxDependencyLookups);
            run.contractsComplete = false;
        }
        List<String> failed = new ArrayList<>();
        run.contractsComplete &= inParallel(coords, c -> client.exchangeAssetDependencies(c.groupId(), c.assetId(), c.version()),
                (c, deps, error) -> {
                    if (error != null) {
                        failed.add(c.assetId());
                        return;
                    }
                    for (AnypointClient.ExchangeDep dep : deps) {
                        String depId = dep.assetId();
                        if (depId != null && !depId.equalsIgnoreCase(c.assetId())
                                && apiAssetIds.contains(depId.toLowerCase(Locale.ROOT))) {
                            run.addDependency(c.assetId(), depId);
                        }
                    }
                }, run.cancelled) && failed.isEmpty();
        if (!failed.isEmpty()) {
            run.gaps.add("Exchange dependencies could not be read for " + failed.size() + " APIs.");
        }
    }

    private record AssetCoord(String assetId, String groupId, String version, List<AnypointClient.AssetFile> files) {
    }

    @SuppressWarnings("unchecked")
    private static AssetCoord coordOf(Map<String, Object> asset) {
        String assetId = AnypointClient.str(asset.get("assetId"));
        String groupId = AnypointClient.str(asset.get("groupId"));
        String version = AnypointClient.str(asset.get("version"));
        return assetId == null || groupId == null || version == null
                ? null
                : new AssetCoord(assetId, groupId, version, (List<AnypointClient.AssetFile>) asset.get("files"));
    }

    /// Downloads specs for Exchange versions not stored yet, starting with APIs that have consumers.
    private int captureSpecs(List<Map<String, Object>> assets, List<ManagedInstance> instances, Run run) {
        if (maxSpecDownloads <= 0) {
            return 0;
        }
        Set<String> consumed = new HashSet<>();
        run.apisByConsumer.values().forEach(consumed::addAll);
        Set<String> managed = new HashSet<>();
        instances.forEach(in -> managed.add(in.producer()));

        Map<String, String> stored = specStore.latestLabels();
        List<AssetCoord> todo = assets.stream()
                .map(AnypointSyncService::coordOf)
                .filter(c -> c != null && !c.version().equals(stored.get(c.assetId())))
                .filter(c -> c.files() == null || pickSpecFile(c.files()) != null)
                .sorted(Comparator.comparingInt(c ->
                        consumed.contains(c.assetId()) ? 0 : managed.contains(c.assetId()) ? 1 : 2))
                .toList();
        if (todo.size() > maxSpecDownloads) {
            run.gaps.add("API specs left for the next sync: " + (todo.size() - maxSpecDownloads) + ".");
            todo = todo.subList(0, maxSpecDownloads);
        }
        int[] done = {0, 0, 0};
        int total = todo.size();
        inParallel(todo, this::downloadSpec, (c, yaml, error) -> {
            done[0]++;
            if (error == null && yaml != null) {
                specStore.store(c.assetId(), "exchange", c.version(), yaml);
                done[1]++;
            } else {
                log.debug("No usable spec for {}: {}", c.assetId(), error == null ? "no file" : error.getMessage());
                done[2]++;
            }
            if (done[0] % 10 == 0) {
                run.phase.accept("Reading API specs, " + done[0] + " of " + total);
            }
        }, run.cancelled);
        if (done[2] > 0) {
            run.gaps.add(done[2] == 1 ? "1 API spec could not be read." : done[2] + " API specs could not be read.");
        }
        return done[1];
    }

    private String downloadSpec(AssetCoord c) {
        RuntimeException refused = null;
        for (AnypointClient.AssetFile file : specFiles(c.files() != null
                ? c.files() : client.assetFiles(c.groupId(), c.assetId(), c.version()))) {
            byte[] bytes = client.downloadSpec(file.externalLink());
            if (bytes == null) {
                continue;
            }
            try {
                return specArchive.fromBytes(bytes).spec();
            } catch (RuntimeException e) {
                // RAML with an invalid example fails to parse, but the OpenAPI copy usually works.
                refused = refused == null ? e : refused;
            }
        }
        if (refused != null) {
            throw refused;
        }
        return null;
    }

    public static AnypointClient.AssetFile pickSpecFile(List<AnypointClient.AssetFile> files) {
        List<AnypointClient.AssetFile> usable = specFiles(files);
        return usable.isEmpty() ? null : usable.get(0);
    }

    /// The files a spec can be read from, best first.
    private static List<AnypointClient.AssetFile> specFiles(List<AnypointClient.AssetFile> files) {
        List<AnypointClient.AssetFile> usable = new ArrayList<>();
        for (String classifier : List.of("fat-raml", "oas", "raml")) {
            for (AnypointClient.AssetFile f : files == null ? List.<AnypointClient.AssetFile>of() : files) {
                if (classifier.equalsIgnoreCase(f.classifier()) && notBlank(f.externalLink())) {
                    usable.add(f);
                }
            }
        }
        return usable;
    }

    private record ManagedInstance(Environment env, String producer, String instanceId, String displayName) {
    }

    private List<ManagedInstance> managedInstances(String orgId, List<Environment> targets,
                                                   List<Environment> readable, Run run) {
        List<ManagedInstance> instances = new ArrayList<>();
        List<String> denied = new ArrayList<>();
        List<String> failed = new ArrayList<>();
        run.contractsComplete &= inParallel(targets, env -> client.apis(orgId, env.id()), (env, managed, error) -> {
            if (AnypointClient.isDenied(error)) {
                denied.add(env.name());
                return;
            }
            if (error != null) {
                failed.add(env.name());
                run.gaps.add("API Manager could not be read in " + env.name() + ". " + AnypointClient.reason(error));
                return;
            }
            readable.add(env);
            for (Map<String, Object> api : managed) {
                String producer = firstNonBlank(AnypointClient.str(api.get("assetId")),
                        AnypointClient.str(api.get("instanceLabel")),
                        AnypointClient.str(api.get("exchangeAssetName")));
                String instanceId = AnypointClient.str(api.get("id"));
                if (producer != null && instanceId != null) {
                    instances.add(new ManagedInstance(env, producer, instanceId,
                            AnypointClient.str(api.get("exchangeAssetName"))));
                }
            }
        }, run.cancelled);
        if (!denied.isEmpty()) {
            run.gaps.add("The Connected App cannot read API Manager in " + list(denied)
                    + ", so consumers there are not on the map.");
        }
        if (readable.isEmpty() || !failed.isEmpty()) {
            run.contractsComplete = false;
        }
        return instances;
    }

    /// Returns the number of approved contracts. Other statuses do not allow calls.
    private int readContracts(String orgId, List<ManagedInstance> instances, Run run) {
        int[] counts = {0, 0, 0};
        boolean finished = inParallel(instances, in -> client.contracts(orgId, in.env().id(), in.instanceId()), (in, contracts, error) -> {
            if (++counts[0] % 10 == 0) {
                run.phase.accept("Reading contracts, " + counts[0] + " of " + instances.size() + " APIs");
            }
            if (error != null) {
                counts[2]++;
                return;
            }
            for (Map<String, Object> contract : contracts) {
                String status = AnypointClient.str(contract.get("status"));
                if (status != null && !status.equalsIgnoreCase("APPROVED")) {
                    continue;
                }
                counts[1]++;
                String consumer = consumerName(contract);
                if (consumer != null && !consumer.equalsIgnoreCase(in.producer())) {
                    run.addDependency(consumer, in.producer());
                }
            }
        }, run.cancelled);
        run.contractsComplete &= finished && counts[2] == 0;
        if (counts[2] > 0) {
            run.gaps.add("Contracts could not be read for " + counts[2]
                    + (counts[2] == 1 ? " API" : " APIs") + ", so some consumers may be missing.");
        }
        return counts[1];
    }

    private interface Sink<T, R> {
        void accept(T item, R result, RuntimeException error);
    }

    /// Runs [fn] on eight threads and passes each result to [sink] in order, on the calling thread.
    /// Returns false if it was cancelled or interrupted.
    private static <T, R> boolean inParallel(List<T> items, Function<T, R> fn, Sink<T, R> sink,
                                          BooleanSupplier cancelled) {
        if (items.isEmpty()) {
            return true;
        }
        ExecutorService pool = Executors.newFixedThreadPool(Math.min(8, items.size()));
        try {
            Deque<Future<R>> futures = new ArrayDeque<>(items.size());
            for (T item : items) {
                futures.add(pool.submit(() -> fn.apply(item)));
            }
            for (T item : items) {
                if (cancelled.getAsBoolean()) {
                    return false;
                }
                R result = null;
                RuntimeException error = null;
                try {
                    result = futures.remove().get();
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    return false;
                } catch (ExecutionException e) {
                    error = e.getCause() instanceof RuntimeException r ? r : new IllegalStateException(e.getCause());
                }
                sink.accept(item, result, error);
            }
            return true;
        } finally {
            pool.shutdownNow();
        }
    }

    @SuppressWarnings("unchecked")
    private static String consumerName(Map<String, Object> contract) {
        Object app = contract.get("application");
        if (app instanceof Map<?, ?> m && m.get("name") != null) {
            return m.get("name").toString();
        }
        return firstNonBlank(AnypointClient.str(contract.get("applicationName")),
                AnypointClient.str(contract.get("applicationId")));
    }

    private static String blankToNull(String s) {
        return notBlank(s) ? s : null;
    }

    private static String firstNonBlank(String... values) {
        for (String v : values) {
            if (notBlank(v)) {
                return v;
            }
        }
        return null;
    }

    private static boolean notBlank(String s) {
        return s != null && !s.isBlank();
    }
}
