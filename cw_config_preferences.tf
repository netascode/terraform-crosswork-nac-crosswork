### CONFIG PREFERENCES ###

# The controller replaces the whole object on a write, so every key is sent: a key the model leaves out takes its default.
resource "crosswork_config_preferences" "config_preferences" {
  count                     = try(local.crosswork.device_management.configuration.preferences, null) != null ? 1 : 0
  instance                  = var.instance
  timeout                   = try(local.crosswork.device_management.configuration.preferences.timeout, local.defaults.crosswork.device_management.configuration.preferences.timeout, null)
  max_backup_versions       = try(local.crosswork.device_management.configuration.preferences.max_backup_versions, local.defaults.crosswork.device_management.configuration.preferences.max_backup_versions, null)
  max_backup_retention_days = try(local.crosswork.device_management.configuration.preferences.max_backup_retention_days, local.defaults.crosswork.device_management.configuration.preferences.max_backup_retention_days, null)
  alarm_threshold           = try(local.crosswork.device_management.configuration.preferences.alarm_threshold, local.defaults.crosswork.device_management.configuration.preferences.alarm_threshold, null)
  job_retention_days        = try(local.crosswork.device_management.configuration.preferences.job_retention_days, local.defaults.crosswork.device_management.configuration.preferences.job_retention_days, null)
  backup_on_device_add      = try(local.crosswork.device_management.configuration.preferences.backup_on_device_add, local.defaults.crosswork.device_management.configuration.preferences.backup_on_device_add, null)
  backup_on_config_change   = try(local.crosswork.device_management.configuration.preferences.backup_on_config_change, local.defaults.crosswork.device_management.configuration.preferences.backup_on_config_change, null)
  hold_off_timer            = try(local.crosswork.device_management.configuration.preferences.hold_off_timer, local.defaults.crosswork.device_management.configuration.preferences.hold_off_timer, null)
  copy_using_ems            = try(local.crosswork.device_management.configuration.preferences.copy_using_ems, local.defaults.crosswork.device_management.configuration.preferences.copy_using_ems, null)
  syslog_and_traps          = try(local.crosswork.device_management.configuration.preferences.syslog_and_traps, local.defaults.crosswork.device_management.configuration.preferences.syslog_and_traps, null)
  synchronize_with_nso      = try(local.crosswork.device_management.configuration.preferences.synchronize_with_nso, local.defaults.crosswork.device_management.configuration.preferences.synchronize_with_nso, null)
}
