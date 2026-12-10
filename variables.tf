variable "yaml_directories" {
  description = "List of paths to YAML directories."
  type        = list(string)
  default     = []
}

variable "yaml_files" {
  description = "List of paths to YAML files."
  type        = list(string)
  default     = []
}

variable "model" {
  description = "As an alternative to YAML files, a native Terraform data structure can be provided as well."
  type        = map(any)
  default     = {}
}

variable "instance" {
  description = "Name of the provider instance (controller) the resources are created on. Leave it unset to use the default instance."
  type        = string
  default     = null
}

variable "write_model_file" {
  description = "Write the merged data model to a single YAML file, e.g. for validation, testing and troubleshooting. Value is a path relative to the root module. Set to an empty string to disable."
  type        = string
  default     = "model.yaml"
  nullable    = false
}

variable "write_default_values_file" {
  description = "Write all default values to a YAML file. Value is a path pointing to the file to be created."
  type        = string
  default     = ""
}

variable "golden_configuration_directories" {
  description = "List of paths to directories with the Golden Configuration template files (`.j2`); the files in the directory and in its subfolders can be used by a template."
  type        = list(string)
  default     = []
}

variable "golden_configuration_files" {
  description = "List of paths to Golden Configuration template files (`.j2`) that a template can use."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for path in var.golden_configuration_files : endswith(path, ".j2")])
    error_message = "Every entry of `golden_configuration_files` must be the path of a file ending in .j2."
  }
}

variable "config_template_directories" {
  description = "List of paths to directories with the Config Templates script files (`.vm`); the files in the directory and in its subfolders can be used by a template."
  type        = list(string)
  default     = []
}

variable "config_template_files" {
  description = "List of paths to Config Templates script files (`.vm`) that a template can use."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for path in var.config_template_files : endswith(path, ".vm")])
    error_message = "Every entry of `config_template_files` must be the path of a file ending in .vm."
  }
}
