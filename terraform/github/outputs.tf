output "ruleset_id" {
  description = "ID of the default-branch ruleset."
  value       = module.github.ruleset_id
}

output "enforcement" {
  description = "Current enforcement status of the ruleset."
  value       = module.github.enforcement
}
