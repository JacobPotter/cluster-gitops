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
  description = "Ruleset enforcement: active, or disabled to pause it. evaluate needs GitHub Enterprise and is rejected on this plan (docs/github-ruleset.md)."
  type        = string
  default     = "active"
}

variable "promoter_app_id" {
  description = "App ID of the gitops-promoter-bot GitHub App (cluster-gitops Actions variable PROMOTER_APP_ID). It bypasses the ruleset for promote.yml pushes."
  type        = number
  default     = 6138593
}
