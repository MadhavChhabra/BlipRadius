# Builds the Flutter dashboard, bundles it into the server jar and serves both on port 8080.

FROM ghcr.io/cirruslabs/flutter:3.24.3 AS ui
WORKDIR /src/dashboard
COPY dashboard/pubspec.yaml dashboard/pubspec.lock ./
RUN flutter pub get
COPY dashboard/ ./
# --no-web-resources-cdn serves CanvasKit from the app itself, so it works offline.
RUN flutter build web --release --web-renderer canvaskit --no-web-resources-cdn

FROM gradle:8.10-jdk17 AS build
WORKDIR /src
COPY . .
COPY --from=ui /src/dashboard/build/web /src/dashboard/build/web
RUN gradle :server:bootJar --no-daemon

FROM eclipse-temurin:17-jre
RUN groupadd --system --gid 10001 blipradius \
    && useradd --system --uid 10001 --gid blipradius --home /app blipradius \
    && apt-get update \
    && apt-get install -y --no-install-recommends git curl \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
# Copied by name because libs/*.jar would also match the plain jar.
COPY --from=build --chown=blipradius:blipradius /src/server/build/libs/blipradius-server.jar /app/server.jar
USER blipradius
EXPOSE 8080
ENV JAVA_OPTS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"
HEALTHCHECK --interval=15s --timeout=5s --start-period=60s --retries=5 \
    CMD curl -fsS http://localhost:8080/api/health || exit 1
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/server.jar"]
