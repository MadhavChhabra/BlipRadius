# BlipRadius

BlipRadius shows what breaks when an API changes. Give it the old and new version of a RAML or
OpenAPI spec and it lists the breaking changes, the apps and teams they affect, and a changelog.

It is built for MuleSoft organizations. The dependency map comes from Anypoint (API Manager
contracts and Exchange) and from scanning the Mule projects in your GitHub or Bitbucket
repositories, down to the endpoints and fields each app uses. Comparing two specs works for any
OpenAPI or RAML API and needs no setup.

## Quick start

You need Java 17. The dashboard also needs Flutter 3.24.

### Command line

```bash
./gradlew :cli:shadowJar

# list the changes and write a changelog
java -jar cli/build/libs/apiguard.jar diff \
    samples/orders-api/openapi-v1.yaml samples/orders-api/openapi-v2.yaml --changelog

# also show who is affected, using the manifests in the repo
java -jar cli/build/libs/apiguard.jar check \
    samples/orders-api/openapi-v1.yaml samples/orders-api/openapi-v2.yaml \
    --api orders-api --manifests samples/manifests
```

```
BREAKING   GET /orders/{id}  response.200.customerId  (Response field 'customerId' removed)
  ship it safely: Keep returning the field, mark it deprecated in the spec, and remove it only
  in a new major version once consumers stop reading it.
  down  2 consumers may break:
      - billing-service   team=billing   reviewers=carol   slack=#billing-alerts
      - orders-web        team=web-checkout   reviewers=alice,bob   slack=#checkout-alerts
  up    sourced from:
      - customers-api  GET /customers/{id}.id
...
4 breaking, 0 safe, 1 additive

Deployment risk: CRITICAL (81/100)   Recommended bump: MAJOR
```

With a server running, use `impact` instead of `check`. It takes the consumers from the synced
estate and can write a Markdown report for the pull request:

```bash
java -jar cli/build/libs/apiguard.jar impact old.yaml new.yaml --api orders-exp-api \
    --server https://blipradius.internal --markdown report.md
```

It exits with 1 when a breaking change affects a known consumer. `--fail-on breaking` fails on any
breaking change, `--fail-on never` turns that off.

### Server and dashboard

```bash
./gradlew :server:bootRun --args='--spring.profiles.active=dev'
cd dashboard && flutter run -d chrome
```

The `dev` profile uses an in-memory database and starts empty. Add `--apiguard.seed.enabled=true`
to load a sample estate.

[docs/first-10-minutes.md](docs/first-10-minutes.md) goes through connecting Anypoint and adding
repositories.

### Docker

One container serves both the dashboard and the API, with Postgres next to it.

```bash
cp deploy/.env.example deploy/.env
docker compose -f deploy/docker-compose.yml --env-file deploy/.env up --build
```

Then open http://localhost:8080. For the Windows desktop build and the runnable jar, see
[docs/DEPLOY.md](docs/DEPLOY.md).

### GitHub Action

```yaml
- uses: actions/checkout@v4
  with: { fetch-depth: 0 }
- run: git show "${{ github.event.pull_request.base.sha }}:openapi.yaml" > /tmp/old.yaml
- uses: MadhavChhabra/BlipRadius/action@main
  with:
    old-spec: /tmp/old.yaml
    new-spec: openapi.yaml
    api: orders-api
    manifests: .
    fail-on-breaking: 'true'
    # server: https://blipradius.internal
```

The action comments the report on the pull request and fails the check on breaking changes. When
`server` is set, the report uses the synced estate. For Bitbucket, see
[docs/ci-bitbucket.md](docs/ci-bitbucket.md).

`apiguard.jar init` writes the workflow file for you.

## What counts as breaking

Requests and responses are treated differently. Accepting more in a request is safe, but returning
something new in a response can break a strict consumer. Narrowing either side is breaking.

| Change | Request | Response |
|---|---|---|
| Optional field added | additive | additive |
| Required field added | **breaking** | |
| Field removed | safe | **breaking** |
| Field made required | **breaking** | |
| Field type changed | **breaking** | **breaking** |
| Enum value added | additive | **breaking** |
| Enum value removed | **breaking** | safe |
| Field becomes nullable | | **breaking** |
| Authentication added | **breaking** | |
| Endpoint or operation removed | **breaking** | |

`$ref`, nested objects, arrays, `oneOf`/`anyOf`/`allOf`, path parameters and status codes are all
compared. The rules are in
[DiffEngine](core/src/main/java/com/apiguard/core/diff/DiffEngine.java) and each has a test in
[DiffEngineTest](core/src/test/java/com/apiguard/core/diff/DiffEngineTest.java).

## Dashboard

- **Estate map**: every API and app by layer, with who calls what. Pick an API to see how far a
  change to it reaches.
- **API hub**: one API in detail. Its connections, who reads each field, a check of a changed spec
  against the current one, and its history.
- **Changelog**: the changes recorded for every API.
- **Sources**: the Anypoint connection, the repositories, and syncing.

A dependency found in a repository scan is shown as confirmed. One known only from an Anypoint
contract is shown as assumed, because a contract doesn't say which endpoints or fields are used.

Ctrl+K (Cmd+K on a Mac) searches APIs, endpoints and fields.

## Manifests

Repositories that can't be scanned can declare what they use in `apiguard-deps.yaml`:

```yaml
consumer: orders-web
owner_team: web-checkout
reviewers: [ "gh:alice", "gh:bob" ]
slack_channel: "#checkout-alerts"
depends_on:
  - api: orders-api
    endpoints:
      - path: "GET /orders/{id}"
        fields: [ "customerId", "status" ]
```

An API can also declare where its own fields come from in `apiguard-sources.yaml`:

```yaml
api: orders-api
sources:
  - endpoint: "GET /orders/{id}"
    field: "customerId"
    from: { api: customers-api, endpoint: "GET /customers/{id}", field: "id" }
```

## Securing the server

Set `APIGUARD_API_KEY_SERVER` (or `apiguard.security.api-key`) and every call to `/api` and
`/actuator` needs the key, as `X-API-Key: <key>` or `Authorization: Bearer <key>`. Health checks
stay open. Without a key the server accepts everyone and logs a warning at startup.

The CLI reads the key from `--api-key` or `APIGUARD_API_KEY`. In the dashboard, enter it under
Server access in the top bar menu.

## REST API

The full reference is at `/api-docs` on a running server. The main endpoints:

| Method | Path | |
|---|---|---|
| `POST` | `/api/analyze` | Compare two specs and record the result |
| `GET` | `/api/graph` | The dependency graph |
| `GET` | `/api/apis` | All APIs |
| `GET` | `/api/apis/{name}/changes` | Recorded changes of one API |
| `GET` | `/api/changelog?api=` | Changelog entries |
| `GET` | `/api/explorer?api=&endpoint=&field=` | Who uses an endpoint or field, and where it comes from |
| `GET` | `/api/search?q=` | Search APIs, endpoints and fields |
| `POST` | `/api/manifests/dependency` | Add a consumer manifest |
| `POST` | `/webhooks/github` | GitHub pull request webhook |

## Project layout

```
core/        diff engine, Mule scanner, blast radius, changelog (plain Java)
cli/         command line tool
server/      Spring Boot API, Anypoint sync, notifications
dashboard/   Flutter web app
action/      GitHub Action
deploy/      Docker Compose
samples/     sample specs, manifests and Mule projects
```

BlipRadius was called APIGuard at first. The Java packages, the jar and the settings still use that
name.

## Tests

```bash
./gradlew build
cd dashboard && flutter test
```
