package com.apiguard.server.repo;

import com.apiguard.server.domain.SpecVersionEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

import java.util.List;
import java.util.Optional;

public interface SpecVersionRepository extends JpaRepository<SpecVersionEntity, Long> {

    Optional<SpecVersionEntity> findFirstByApi_NameOrderByIdDesc(String name);

    interface LatestLabel {
        String getApi();

        String getLabel();
    }

    /// The newest stored version label of every API, without loading the specs themselves.
    @Query("""
            select s.api.name as api, s.versionLabel as label from SpecVersionEntity s
            where s.id in (select max(x.id) from SpecVersionEntity x group by x.api.id)
            """)
    List<LatestLabel> findLatestLabels();
}
