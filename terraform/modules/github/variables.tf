variable "repository" {
  description = "Repository name (without owner) that the ruleset protects."
  type        = string
}

variable "ruleset_name" {
  description = "Display name of the default-branch ruleset."
  type        = string
  default     = "main"
}

variable "enforcement" {
  description = "Ruleset enforcement: evaluate (report only), active or disabled."
  type        = string
  default     = "evaluate"

  validation {
    condition     = contains(["evaluate", "active", "disabled"], var.enforcement)
    error_message = "enforcement must be one of evaluate, active or disabled."
  }
}

variable "required_checks" {
  description = "Required status check contexts (the job names emitted by validate.yml)."
  type        = list(string)
  default     = ["validate", "ansible", "terraform"]
}

variable "checks_integration_id" {
  description = "App ID that must report the required checks (15368 = GitHub Actions). Null accepts any source."
  type        = number
  default     = 15368
}

variable "bypass_app_id" {
  description = "App ID (not installation ID) of the promoter GitHub App allowed to push image bumps straight to main."
  type        = number
}
