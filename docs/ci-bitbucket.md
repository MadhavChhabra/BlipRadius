# Bitbucket Pipelines

`apiguard.jar init --ci bitbucket` writes a `bitbucket-pipelines.yml` that checks the spec on every
pull request and fails when a breaking change affects a known consumer.

## Setup

1. Turn on Pipelines under **Repository settings > Pipelines > Settings**.
2. Add these under **Repository settings > Repository variables**:

   | Name | Value | Secured |
   |---|---|---|
   | `BLIPRADIUS_SERVER` | your server, for example `https://blipradius.example.com` | no |
   | `BLIPRADIUS_API_KEY` | the server's API key, if it has one | yes |

3. Commit `.blipradius.yml` and `bitbucket-pipelines.yml`.

Each run compares the spec with the pull request's destination branch and saves the report as the
artifact `blipradius-report.md`. To fail on any breaking change, even without known consumers,
change `--fail-on breaking-impact` to `--fail-on breaking` in the pipeline. `--fail-on never` only
reports.

## Posting the report as a comment

Add this step after the check. It needs two more variables, `BITBUCKET_USER` and
`BITBUCKET_APP_PASSWORD`, an
[app password](https://bitbucket.org/account/settings/app-passwords/) with pull request write access.

```yaml
      - step:
          name: Comment on the pull request
          script:
            - |
              curl -X POST -u "$BITBUCKET_USER:$BITBUCKET_APP_PASSWORD" \
                -H "Content-Type: application/json" \
                "https://api.bitbucket.org/2.0/repositories/${BITBUCKET_REPO_FULL_NAME}/pullrequests/${BITBUCKET_PR_ID}/comments" \
                -d "$(jq -Rs '{content:{raw:.}}' < blipradius-report.md)"
```

## Troubleshooting

**`Could not reach BlipRadius`**: the Pipelines runner has to be able to reach `BLIPRADIUS_SERVER`.
Use a public URL or a self-hosted runner in your network.

**`git fetch` fails with `unknown revision`**: the base branch is further back than the fetch goes.
Raise `--depth` in the pipeline.
