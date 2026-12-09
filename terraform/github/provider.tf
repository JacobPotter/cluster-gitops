# Authenticates with the GITHUB_TOKEN environment variable (a token with
# repository administration rights, e.g. `export GITHUB_TOKEN=$(gh auth token)`).
provider "github" {
  owner = var.github_owner
}
