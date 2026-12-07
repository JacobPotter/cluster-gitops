variable "kubernetes_host" {
  description = "Kubernetes API server address Vault uses to review ServiceAccount tokens."
  type        = string
  default     = "https://kubernetes.default.svc:443"
}

variable "kubernetes_auth_path" {
  description = "Mount path of the Kubernetes auth method."
  type        = string
  default     = "kubernetes"
}
