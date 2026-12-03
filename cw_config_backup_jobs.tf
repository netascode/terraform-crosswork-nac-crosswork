### CONFIG BACKUP JOBS ###

resource "crosswork_config_backup_jobs" "backup_job" {
  for_each               = { for job in try(local.crosswork.device_management.configuration.backup_and_restore.backup_jobs, []) : job.name => job }
  instance               = var.instance
  name                   = each.key
  start_at_time          = "${each.value.start_at_time}:00Z"
  repeat_every_hours     = try(each.value.repeat_every_hours, null)
  repeat_every_days      = try(each.value.repeat_every_days, null)
  repeat_every_week_days = try(each.value.repeat_every_week_days, null)
  repeat_every_months    = try(each.value.repeat_every_months, null)
  devices                = try(length(each.value.devices) == 0, true) ? null : [for device in each.value.devices : crosswork_network_devices.network_device[device].id]
  device_groups          = try(length(each.value.device_groups) == 0, true) ? null : [for path in each.value.device_groups : local.device_group_ids[join("/", [for segment in split("/", path) : replace(segment, "%", "%25")])]]

  depends_on = [
    crosswork_network_devices.network_device,
    crosswork_assign_devices_to_device_group.assignment
  ]
}
