variable "github_owner" {
  description = "GitHub user or organization that owns the repository."
  type        = string
  default     = "JacobPotter"
}

variable "repository" {
  description = "Repository whose default branch is protected."
  type        = string
  default     = "cluster-gitops"
}

variable "enforcement" {
  description = "Ruleset enforcement. Start with evaluate, switch to active after a test promote dispatch succeeds."
  type        = string
  default     = "evaluate"
}

variable "deploy_app_id" {
  description = "App ID of the deploy GitHub App (poke-db Actions variable DEPLOY_APP_ID). It bypasses the ruleset for promote.yml pushes."
  type        = number
  default     = 5647675
}
