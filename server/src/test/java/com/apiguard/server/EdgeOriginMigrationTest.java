package com.apiguard.server;

import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DriverManagerDataSource;

import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;

/// V10 marks the edges written by an old Anypoint sync and leaves all others alone.
class EdgeOriginMigrationTest {

    private final DriverManagerDataSource db = new DriverManagerDataSource(
            "jdbc:h2:mem:edge-origin;MODE=PostgreSQL;DATABASE_TO_LOWER=TRUE;DB_CLOSE_DELAY=-1", "sa", "");
    private final JdbcTemplate sql = new JdbcTemplate(db);

    private void migrate(String target) {
        Flyway.configure().dataSource(db).target(target).load().migrate();
    }

    private void consumer(int id, String name, String team, String repo, String... endpoints) {
        sql.update("insert into dependency_manifest (id, consumer, owner_team, source_repo) values (?, ?, ?, ?)",
                id, name, team, repo);
        for (String endpoint : endpoints) {
            sql.update("insert into dependency_edge (manifest_id, api_name, endpoint) values (?, 'an-api', ?)",
                    id, endpoint);
        }
    }

    @Test
    void onlyRowsAnAnypointSyncWroteAreMarkedAsContracts() {
        migrate("9");
        consumer(1, "contract-app", "DEV", null, "*");
        consumer(2, "scanned-app", "orders", "https://github.com/acme/orders", "*", "GET /orders");
        consumer(3, "pushed-app", "billing", null, "*");
        sql.update("insert into dependency_manifest_reviewer (manifest_id, reviewer) values (3, 'gh:alice')");
        consumer(4, "described-app", "web", null, "GET /orders");

        migrate("10");

        assertEquals(List.of("contract-app"), sql.queryForList("""
                select m.consumer from dependency_edge e join dependency_manifest m on m.id = e.manifest_id
                where e.origin = 'anypoint'""", String.class));
        assertEquals(List.of("described-app web", "pushed-app billing", "scanned-app orders"),
                sql.queryForList("""
                        select consumer || ' ' || owner_team from dependency_manifest
                        where owner_team is not null order by consumer""", String.class),
                "the environment name stops being a team, and real teams stay");
    }
}
