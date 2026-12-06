# S44H-CTI Logging and Monitoring

## Overview

This setup provides centralized logging and monitoring
for the S44H-CTI application and its supporting services.

Vector collects and processes server logs before forwarding
them to Grafana Cloud Loki. Grafana is used to search logs,
visualize application performance and generate alerts.

The main goal is to identify application errors, service
failures, disk space issues, suspicious SSH activity and
log delivery problems without manually checking the server.

## How it works

- Vector collects logs from journald and /var/log/auth.log.
- Logs are parsed, classified and scrubbed of sensitive data.
- Processed logs are forwarded to Grafana Cloud Loki.
- Systemd timers monitor disk usage, application service
  status and Vector dropped-event metrics.
- Grafana dashboards and alert rules use the collected data.
- Telegram is used for test notifications.

## Services being monitored

- S44H-CTI application
- S44H middleware
- Caddy web server
- SSH service
- Disk usage
- Application service health
- Vector log ingestion and buffer drops

## Project structure

- vector.yaml - Log collection, processing and redaction.
- install.sh - Installation and rollback handling.
- systemd/ - Service and timer configurations.
- scripts/ - Disk, service health and Vector monitoring.
- caddy/ - Proposed Caddy access logging configuration.
- alerts/ - Test and production alert configurations.
- dashboard/ - Production Grafana dashboard.
- dashboards/ - Exported test dashboard.
- runbooks/ - Alert troubleshooting guides.
- tests/ - Installer regression tests.
- vendor/ - Locally supplied Vector installation archive.

## Deployment status

The configuration has been prepared and tested locally.
Production deployment requires review and approval from
the responsible engineer.

All production alert rules are configured as paused.
The installer does not automatically start services.

## Agent selection

Vector was selected because it supports journald,
file-based log collection, structured log processing
and sensitive data redaction before forwarding logs.

It also supports disk buffering, internal metrics
and direct integration with Grafana Cloud Loki.

## Logging destination comparison

The following providers were evaluated based on
pricing, retention, query capabilities and security.

Prices were reviewed on December 6, 2026.
All prices are in USD per month.

| Provider | 5 GB/month | 50 GB/month | Retention | Query language |
| --- | --- | --- | --- | --- |
| Grafana Cloud Free | $0 | $0 | 14 days | LogQL |
| Axiom Personal / Cloud | $0 | $0 within free limits, otherwise $25+ | 30 days on Personal | APL |
| Better Stack | Approx. $0.21 | Approx. $4.94 | 3 days assumed | SQL |
| SigNoz Cloud | $49 | $49 | 15 days | SQL and query builder |

Axiom Personal includes 500 GB of monthly data
loading, 25 GB of storage and 10 GB-hours of
query compute. The paid Cloud plan starts at $25
per month.

Better Stack includes 3 GB of free monthly
ingestion with three-day retention. Additional
ingestion costs $0.10 per GB and retention costs
$0.05 per GB per month at the selected regional rate.

The estimated Better Stack costs assume uniform
ingestion, three-day retention and standard queries.
Actual charges depend on region and usage.

SigNoz Cloud has a minimum monthly charge of $49,
which includes $49 of usage. Log ingestion costs
$0.30 per GB with 15-day retention.

Grafana Cloud provides the most predictable cost
for the expected logging volume without requiring
a paid subscription.

### Authentication and security

| Provider | Authentication | Write-only ingestion |
| --- | --- | --- |
| Grafana Cloud | Scoped access policy tokens | Supported |
| Axiom | Dataset-scoped API tokens | Supported |
| Better Stack | Source-specific ingestion tokens | Supported |
| SigNoz Cloud | Ingestion keys | Supported |

SSO availability depends on the provider and
subscription plan. Enterprise SSO availability
has not been independently verified.

### Query performance

Grafana Loki queries were successfully tested using
synthetic logs in Grafana Explore.

Axiom, Better Stack and SigNoz were evaluated
through their published product documentation.

Comparable numerical query performance benchmarks
have not been established. Actual performance depends
on data volume, query complexity and indexing.

### Selected provider

Grafana Cloud Loki was selected because its free
tier supports up to 50 GB of monthly log ingestion
with 14-day retention and does not require a credit card.

It also provides integrated dashboards, alerting
and scoped ingestion credentials, making it suitable
for the current monitoring requirements.

### References

- https://grafana.com/pricing/
- https://axiom.co/pricing
- https://betterstack.com/pricing
- https://signoz.io/pricing/



## Installation prerequisites

The installer is designed for an Ubuntu Linux server
running on x86_64 architecture.

Before running the installer, the administrator must
ensure the following requirements are met:

- Root privileges are available.
- The s44h-logs service account exists.
- The service account has permission to read the
  system journal and /var/log/auth.log.
- The required system commands are installed.
- Outbound HTTPS connectivity to Grafana Cloud is available.
- Grafana Loki credentials have been provisioned securely.

The following directories must already exist:

- /etc/s44h-logging/
- /usr/local/bin/
- /usr/local/libexec/s44h/
- /etc/systemd/system/

These directories must be controlled by the administrator
and must not be writable by unprivileged users.

### Vector installation archive

The installer uses Vector version 0.62.0.

The Linux x86_64 installation archive must be placed at:

    ops/logging/vendor/vector-0.62.0-linux-x86_64.tar.gz

The archive is not included in the Git repository.

The installer verifies the SHA-256 checksum before
extracting and installing the Vector executable.

If the checksum does not match, installation stops.

### Installation safety

The installer does not overwrite existing files that
contain different content.

If an installation fails, rollback attempts to remove
only the files created during that installation attempt.

Existing files are preserved.

The installer does not automatically enable or start
the monitoring services.

The installer has passed local regression tests.
Full installation testing on Ubuntu remains pending.

## Grafana credentials

Vector requires the following environment variables
to authenticate with Grafana Cloud Loki:

- GRAFANA_LOKI_URL
- GRAFANA_LOKI_USER
- GRAFANA_LOKI_TOKEN

The administrator must provision these values in:

    /etc/s44h-logging/grafana.env

The file should contain:

    GRAFANA_LOKI_URL=https://<loki-endpoint>
    GRAFANA_LOKI_USER=<loki-user-id>
    GRAFANA_LOKI_TOKEN=<write-only-token>

Use a Grafana Cloud access policy token with only
the logs:write permission for the intended stack.

The credential file must be owned by s44h-logs
and have permissions set to 0400.

The administrator can enforce these permissions using:

    sudo chown s44h-logs:s44h-logs /etc/s44h-logging/grafana.env
    sudo chmod 0400 /etc/s44h-logging/grafana.env

Never commit actual credentials to Git or include
them in screenshots, documentation or application logs.

### Credential rotation

If a token expires or needs to be replaced:

1. Generate a new write-only token in Grafana Cloud.
2. Securely update the existing credential file.
3. Verify file ownership and permissions.
4. Restart the Vector service after obtaining approval.
5. Confirm that new logs are reaching Grafana Loki.
6. Revoke the previous token after successful verification.

If a token is suspected of being compromised,
revoke it immediately and provision a replacement.

Credential rotation does not require changes to
the Vector configuration or application code.

## Installation procedure

The following steps must be performed by the
responsible engineer after reviewing and approving
the configuration.

From the root of the repository, run:

    sudo bash ops/logging/install.sh

The installer verifies the prerequisites, archive
checksum, Vector configuration and systemd unit files.

If an existing file differs from the supplied
configuration, the installer stops and requires
manual review.

Do not remove existing files simply to bypass
an installation conflict.

### Start the monitoring services

After successful installation and approval, enable
and start Vector:

    sudo systemctl enable --now s44h-vector.service

Enable the monitoring timers:

    sudo systemctl enable --now s44h-disk-check.timer
    sudo systemctl enable --now s44h-service-check.timer
    sudo systemctl enable --now s44h-vector-monitor.timer

### Verify service status

    systemctl status s44h-vector.service
    systemctl list-timers --all 's44h-*'

Review recent Vector logs:

    sudo journalctl -u s44h-vector.service -n 50 --no-pager

Check the monitoring script output:

    sudo journalctl -u s44h-disk-check.service -n 10 --no-pager
    sudo journalctl -u s44h-service-check.service -n 10 --no-pager
    sudo journalctl -u s44h-vector-monitor.service -n 10 --no-pager

Open Grafana Explore and select the Loki datasource.

Use the following query to verify log ingestion:

    {job="s44h-cti", environment="production"}

Confirm that logs are arriving with the expected
service names and that sensitive information is
not visible.

Do not enable production alerts until log ingestion
and notification routing have been verified.

## Caddy access logging

The existing Caddy configuration does not have
HTTP access logging enabled.

A proposed configuration is available in:

- caddy/Caddyfile.proposed
- caddy/access-logging.caddy

The proposed changes enable structured JSON access
logs while preserving the existing reverse proxy
and TLS configuration.

Sensitive request and response headers are removed
before logs are written. Selected sensitive query
parameters are also removed.

Vector provides an additional layer of redaction
before forwarding logs to Grafana Cloud Loki.

### Deployment procedure

1. Review the proposed Caddy configuration against
   the current production configuration.
2. Back up the existing Caddyfile.
3. Apply the approved access logging changes.
4. Validate the configuration using:

       sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile

5. Reload Caddy only after successful validation:

       sudo systemctl reload caddy

6. Verify that the application remains accessible.
7. Confirm that HTTP access logs appear in journald
   and Grafana Loki.

Use the following LogQL query to inspect Caddy logs:

    {job="s44h-cti", environment="production", service_name="caddy"}

The access logging snippet has been tested locally
using sample HTTP requests and dummy credentials.

Full production configuration validation and
deployment remain pending.

## Security and data protection

Vector runs under a dedicated non-root service
account called s44h-logs.

Systemd security restrictions include:

- NoNewPrivileges
- ProtectSystem=strict
- ProtectHome
- PrivateTmp
- Restricted filesystem access

### Sensitive data redaction

Vector processes logs before forwarding them to Loki.

The redaction configuration covers:

- Authentication and authorization headers.
- API keys, passwords and access tokens.
- Cookies and session credentials.
- Email addresses.
- Sensitive fields in nested JSON objects.
- HTTP query parameter values.

Query parameter names are preserved where possible
to support troubleshooting.

Both journald and SSH processing transforms are
configured to drop events if a runtime redaction
failure occurs.

This prevents unprocessed events from being forwarded
when the transform fails.

### Buffer and dropped-event monitoring

Vector uses a disk buffer with a configured maximum
size of 512 MiB.

If the buffer becomes full, new events are dropped
rather than allowing unlimited disk usage.

A monitoring script checks Vector's internal metrics
approximately every minute and reports new buffer drops.

The internal metrics endpoint is restricted to:

    127.0.0.1:9598

The monitoring script currently tracks Loki buffer
drops rather than all redaction-related event drops.

### Security testing

Redaction has been tested using sample structured
and plain-text logs containing dummy credentials.

Failure-handling tests have also confirmed that
malformed SSH and journald events are dropped.

These tests cover selected scenarios and do not
guarantee that every possible sensitive data format
will be detected.

Further validation with representative production
logs is required.

## Monitoring and alerts

Six production alert rules are available in:

    alerts/alert-rules.yaml

All rules use a one-minute evaluation interval.

| Alert | Condition | Severity |
| --- | --- | --- |
| HTTP 5xx | Error rate above 1% over 5 minutes | Page |
| Service Down | Missing service logs or unhealthy service status | Page |
| Disk Usage | Disk usage above 80% | Warn |
| SSH Brute Force | More than 20 failed attempts from the same IP within 10 minutes | Info |
| Middleware Errors | Error count above the seven-day historical average | Warn |
| Log Ingestion Failure | No monitoring heartbeat received for 5 minutes | Page |

### Service availability monitoring

The Service Down alert monitors both the S44H-CTI
application and middleware.

The alert detects:

- Missing application or middleware logs for 10 minutes.
- Missing active service health checks for 3 minutes.
- Service status errors reported within the last 2 minutes.

### Log ingestion monitoring

The Vector monitoring script generates regular
monitoring records that are forwarded to Loki.

If no monitoring records are received for five minutes,
the ingestion failure alert is triggered.

This helps detect log delivery interruptions even
when the application is not generating traffic.

### Notification routing

Alert severity levels are classified as follows:

- Page: Critical issues requiring immediate attention.
- Warn: Issues requiring investigation.
- Info: Events requiring awareness or review.

Telegram notifications have been tested using
synthetic alerts.

Production notification destinations and routing
policies must be configured and approved before
enabling the production alerts.

### Alert deployment status

All six production LogQL queries have been executed
in Grafana Explore without reported errors.

Production alerts are currently configured as paused.

Actual alert behaviour, notification delivery and
recovery must be verified after deployment.

The middleware alert requires seven days of
representative production logs for a reliable baseline.

## Grafana dashboard

The production dashboard is available at:

    dashboard/dashboard.json

The dashboard contains four panels:

1. HTTP request volume and 5xx error rate.
2. HTTP response latency (p50 and p95).
3. Recent application and infrastructure errors.
4. Currently firing production alerts.

The dashboard uses the Grafana Cloud Loki datasource
and filters logs by the production environment.

A separate test dashboard is available at:

    dashboards/s44h-cti-dashboard-test.json

The test dashboard has been verified using synthetic
logs and test alerts.

The production dashboard has been prepared and
validated as JSON but still requires import and
verification against live production data.

## Incident response

Troubleshooting runbooks are available in the
runbooks directory.

| Incident | Runbook |
| --- | --- |
| HTTP 5xx errors | http-5xx.md |
| Service failure | service-down.md |
| High disk usage | disk-usage.md |
| SSH brute force | ssh-brute-force.md |
| Middleware errors | middleware-errors.md |
| Log ingestion failure | log-ingestion-failure.md |

Each runbook provides:

- An explanation of the alert condition.
- Commands and queries for investigating the issue.
- Steps to distinguish actual incidents from temporary issues.
- Recommended recovery procedures.
- Instructions for confirming incident resolution.
- Guidance on false positives and false negatives.

Production recovery actions must be reviewed and
approved by the responsible engineer.

## Testing and validation

The following checks have been completed during
development:

| Test | Result |
| --- | --- |
| Vector configuration validation | Passed |
| Vector automated tests | 27/27 passed |
| Installer regression tests | 7/7 passed |
| Bash script syntax validation | Passed |
| Sensitive data redaction | Passed for tested scenarios |
| Redaction failure handling | Passed |
| Vector buffer drop monitoring | Passed locally |
| Service status monitoring | Passed with mocked services |
| Caddy access logging | Passed locally |
| Production LogQL query execution | No reported errors |
| Production dashboard JSON validation | Passed |
| Test Telegram notifications | Passed |

Synthetic logs were used to verify alert conditions,
notification delivery and recovery behaviour.

These tests do not represent a complete end-to-end
production deployment.

## Current limitations

The following items require further verification:

- Full installer execution on Ubuntu.
- Production service permissions and startup.
- End-to-end log collection from the production VPS.
- Production Caddy configuration validation.
- Production dashboard import and verification.
- Production notification routing.
- Seven-day middleware error baseline.
- Controlled production alert fire drills.

Actual production log volume and storage costs
will be evaluated after deployment.

## Deployment approval

Production changes must be reviewed and approved
by the responsible engineer.

No production application services have been stopped
or intentionally disrupted during development.

Production alert rules must remain paused until
the required deployment checks are completed.

## Threat model

### Compromised service account

If an attacker gains control of the s44h-logs
account, they could read system journals,
authentication logs and other files accessible
through its group memberships.

These logs may contain sensitive application
information, IP addresses and credentials that
have not yet been processed by Vector.

The account can also read the Loki ingestion
credentials and access its writable buffer directory.

The service runs without root privileges and
uses systemd security restrictions to reduce
its access to the rest of the system.

### Compromised ingestion token

The Grafana token is restricted to logs:write.

A stolen token could be used to submit unauthorized
logs, generate misleading monitoring records or
consume the available ingestion quota.

The token does not grant permission to query
stored logs or administer Grafana resources.

A compromised token must be revoked and replaced.

### Redaction example

Before processing:

    /api/users?token=abc123&email=user@example.com

After Vector processing:

    /api/users?token=[REDACTED]&email=[REDACTED]

Parameter names are preserved for troubleshooting,
while their values are masked before transmission.

Redaction protects forwarded logs but does not
remove sensitive information from the original
server logs.

## Notification routing

Telegram is used for alert notifications.

Three separate contact points and notification
policies have been configured based on severity.

| Severity | Contact point | Sound | Group wait | Group interval | Repeat interval |
| --- | --- | --- | --- | --- | --- |
| Page | s44h-page-telegram | Enabled | 0s | 1m | 15m |
| Warn | s44h-warn-telegram | Silent | 30s | 5m | 2h |
| Info | s44h-info-telegram | Silent | 1m | 10m | 12h |

All three policies match the following labels:

- project=s44h-cti
- environment=production

Each policy also matches its respective severity.

Critical alerts have no additional grouping delay.
Warning and informational alerts are configured
to arrive silently to reduce unnecessary disruption.

The existing test contact point remains separate
from the production notification policies.

Telegram credentials are stored in Grafana and
must not be committed to the repository.

The notification policies and timing settings
have been verified in the Grafana interface.

End-to-end routing tests and approval of production
recipients are pending. Production alert rules
must remain paused until deployment is approved.