# Deploying BlipRadius

The server also serves the dashboard, so there is one process to run and one URL to open.

| Option | Good for | Needs | Data |
|---|---|---|---|
| Windows app | individual developers | nothing | `~/.apiguard` |
| Docker Compose | a shared instance | Docker | Postgres volume |
| Runnable jar | anyone with Java | Java 17 | `~/.apiguard` |

Build the dashboard first, for the Windows app and the jar. Do it again after any change to it:

```bash
./gradlew :server:buildUi
```

Nothing is loaded from the internet at runtime. Fonts and CanvasKit are part of the build, so it
works on closed networks.

## Windows app

```bash
./gradlew :server:desktopApp        # server/build/desktop/
./gradlew :server:desktopInstaller  # optional .msi, needs the WiX Toolset
```

Zip `server/build/desktop/BlipRadius` and send it. It includes its own Java runtime. Running
`BlipRadius.exe` opens the dashboard in the browser.

The database (`~/.apiguard/db`) and the key that encrypts the Anypoint secret
(`~/.apiguard/credential.key`) stay in the user's home directory and are kept across updates.

## Docker Compose

```bash
cp deploy/.env.example deploy/.env
docker compose -f deploy/docker-compose.yml --env-file deploy/.env up --build
```

Set these in `deploy/.env` first:

- `APIGUARD_API_KEY_SERVER`: without it, anyone who can reach the port can read the estate, start
  syncs and read `/actuator/prometheus`. Users enter it once under **Server access** in the
  dashboard menu.
- `APIGUARD_ENCRYPTION_KEY`: encrypts the saved Anypoint secret. The container has nowhere to keep
  a generated key, so without this the connection is lost on restart. Create one with
  `openssl rand -base64 32`, keep it stable and back it up.

Data is in the `apiguard-pg` volume. Postgres isn't published to the host; uncomment its `ports`
block to reach it. Local folders can't be added as sources in the container
(`APIGUARD_ALLOW_LOCAL_PATHS=false`).

The container runs as a non-root user and has a health check on `/api/health`.

## Runnable jar

```bash
./gradlew :server:bootJar
java -jar server/build/libs/blipradius-server.jar --spring.profiles.active=desktop
```

## Anypoint access

Create a Connected App that acts on its own behalf (client credentials) with these scopes:

- API Manager: Read
- Exchange Viewer: Read, for the catalog and the current specs

Grant them in every environment that should be on the map.

## Credentials

- The client secret is encrypted with AES-GCM before it is saved and is never sent to the browser.
- If you don't set a key, one is created at `~/.apiguard/credential.key`. Back it up with the data.
- If the key changes, the saved secret can't be read and Anypoint has to be connected again.
- `ANYPOINT_PERSIST=false` keeps credentials in memory only.
- `ANYPOINT_CLIENT_ID` and `ANYPOINT_CLIENT_SECRET` can be set as environment variables instead.

## Updating

Replace the app or jar, or run `docker compose up --build` again. The database is migrated on
startup.

## Health check

`GET /api/health` returns the status, version, uptime and whether an API key is required.
