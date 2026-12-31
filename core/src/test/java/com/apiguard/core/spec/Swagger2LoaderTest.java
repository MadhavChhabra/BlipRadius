package com.apiguard.core.spec;

import com.apiguard.core.diff.Change;
import com.apiguard.core.diff.DiffEngine;
import io.swagger.v3.oas.models.OpenAPI;
import org.junit.jupiter.api.Test;

import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class Swagger2LoaderTest {

    private static String swagger(String properties) {
        return """
                {
                  "swagger": "2.0",
                  "info": { "title": "Orders", "version": "v1" },
                  "paths": { "/orders": { "get": { "produces": ["application/json"], "responses": {
                    "200": { "description": "ok", "schema": { "$ref": "#/definitions/Order" } } } } } },
                  "definitions": { "Order": { "type": "object", "properties": { %s } } }
                }
                """.formatted(properties);
    }

    @Test
    void readsSwagger2WithItsReferencesResolved() {
        OpenAPI api = SpecLoader.loadString(swagger("\"id\": { \"type\": \"string\" }"));

        var schema = api.getPaths().get("/orders").getGet().getResponses().get("200")
                .getContent().get("application/json").getSchema();
        assertTrue(schema.getProperties().containsKey("id"), schema.toString());
    }

    @Test
    void readsSwagger2WrittenInYaml() {
        OpenAPI api = SpecLoader.loadString("""
                # generated
                swagger: '2.0'
                info: { title: Orders, version: v1 }
                paths:
                  /orders:
                    get:
                      responses:
                        200: { description: ok }
                """);

        assertEquals("Orders", api.getInfo().getTitle());
        assertTrue(api.getPaths().containsKey("/orders"));
    }

    @Test
    void aFieldRemovedFromASwagger2ResponseIsBreaking() {
        OpenAPI before = SpecLoader.loadString(swagger("\"id\": { \"type\": \"string\" }, \"total\": { \"type\": \"number\" }"));
        OpenAPI after = SpecLoader.loadString(swagger("\"id\": { \"type\": \"string\" }"));

        List<Change> changes = new DiffEngine().diff(before, after);

        assertEquals(1, changes.stream().filter(Change::isBreaking).count(), changes.toString());
    }

    @Test
    void somethingThatIsNeitherIsStillRefused() {
        assertThrows(SpecLoader.SpecLoadException.class, () -> SpecLoader.loadString("{\"title\":\"swagger: 2\"}"));
    }
}
