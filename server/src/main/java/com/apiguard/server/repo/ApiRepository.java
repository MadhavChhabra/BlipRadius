package com.apiguard.server.repo;

import com.apiguard.server.domain.ApiEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

import java.util.List;
import java.util.Optional;

public interface ApiRepository extends JpaRepository<ApiEntity, Long> {
    Optional<ApiEntity> findByName(String name);

    @Query("select a.name from ApiEntity a")
    List<String> findNames();
}
