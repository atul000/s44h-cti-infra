# Log Ingestion Failure

## 1. What fired

This alert fires when Grafana Loki has not received
a Vector monitoring heartbeat within the last
5 minutes.

This could indicate that Vector has stopped running,
the monitoring timer has failed or logs are not
being delivered to Grafana Cloud.

Severity: Page

## 2. Where to look

Check whether Vector is running.

    systemctl status s44h-vector.service --no-pager

Review recent Vector logs.

    journalctl -u s44h-vector.service --since "15 minutes ago" --no-pager

Check the Vector monitoring timer.

    systemctl status s44h-vector-monitor.timer --no-pager

Review the monitoring script output.

    journalctl -u s44h-vector-monitor.service -n 20 --no-pager

Check whether Vector's internal metrics endpoint
is responding.

    curl --max-time 5 -fsS http://127.0.0.1:9598/metrics | head -n 20

Check available disk space.

    df -h

In Grafana Explore, check the latest monitoring
records using:

    {job="s44h-cti", environment="production", service_name="vector-monitor", log_origin="journald"} | json | check="vector-drops"

Review the timestamps and new_drops field.

## 3. Real or flapping (under 2 minutes)

Check whether Vector is running and whether the
monitoring timer is generating fresh records.

If records are visible locally but missing from
Grafana, investigate the log delivery pipeline.

Look for authentication errors, network failures,
buffer issues or recent configuration changes.

A temporary network interruption could delay
log delivery without a complete service failure.

## 4. Fix

1. Identify whether the issue is with Vector,
   the monitoring timer or the connection to Loki.

2. Review Vector logs for authentication,
   configuration or network errors.

3. Check whether the server has sufficient
   disk space for the Vector buffer.

4. If authentication fails, ask the responsible
   engineer to verify the Grafana credentials.

5. Obtain approval before restarting services,
   rotating credentials or changing configuration.

6. Confirm that monitoring records and application
   logs are reaching Grafana again.

Do not expose credentials during troubleshooting.

Do not delete the Vector buffer or restart
production services without approval.

## 5. Close

Confirm that Vector and its monitoring timer
are running normally.

Verify that fresh monitoring records and
application logs are reaching Grafana.

Check whether new buffer drops are occurring.

Confirm that the alert has returned to Normal.

Continue monitoring for at least 10 minutes.

Record the cause, recovery time and any known
log loss during the incident.

## 6. If alert wrong

False positives:

Temporary network interruptions or delayed log
delivery could trigger the alert even when
Vector is still running.

A failed monitoring timer could also trigger
the alert while other logs continue to arrive.

False negatives:

Monitoring heartbeats may continue arriving
even if an individual log source has failed.

The alert does not detect every type of log loss
or redaction-related event drop.

Cost:

False alerts can interrupt engineers unnecessarily.

Missing a genuine ingestion failure could leave
application errors and security incidents undetected.

## Testing notes

The heartbeat alert was tested using synthetic
monitoring records submitted to Grafana Cloud Loki.

Both firing and recovery notifications were
verified through Telegram.

Vector buffer drop monitoring was tested locally
using simulated delivery failures and mocked metrics.

The production alert remains paused until
deployment and end-to-end validation are completed.

Actual production log delivery failure testing
remains pending.