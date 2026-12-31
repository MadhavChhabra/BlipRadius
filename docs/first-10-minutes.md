# Getting started

This guide goes from a fresh clone to a map of your own APIs and a check on pull requests.

You need:

- Java 17 and Flutter with web enabled
- an Anypoint Connected App with read access to API Manager, and ideally Exchange
- the URL of a GitHub or Bitbucket repository with a Mule app, or of a whole organization

## 1. Build

```bash
./gradlew :server:buildUi
./gradlew :cli:shadowJar :server:bootJar
```

This creates `server/build/libs/blipradius-server.jar`, which also serves the dashboard, and
`cli/build/libs/apiguard.jar`, the command line tool.

## 2. Start the server

```bash
java -jar server/build/libs/blipradius-server.jar --spring.profiles.active=desktop
```

Your browser opens on http://localhost:8080. Data is kept in `~/.apiguard`, so there is no database
to install.

To look around with sample data first, use an in-memory database:

```bash
./gradlew :server:bootRun --args='--spring.profiles.active=dev --apiguard.seed.enabled=true'
```

## 3. Connect your sources

An empty estate opens with three steps:

1. **Connect Anypoint.** Enter the client ID and secret of the Connected App and pick your region.
   Leave the environment blank to read all of them.
2. **Add repositories.** Paste the URL of a repository or of an organization. For private ones, put
   a token in the URL: `https://<token>@github.com/my-org`. It is stored encrypted.
3. **First sync.** This takes a few minutes for a large organization. Later syncs skip repositories
   that haven't changed.

You can skip any step and do it later under **Sources**.

## 4. Look at the map

APIs and apps are laid out by layer, with callers on the left. Pick one to see everything a change
to it can reach, and which team to tell. Red marks a breaking change in flight. Dashed lines are
assumed: Anypoint shows a contract, but no repository scan has confirmed what is used.

## 5. Check a change

Open an API in the **API hub** and choose **Check a change**. The current spec is filled in if it
was synced. Add your changed spec and you get:

- each breaking change, with a way to make it without breaking anyone
- the consumers it affects and their teams
- the version number the change calls for
- a changelog entry

**Fields** answers the question the other way round: pick a field and see who reads it.

## 6. Check pull requests

In the repository that holds the spec:

```bash
java -jar path/to/apiguard.jar init \
    --api orders-exp-api \
    --spec src/main/resources/api/orders.raml \
    --server https://blipradius.example.com
```

This writes `.blipradius.yml` and a workflow in `.github/workflows/blipradius.yml`. With
`--ci bitbucket` it writes `bitbucket-pipelines.yml` instead, see [ci-bitbucket.md](ci-bitbucket.md).

If your server needs an API key, add it as a repository secret named `BLIPRADIUS_API_KEY`.

Commit both files. The next pull request that changes the spec gets a comment with the breaking
changes, the affected consumers, the deployment risk and the changelog.

## Next

- [DEPLOY.md](DEPLOY.md) covers Docker, the Windows app and how credentials are stored.
- Set an API key before sharing the server, see [Securing the server](../README.md#securing-the-server).
