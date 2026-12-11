## 0.2.0

### New Features

- Add `write_model_file` variable (default `model.yaml`): writes the merged data model, for `nac validate` and `nac test`; set it to an empty string to disable

### Other Changes

- The module reads its default values from `nac/defaults.yaml`, which is published with the schema, the example rule and the example test; the `defaults/` folder is removed

## 0.1.0

### New Features

- Administration: users, lock users, roles, tags, device access groups and their device assignment
- AAA: LDAP, RADIUS, SSO and TACACS+ servers, password policy, session settings
- Device Management
  - Network devices, credential profiles
  - Device groups and their device assignment
  - Port groups, port group rules and the port assignment
  - Performance policies, config backup jobs, config preferences
- Providers: provider profiles, NSO provider policies
- Configuration Templates: templates and template jobs
- Golden Configuration: global variables, templates, jobs
- Data Gateways
  - Destinations, global parameters, pools, resource configuration
  - Device assignment
  - Collection jobs and their cadence
- Alerts: system and device notification policies, suppression policies
- System Settings
  - Alarm settings, alarm severities, device alarm manager, metric thresholds
  - Data retention (device and network performance), backup destination, file servers
  - Syslog and trap destinations, gNMI, health, survey and topology discovery settings
  - Login banner, smart licensing transport, static route
  - TE general settings, link affinity, flex-algo affinity
- Resource Pools
- L2VPN
  - VPN services, route policies, ID pools, QoS profile IDs, Y.1731 profiles
  - Tag, RD and ETAG sets, EVPN route type sets
- L3VPN
  - VPN services, route policies, QoS profile IDs
  - Tag sets, source and destination prefix sets
- Traffic Engineering
  - SR-TE policies, ODN templates, SID lists
  - Bandwidth on demand, local congestion mitigation (with interface thresholds)
  - Demand matrix (domains and global configuration)
