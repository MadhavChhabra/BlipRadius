package com.apiguard.core.catalog;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;

class ApiLayerTest {

    @Test
    void classifiesByMuleSoftNamingConvention() {
        assertEquals(ApiLayer.SYSTEM, ApiLayer.classify("gm-micorp-sapi"));
        assertEquals(ApiLayer.SYSTEM, ApiLayer.classify("hr-portal-sys-api-dev"));
        assertEquals(ApiLayer.PROCESS, ApiLayer.classify("gm-micorp-papi"));
        assertEquals(ApiLayer.EXPERIENCE, ApiLayer.classify("orders-exp-api"));
        assertEquals(ApiLayer.EXPERIENCE, ApiLayer.classify("mobile-eapi"));
        assertEquals(ApiLayer.SYSTEM, ApiLayer.classify("orders-s-api"));
        assertEquals(ApiLayer.PROCESS, ApiLayer.classify("orders-p-api"));
        assertEquals(ApiLayer.EXPERIENCE, ApiLayer.classify("orders-e-api"));
        assertEquals(ApiLayer.APP, ApiLayer.classify("Test MiCorp Application"));
        assertEquals(ApiLayer.APP, ApiLayer.classify("health-app"));
        assertEquals(ApiLayer.UNKNOWN, ApiLayer.classify("american-flights-apis"));
        assertEquals(ApiLayer.UNKNOWN, ApiLayer.classify("maps-api"));
    }

    @Test
    void classifiesEndSystemsAsBackend() {
        assertEquals(ApiLayer.BACKEND, ApiLayer.classify("Salesforce"));
        assertEquals(ApiLayer.BACKEND, ApiLayer.classify("Database"));
        assertEquals(ApiLayer.BACKEND, ApiLayer.classify("orders-db"));
        assertEquals(ApiLayer.BACKEND, ApiLayer.classify("JMS Queue"));
        assertEquals(ApiLayer.BACKEND, ApiLayer.classify("SAP"));

        assertEquals(ApiLayer.SYSTEM, ApiLayer.classify("gm-micorp-sapi"));
    }
}
