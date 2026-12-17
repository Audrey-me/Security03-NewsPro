variable "region" {
  type    = string
  default = "us-east-1"
}

variable "project" {
  description = "Prefix for resource names."
  type        = string
  default     = "newspro"
}

variable "schedule_enabled" {
  description = "Keep false until the real Lambda code is in place."
  type        = bool
  default     = false
}

variable "nova_model_id" {
  description = "Bedrock inference profile ID. Must start with a region prefix such as us."
  type        = string
  default     = "us.amazon.nova-2-lite-v1:0"
}

variable "elevenlabs_api_key" {
  type      = string
  sensitive = true
  ephemeral = true
}

variable "sender_domain" {
  description = "Domain the digest is sent from."
  type        = string
  default     = "kosisochukwuakaeze.com"
}

variable "my_email" {
  description = "Receives the daily news."
  type        = string
  sensitive   = true
}

variable "api_keys_version" {
  description = "Increase by 1 to push changed API keys to SSM."
  type        = number
  default     = 1
}
