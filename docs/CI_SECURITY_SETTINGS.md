# How the CI/CD pipelines are secured (GitHub Environments, rulesets and Renovate)

This documentation explains how the GitHub Actions pipelines of the `harvester-cloud` repository protect the cloud provider credentials (Google Cloud, Microsoft Azure, AWS and DigitalOcean), which repository settings are involved, and how maintainers work with them day to day.

Most of these protections live in the repository **Settings**, not in the code, so they are not visible in a diff. This page is the reference for what is configured and why.

## IMPORTANT: understand the threat model

The cloud credentials used by the pipelines can create and destroy real infrastructure. A workflow that receives them must never run code that has not been reviewed.

Two facts drive every setting described below:

* **A workflow runs the version of its files found on the branch it is triggered from.** Anyone with write access can push a branch with a modified workflow or Terraform file. If the credentials were available to every branch, that code would receive them before any review.
* **`terraform plan` is not read-only from a security point of view.** It downloads and runs providers and evaluates data sources (for example `external` or `http`) with the credentials in the environment. A plan must therefore be treated like any other code execution.

The rule that follows is simple: **cloud credentials are only released to code on `main`, or to branches that only trusted actors can write to.**

## Cloud credentials: one GitHub Environment per provider

Cloud credentials are **not** stored as repository secrets. Each provider has its own GitHub Environment (`Settings → Environments`), so a job only receives the credentials of the cloud it targets.

| Environment | Secrets | Workflows |
|---|---|---|
| `gcp-ci` | `GCP_CREDENTIALS`, `GCP_PROJECT_ID` | `terraform-plan.yaml` (`gcp_terraform_plan`), `test-google-cloud-infra-only.yaml`, `test-rancher-integration.yaml`, `cluster-performance-benchmark.yaml` |
| `azure-ci` | `AZURE_CREDENTIALS`, `AZURE_SUBSCRIPTION_ID` | `terraform-plan.yaml` (`azure_terraform_plan`), `test-azure-infra-only.yaml` |
| `aws-ci` | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION` | `terraform-plan.yaml` (`aws_terraform_plan`), `test-aws-cloud-infra-only.yaml`, `test-aws-harvester-ops.yaml` |
| `digitalocean-ci` | `DIGITALOCEAN_TOKEN` | `terraform-plan.yaml` (`digitalocean_terraform_plan`), `test-digitalocean-infra-only.yaml` |

Every job that needs cloud credentials declares its environment:

```yaml
jobs:
  gcp_vm_terraform_deploy:
    runs-on: ubuntu-26.04
    environment: gcp-ci
```

### Environment settings (same on all four environments)

| Setting | Value | Why |
|---|---|---|
| Deployment branches and tags | Selected branches: `main`, `renovate/*` | Credentials are only released to reviewed code on `main` and to Renovate branches, which are protected by a ruleset (see below). Any other branch is rejected. |
| Required reviewers | Off | Test workflows are only triggered manually by maintainers, and the plan on `main` runs on already reviewed code. |
| Allow administrators to bypass configured protection rules | Off | The branch restriction also applies to administrators, so a run from the wrong branch cannot get the credentials by mistake. |

### Repository secrets

Only secrets that are **not** cloud credentials remain at repository level:

* `GEMINI_API_KEY`
* `RANCHER_PASSWORD`

## Terraform plan on pull requests

`terraform-plan.yaml` runs on push to `main`, on manual dispatch and on pull requests. The provider plan jobs are skipped on pull requests, whether they come from a fork or from a branch of this repository:

```yaml
  gcp_terraform_plan:
    runs-on: ubuntu-26.04
    # Credentials only on trusted refs (push to main, manual dispatch): never on PRs, fork or internal
    if: github.event_name != 'pull_request'
    environment: gcp-ci
```

The job-level `if` is evaluated before the environment, so on a pull request the jobs show as **skipped** (grey), not failed. A skipped job counts as successful for required status checks, so external contributors do not see red checks.

The plan with credentials runs after the merge, on push to `main`. Format and documentation checks still run on every pull request (see below).

## Renovate branches: repository ruleset

Renovate opens pull requests from branches of this repository (`renovate/...`). Maintainers need to run the deploy/destroy test workflows on those branches **before** merging, so `renovate/*` is an allowed deployment branch in the environments.

To prevent anyone else from creating or pushing to a branch named `renovate/...` and receiving the credentials that way, a repository ruleset reserves those branches to Renovate (`Settings → Rules → Rulesets`):

| Setting | Value |
|---|---|
| Ruleset name | `renovate-branches-bot-only` |
| Enforcement status | Active |
| Target branches | Include by pattern: `renovate/**` |
| Rules | Restrict creations, Restrict updates, Restrict deletions, Block force pushes |
| Bypass list | Repository admin (Always), Renovate GitHub App `renovate-rancher` (Always) |

**GitHub Actions is intentionally not in the bypass list.** Adding it would let any workflow with `contents: write`, triggered from any branch, push to `renovate/**` branches and defeat the purpose of the ruleset.

## Documentation and format check (`terraform-lint-and-doc.yaml`)

The workflow runs `terraform fmt` and regenerates every `docs.md` with `terraform-docs` on each pull request. What happens next depends on where the pull request comes from:

| Pull request | Behavior |
|---|---|
| Internal branch (not Renovate) | Changes are committed and pushed automatically by `github-actions[bot]` (`chore: auto-update terraform-docs and fmt [skip ci]`). |
| Renovate branch (`renovate/...`) | No push (the ruleset would reject it). If changes are needed, the job shows a **warning** and stays green. |
| Fork | No push (no write permission on forks). If changes are needed, the job **fails**: the contributor must run `terraform fmt` and regenerate the docs locally. |

Documentation left behind by a Renovate pull request (for example a provider version in `docs.md`) is realigned automatically by the next internal pull request, which regenerates all `docs.md` files. Maintainers can also update it manually on the Renovate branch, as repository admins are in the ruleset bypass list.

## PROCEDURES

### Test a Renovate pull request before merging

1. Open the pull request and check the **Commits** tab. It must only contain commits from `renovate-rancher[bot]`. If anything else is there, find out where it comes from before going further.

2. Go to `Actions`, select the test workflow of the provider involved (for example `Test DigitalOcean VM deploy and destroy`), click `Run workflow` and select the Renovate branch (for example `renovate/main-digitalocean-2.x`).

3. Review the result before merging the pull request.

### Run Renovate on demand (rebase, retry)

Renovate is self-hosted and runs through `renovate-vault.yml` on a schedule (weekdays). Ticking the rebase/retry checkbox in a Renovate pull request has no effect until the next Renovate run. To apply it immediately, go to `Actions`, select the `Renovate` workflow and click `Run workflow` on `main`.

### Test a workflow change from a feature branch

Runs from a feature branch cannot receive the cloud credentials. To test a change to a cloud workflow before merging:

1. Go to `Settings → Environments → <provider>-ci` and add a deployment branch rule with the **exact** name of your branch.

2. Run the workflow from your branch.

3. **Remove the rule** as soon as the test is done.

### Rotate or add a cloud secret

Go to `Settings → Environments → <provider>-ci → Environment secrets`. Do not create cloud credentials as repository secrets.

### Add a new workflow that needs cloud credentials

Add `environment: <provider>-ci` to every job that uses the provider secrets. Without it the job does not receive the credentials. If the workflow can be triggered by `pull_request`, skip those jobs on pull requests with `if: github.event_name != 'pull_request'`.

## TROUBLESHOOTING

* **`Branch "<branch>" is not allowed to deploy to <provider>-ci due to environment protection rules.`**
The workflow was run from a branch that is neither `main` nor `renovate/*`. Run it from `main`, or follow [Test a workflow change from a feature branch](#test-a-workflow-change-from-a-feature-branch).

* **`GH013: Repository rule violations found for refs/heads/renovate/...` / `Cannot update this protected ref.`**
Someone (or a workflow) that is not in the ruleset bypass list tried to push to a Renovate branch. This is expected for `github-actions[bot]`; `terraform-lint-and-doc.yaml` does not push to `renovate/...` branches.

* **A cloud job fails because a secret is empty.**
Check that the job declares the right `environment:` and that the secret exists in that environment with exactly the same name.
