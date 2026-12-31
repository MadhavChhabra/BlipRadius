package com.apiguard.server.domain;

import jakarta.persistence.CascadeType;
import jakarta.persistence.CollectionTable;
import jakarta.persistence.Column;
import jakarta.persistence.ElementCollection;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.OneToMany;
import jakarta.persistence.Table;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Collection;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

@Entity
@Table(name = "dependency_manifest")
public class DependencyManifestEntity {

    static final String ANYPOINT = "anypoint";

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false, unique = true)
    private String consumer;

    @Column(name = "owner_team")
    private String ownerTeam;

    @Column(name = "slack_channel")
    private String slackChannel;

    @Column(name = "source_repo")
    private String sourceRepo;

    @ElementCollection
    @CollectionTable(name = "dependency_manifest_reviewer", joinColumns = @JoinColumn(name = "manifest_id"))
    @Column(name = "reviewer")
    private List<String> reviewers = new ArrayList<>();

    @OneToMany(mappedBy = "manifest", cascade = CascadeType.ALL, orphanRemoval = true)
    private List<DependencyEdgeEntity> edges = new ArrayList<>();

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt = Instant.now();

    protected DependencyManifestEntity() {
    }

    public DependencyManifestEntity(String consumer, String ownerTeam, String slackChannel, String sourceRepo) {
        this.consumer = consumer;
        this.ownerTeam = ownerTeam;
        this.slackChannel = slackChannel;
        this.sourceRepo = sourceRepo;
    }

    public void addEdge(String apiName, String endpoint, String field, String consumerEndpoint) {
        edges.add(new DependencyEdgeEntity(this, apiName, endpoint, field, consumerEndpoint, null));
    }

    /// Removes edges from repository scans and pushed manifests, and keeps the contracts.
    public void clearScannedEdges() {
        edges.removeIf(e -> !e.isContract());
    }

    /// Stores the APIs this consumer holds a contract for. With [prune], removes contracts that are
    /// not listed. Returns whether anything changed.
    public boolean setContracts(Collection<String> apiNames, boolean prune) {
        Set<String> wanted = new LinkedHashSet<>(apiNames);
        boolean changed = prune && edges.removeIf(e -> e.isContract() && !wanted.contains(e.getApiName()));
        edges.stream().filter(DependencyEdgeEntity::isContract).map(DependencyEdgeEntity::getApiName)
                .forEach(wanted::remove);
        for (String api : wanted) {
            edges.add(new DependencyEdgeEntity(this, api, "*", null, null, ANYPOINT));
            changed = true;
        }
        return changed;
    }

    public boolean hasEdges() {
        return !edges.isEmpty();
    }

    public void setReviewers(List<String> reviewers) {
        this.reviewers = reviewers == null ? new ArrayList<>() : new ArrayList<>(reviewers);
    }

    public void setOwnerTeam(String ownerTeam) {
        this.ownerTeam = ownerTeam;
    }

    public void setSlackChannel(String slackChannel) {
        this.slackChannel = slackChannel;
    }

    public void setSourceRepo(String sourceRepo) {
        this.sourceRepo = sourceRepo;
    }

    public void touch() {
        this.updatedAt = Instant.now();
    }

    public Long getId() {
        return id;
    }

    public String getConsumer() {
        return consumer;
    }

    public String getOwnerTeam() {
        return ownerTeam;
    }

    public String getSlackChannel() {
        return slackChannel;
    }

    public String getSourceRepo() {
        return sourceRepo;
    }

    public List<String> getReviewers() {
        return reviewers;
    }

    /// Edges found by a scan replace the contract for the same API.
    public List<DependencyEdgeEntity> getEdges() {
        Set<String> scanned = new HashSet<>();
        for (DependencyEdgeEntity e : edges) {
            if (!e.isContract()) {
                scanned.add(e.getApiName().toLowerCase(Locale.ROOT));
            }
        }
        return edges.stream()
                .filter(e -> !e.isContract() || !scanned.contains(e.getApiName().toLowerCase(Locale.ROOT)))
                .toList();
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }
}
