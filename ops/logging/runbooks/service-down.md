# Service Down

## 1. What fired

This alert is intended to detect when the application
or middleware service stops running or stops sending
logs for more than 10 minutes.

It could be an actual service failure or an issue
with the logging pipeline.

Severity: Page

## 2. Where to look

First, check whether the application and middleware
services are running.

    systemctl is-active s44h-cti.service
    systemctl is-active s44h-middleware.service

Check their current status for any failures.

    systemctl status s44h-cti.service --no-pager
    systemctl status s44h-middleware.service --no-pager

Go through the recent logs to understand what happened.

    journalctl -u s44h-cti.service --since "15 minutes ago" --no-pager

    journalctl -u s44h-middleware.service --since "15 minutes ago" --no-pager

If both services are running but Grafana is not
receiving logs, check Vector.

    systemctl status s44h-vector.service --no-pager

    journalctl -u s44h-vector.service --since "15 minutes ago" --no-pager

## 3. Real or flapping (under 2 minutes)

Check whether the affected service is actually
stopped or has recently restarted.

If the service is active, check when the last log
was received in Grafana.

Sometimes a service may be running normally but
not generating logs because there is no activity.

Also check whether there was a recent deployment,
scheduled maintenance or logging issue.

## 4. Fix

1. Identify which service is affected.
2. Check the recent logs for crashes, startup failures
   or configuration errors.
3. Check available disk space and memory.

       df -h
       free -h

4. If the service is running but logs are missing,
   investigate Vector and its connection to Loki.
5. If a restart or configuration change is needed,
   get approval from the responsible engineer.
6. Once the issue is fixed, monitor the service
   and confirm that fresh logs are reaching Grafana.

Do not restart production services without approval.

## 5. Close

Confirm that the affected service is running and
responding as expected.

Make sure fresh logs are reaching Grafana and
the alert has returned to Normal.

Continue monitoring for at least 10 minutes to
make sure the issue does not happen again.

Record the cause of the failure, what was done
to fix it and the recovery time.

## 6. If alert wrong

False positives:

A service might not generate logs during quiet
periods. Scheduled maintenance or a temporary
logging interruption could also trigger the alert.

False negatives:

A service might continue generating logs even
when its main functionality is not working.
Incorrect service labels could also prevent
proper monitoring.

Cost:

False alerts can interrupt engineers unnecessarily.
Missing an actual service failure could result
in extended downtime for users.

## Testing notes

The missing-log alert was tested using synthetic
service logs. Grafana correctly detected missing
logs and returned to Normal when logs resumed.

The Telegram recovery notification was also verified.

The test rule is currently paused because synthetic
logs are not being generated continuously.

Actual service inactivity detection, middleware
coverage and production monitoring still need
to be validated.
