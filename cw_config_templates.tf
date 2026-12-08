### CONFIG TEMPLATES SHARED ###

locals {
  config_templates_defaults = try(local.defaults.crosswork.device_management.configuration.templates, {})
  config_templates          = { for template in try(local.crosswork.device_management.configuration.templates, []) : template.name => template }
  config_template_file_entries = flatten([
    for directory in var.config_template_directories : [
      for path in fileset(".", "${directory}/**/*.vm") : { key = abspath(path), path = path }
    ]
  ])
  config_template_files_by_path = {
    for key, paths in {
      for entry in concat(local.config_template_file_entries, [for path in var.config_template_files : { key = abspath(path), path = path }]) : entry.key => entry.path...
    } : key => paths[0]
  }
  config_template_scripts = {
    for name, template in local.config_templates : name => replace(file(local.config_template_files_by_path[abspath(template.file)]), "\r\n", "\n")
    if contains(keys(local.config_template_files_by_path), abspath(template.file))
  }
  config_template_script_names = {
    for name, script in local.config_template_scripts : name => distinct([
      for match in regexall("\\$!?\\{?([A-Za-z_][A-Za-z0-9_]*)", script) : match[0]
    ])
  }
  config_template_script_own_names = {
    for name, script in local.config_template_scripts : name => concat(
      [for match in regexall("#set\\s*\\(\\s*\\$!?\\{?([A-Za-z_][A-Za-z0-9_]*)", script) : match[0]],
      [for match in regexall("#foreach\\s*\\(\\s*\\$!?\\{?([A-Za-z_][A-Za-z0-9_]*)", script) : match[0]],
      ["foreach", "velocityCount", "velocityHasNext"]
    )
  }
  config_template_undefined_variables = {
    for name, used in local.config_template_script_names : name => [
      for variable in used : variable
      if !contains([for declared in try(local.config_templates[name].variables, []) : declared.name], variable)
      && !contains(local.config_template_script_own_names[name], variable)
    ]
  }
}

resource "terraform_data" "config_templates_validation" {
  lifecycle {
    precondition {
      condition     = alltrue([for name, template in local.config_templates : contains(keys(local.config_template_files_by_path), abspath(template.file))])
      error_message = "The `file` of a Config Templates template was not found. List its folder in `config_template_directories` or the file in `config_template_files`: ${join(", ", [for name, template in local.config_templates : "${name} (${template.file})" if !contains(keys(local.config_template_files_by_path), abspath(template.file))])}"
    }
    precondition {
      condition     = alltrue([for name, variables in local.config_template_undefined_variables : length(variables) == 0])
      error_message = "A Config Templates script uses a variable that the template does not declare in `variables`: ${join(", ", flatten([for name, variables in local.config_template_undefined_variables : [for variable in variables : "${name} (${variable})"]]))}"
    }
  }
}

### CONFIG TEMPLATES ###

locals {
  config_template_variable_types = {
    string       = "string"
    integer      = "integer"
    ipv4_address = "ipv4Address"
    dropdown     = "dropdown"
    checkbox     = "checkbox"
    radio_button = "radioButton"
    text_area    = "textArea"
  }
  config_template_variables = {
    for name, template in local.config_templates : name => [
      for variable in try(template.variables, []) : {
        name         = variable.name
        display_name = try(variable.display_name, null)
        description  = try(variable.description, null)
        type         = local.config_template_variable_types[variable.type]
        value        = can(tostring(variable.value)) ? tostring(variable.value) : jsonencode(variable.value)
        options      = try(length(variable.options) == 0, true) ? null : variable.options
        mandatory    = try(variable.mandatory, null)
      }
    ]
  }
}

resource "crosswork_config_templates" "template" {
  for_each      = local.config_templates
  instance      = var.instance
  name          = each.key
  configlet     = local.config_template_scripts[each.key]
  description   = try(each.value.description, try(local.config_templates_defaults.description, null))
  notes         = try(each.value.notes, try(local.config_templates_defaults.notes, null))
  tags          = try(each.value.tags, try(local.config_templates_defaults.tags, null)) == null ? null : toset(try(each.value.tags, local.config_templates_defaults.tags))
  category      = try(each.value.category, try(local.config_templates_defaults.category, null))
  device_types  = try(each.value.device_types, try(local.config_templates_defaults.device_types, null)) == null ? null : toset(try(each.value.device_types, local.config_templates_defaults.device_types))
  users         = try(each.value.users, try(local.config_templates_defaults.users, null)) == null ? null : toset(try(each.value.users, local.config_templates_defaults.users))
  read_template = try(each.value.read_template, try(local.config_templates_defaults.read_template, null))
  version       = try(each.value.version, try(local.config_templates_defaults.version, null))
  variables     = length(local.config_template_variables[each.key]) == 0 ? null : local.config_template_variables[each.key]

  depends_on = [
    crosswork_users.user,
    terraform_data.config_templates_validation
  ]
}

### CONFIG TEMPLATES JOBS ###

locals {
  config_template_group_devices = {
    for name, template in local.config_templates : name => flatten([
      for path in try(template.device_groups, []) : [
        for key, devices in local.device_group_devices : devices
        if key == join("/", [for segment in split("/", path) : replace(segment, "%", "%25")])
        || startswith(key, "${join("/", [for segment in split("/", path) : replace(segment, "%", "%25")])}/")
      ]
    ])
  }

  config_template_applied = flatten([
    for device in local.network_devices : [
      for applied in try(device.config_templates, []) : {
        template = applied.name
        device   = device.name
        values   = { for variable in try(applied.variables, []) : variable.name => can(tostring(variable.value)) ? tostring(variable.value) : jsonencode(variable.value) }
      }
    ]
  ])
  config_template_applied_values = { for applied in local.config_template_applied : format("%s/%s", applied.template, applied.device) => applied.values }

  # The devices of a template: those it lists, those of its groups and those that apply it
  config_template_devices = {
    for name, template in local.config_templates : name => {
      for device in distinct(concat(
        try(template.devices, []),
        local.config_template_group_devices[name],
        [for applied in local.config_template_applied : applied.device if applied.template == name]
        )) : device => [
        for variable in local.config_template_variables[name] : {
          name  = variable.name
          value = lookup(try(local.config_template_applied_values[format("%s/%s", name, device)], {}), variable.name, variable.value)
        }
      ]
    }
  }
  config_template_jobs = { for name, devices in local.config_template_devices : name => devices if length(devices) > 0 }
  config_template_job_tiers = { for tier in range(10) : tier => {
    for name, devices in local.config_template_jobs : name => devices
    if try(local.config_templates[name].order, try(local.config_templates_defaults.order, 0)) == tier
  } }
  config_template_trigger = { for name, template in local.config_templates : name => sha256(jsonencode({
    script               = try(local.config_template_scripts[name], "")
    version              = try(template.version, try(local.config_templates_defaults.version, 1))
    backup_before_deploy = try(template.backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, false))
    rollback_on_failure  = try(template.rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, false))
    # Keyed by name: jsonencode sorts the keys, so reordering the variables in the YAML does not re-run the job.
    variables = { for variable in local.config_template_variables[name] : variable.name => {
      type  = variable.type
      value = variable.value
    } }
  })) }
}

resource "crosswork_config_template_jobs" "job_0" {
  for_each             = local.config_template_job_tiers[0]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_network_devices.network_device,
    crosswork_config_templates.template,
    crosswork_golden_config_jobs.job_9
  ]
}

resource "crosswork_config_template_jobs" "job_1" {
  for_each             = local.config_template_job_tiers[1]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_0
  ]
}

resource "crosswork_config_template_jobs" "job_2" {
  for_each             = local.config_template_job_tiers[2]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_1
  ]
}

resource "crosswork_config_template_jobs" "job_3" {
  for_each             = local.config_template_job_tiers[3]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_2
  ]
}

resource "crosswork_config_template_jobs" "job_4" {
  for_each             = local.config_template_job_tiers[4]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_3
  ]
}

resource "crosswork_config_template_jobs" "job_5" {
  for_each             = local.config_template_job_tiers[5]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_4
  ]
}

resource "crosswork_config_template_jobs" "job_6" {
  for_each             = local.config_template_job_tiers[6]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_5
  ]
}

resource "crosswork_config_template_jobs" "job_7" {
  for_each             = local.config_template_job_tiers[7]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_6
  ]
}

resource "crosswork_config_template_jobs" "job_8" {
  for_each             = local.config_template_job_tiers[8]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_7
  ]
}

resource "crosswork_config_template_jobs" "job_9" {
  for_each             = local.config_template_job_tiers[9]
  instance             = var.instance
  template_name        = crosswork_config_templates.template[each.key].name
  version              = crosswork_config_templates.template[each.key].version
  backup_before_deploy = try(local.config_templates[each.key].backup_before_deploy, try(local.config_templates_defaults.backup_before_deploy, null))
  rollback_on_failure  = try(local.config_templates[each.key].rollback_on_failure, try(local.config_templates_defaults.rollback_on_failure, null))
  deployment_timeout   = try(local.config_templates[each.key].deployment_timeout, try(local.config_templates_defaults.deployment_timeout, null))
  trigger              = local.config_template_trigger[each.key]
  devices              = { for device, variables in each.value : device => { variables = length(variables) == 0 ? null : variables } }

  depends_on = [
    crosswork_config_template_jobs.job_8
  ]
}
