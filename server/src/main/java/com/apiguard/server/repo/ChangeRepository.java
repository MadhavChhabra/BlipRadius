package com.apiguard.server.repo;

import com.apiguard.server.domain.ChangeRecordEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

import java.util.List;
import java.util.Set;

public interface ChangeRepository extends JpaRepository<ChangeRecordEntity, Long> {
    List<ChangeRecordEntity> findByApi_NameOrderByIdDesc(String apiName);

    List<ChangeRecordEntity> findByToVersion_Id(Long toVersionId);

    @Query("select distinct c.api.name from ChangeRecordEntity c")
    Set<String> findChangedApiNames();
}
