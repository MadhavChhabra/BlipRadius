package com.apiguard.core.spec;

import io.swagger.v3.core.util.Yaml;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.parser.OpenAPIV3Parser;
import io.swagger.v3.parser.converter.SwaggerConverter;
import io.swagger.v3.parser.core.models.ParseOptions;
import io.swagger.v3.parser.core.models.SwaggerParseResult;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.regex.Pattern;

public final class SpecLoader {

    private static final Pattern SWAGGER_2 = Pattern.compile("(?m)^[\\s{]*[\"']?swagger[\"']?\\s*:\\s*[\"']?2");

    private SpecLoader() {
    }

    private static ParseOptions options() {
        ParseOptions opts = new ParseOptions();
        opts.setResolve(true);
        opts.setResolveFully(true);
        opts.setResolveCombinators(false);
        return opts;
    }

    public static OpenAPI loadFile(Path path) {
        try {
            String content = Files.readString(path, StandardCharsets.UTF_8);
            return parse(content, path.toString());
        } catch (IOException e) {
            throw new SpecLoadException("Could not read spec file: " + path, e);
        }
    }

    public static OpenAPI loadString(String content) {
        return parse(content, "<string>");
    }

    private static OpenAPI parse(String content, String source) {

        if (RamlLoader.looksLikeRaml(content)) {
            return RamlLoader.loadString(content);
        }
        if (SWAGGER_2.matcher(content).find()) {
            content = toOpenApi3(content, source);
        }
        SwaggerParseResult result = new OpenAPIV3Parser().readContents(content, null, options());
        OpenAPI api = result.getOpenAPI();
        if (api == null) {
            List<String> messages = result.getMessages();
            throw new SpecLoadException("Failed to parse OpenAPI spec from " + source
                    + (messages == null || messages.isEmpty() ? "" : ": " + String.join("; ", messages)));
        }
        return api;
    }

    /// Swagger 2.0 is converted to OpenAPI 3 first, then read like any other spec.
    private static String toOpenApi3(String swagger, String source) {
        SwaggerParseResult converted = new SwaggerConverter().readContents(swagger, null, null);
        if (converted == null || converted.getOpenAPI() == null) {
            throw new SpecLoadException("Failed to parse Swagger 2.0 spec from " + source);
        }
        return Yaml.pretty(converted.getOpenAPI());
    }

    public static final class SpecLoadException extends RuntimeException {
        public SpecLoadException(String message) {
            super(message);
        }

        public SpecLoadException(String message, Throwable cause) {
            super(message, cause);
        }
    }
}
