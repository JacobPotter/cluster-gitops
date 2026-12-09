# Default-branch ruleset: changes land through PRs with green CI and linear
# history. The promoter GitHub App bypasses it so promote.yml can push
# chore(deploy) image bumps directly (GITHUB_TOKEN cannot be a bypass actor).
resource "github_repository_ruleset" "default_branch" {
  name        = var.ruleset_name
  repository  = var.repository
  target      = "branch"
  enforcement = var.enforcement

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  bypass_actors {
    actor_id    = var.bypass_app_id
    actor_type  = "Integration"
    bypass_mode = "always"
  }

  rules {
    deletion                = true
    non_fast_forward        = true
    required_linear_history = true

    # PR-only, explicitly: no approvals required in this solo repo. The
    # promoter App's bypass still lets promote.yml push directly.
    pull_request {
      required_approving_review_count = 0
    }

    required_status_checks {
      strict_required_status_checks_policy = false

      dynamic "required_check" {
        for_each = toset(var.required_checks)
        content {
          context        = required_check.value
          integration_id = var.checks_integration_id
        }
      }
    }
  }
}
