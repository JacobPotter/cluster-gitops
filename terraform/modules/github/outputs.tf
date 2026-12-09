output "ruleset_id" {
  description = "ID of the default-branch ruleset."
  value       = github_repository_ruleset.default_branch.ruleset_id
}

output "enforcement" {
  description = "Current enforcement status of the ruleset."
  value       = github_repository_ruleset.default_branch.enforcement
}
