# Disk Usage

## 1. What fired

This alert fires when disk usage goes above 80%.

If the disk continues to fill up, the application
may struggle to write data or generate logs.
In some cases, services may stop working completely.

Severity: Warn

## 2. Where to look

Start by checking the available disk space.

    df -h
    df -h /opt/s44h-cti/data

Check whether the filesystem is running out of inodes.

    df -i /opt/s44h-cti/data

Find out which directories are using the most space.

    du -h --max-depth=1 /opt/s44h-cti/data 2>/dev/null | sort -hr

Check how much space the system journal is using.

    journalctl --disk-usage

Check whether the disk monitoring timer is running.

    systemctl status s44h-disk-check.timer --no-pager

Review the latest disk measurements.

    journalctl -u s44h-disk-check.service -n 20 --no-pager

Also check the latest disk usage value in Grafana
and compare it with the actual server measurement.

In Grafana Explore, use the following query to
inspect production disk usage measurements:

    {job="s44h-cti", environment="production", service_name="disk-check", log_origin="journald"} | json | check="disk-usage"

Check the usage_percent field and the timestamp
of the latest measurement.

The monitoring timer runs approximately every minute.

If recent measurements are missing, check the disk
monitoring service, its timer and Vector.

Also check the Log Ingestion Failure alert.

Missing measurements should not be interpreted
as healthy disk usage.

## 3. Real or flapping (under 2 minutes)

Check the current disk usage directly using df.

If usage is still above 80%, the alert is valid.

If usage has already dropped, check whether a
temporary file, backup or scheduled cleanup
caused the spike.

Make sure the disk measurement in Grafana is recent.
An old measurement might not reflect the current
state of the server.

## 4. Fix

1. Identify which directories or files are taking
   up the most space.
2. Check whether old logs, backups or temporary
   files are responsible.
3. Discuss which files can safely be removed or
   archived with the responsible engineer.
4. If logs are growing too quickly, review the
   existing log rotation and retention settings.
5. If the application genuinely needs more storage,
   discuss increasing the disk capacity.
6. Check disk usage again after the issue is fixed.

Do not delete application data, logs or backups
without approval.

## 5. Close

Confirm that disk usage has dropped to 80% or below
and is no longer increasing rapidly.

Make sure the disk monitoring timer is running
and fresh measurements are reaching Grafana.

Check that the alert has resolved and the application
is working normally.

Record what caused the disk usage to increase and
what was done to resolve it.

## 6. If alert wrong

False positives:

A temporary backup or a large file being processed
could briefly increase disk usage. An outdated
measurement could also cause confusion.

False negatives:

The monitoring script might stop running, or the
logging pipeline might stop sending measurements.

Monitoring the wrong filesystem could also cause
the alert to miss a genuine storage problem.

Cost:

False alerts can lead to unnecessary investigation.
Missing a real disk space issue could result in
application failures, lost logs or downtime.

## Testing notes

The disk monitoring script was tested locally
under normal usage, threshold breach and error
conditions.

Synthetic disk usage measurements were used to
verify the Grafana alert and its recovery.

The production LogQL query has been executed
in Grafana Explore without reported errors.

No production disk was intentionally filled
or modified during testing.

The production alert remains paused until the
monitoring timer, filesystem access and log
ingestion have been verified.

Live disk monitoring and controlled alert
testing remain pending.