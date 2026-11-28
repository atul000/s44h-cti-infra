# Middleware Errors

## 1. What fired

This alert fires when the number of middleware
errors in the last 5 minutes exceeds the average
5-minute error count over the previous 7 days,
excluding the current 5-minute window.

An increase in errors could indicate a problem
with the middleware, an external dependency
or a recent application change.

Severity: Warn

## 2. Where to look

Start by checking whether the middleware service
is running normally.

    systemctl status s44h-middleware.service --no-pager

Check the recent middleware logs.

    journalctl -u s44h-middleware.service --since "15 minutes ago" --no-pager

Look for errors, exceptions and connection failures.

    journalctl -u s44h-middleware.service --since "30 minutes ago" --no-pager | grep -Ei 'error|exception|failed|timeout'

Check whether the application service is also
experiencing issues.

    systemctl status s44h-cti.service --no-pager

Check available system resources.

    free -h
    df -h

Open Grafana and compare the current middleware
error count with its historical baseline.

Check the Error Log Tail panel for more details.

## 3. Real or flapping (under 2 minutes)

Check whether the errors are still occurring
or if there was only a temporary increase.

Look for repeated error messages. If the same
error keeps appearing, there may be an underlying
issue that needs attention.

Check whether a recent deployment or configuration
change happened around the same time.

Also consider the amount of historical data
available. If the baseline is close to zero,
even a single error could trigger the alert.

## 4. Fix

1. Identify the most common error in the logs.
2. Check whether the issue is related to the
   middleware itself or an external dependency.
3. Look for connection failures, timeouts,
   resource limitations or configuration issues.
4. If the errors started after a deployment,
   discuss the changes with the responsible engineer.
5. Get approval before restarting the service,
   changing configuration or rolling back a release.
6. Continue monitoring the error count after
   the issue has been addressed.

Do not make production changes without approval.

## 5. Close

Confirm that the middleware is running normally
and the error count has returned to or below
its historical baseline.

Make sure fresh logs are reaching Grafana and
the alert has resolved.

Monitor the service for another 10 to 15 minutes
to check whether the errors return.

Record the cause, actions taken and recovery time.

## 6. If alert wrong

False positives:

A temporary dependency failure or an unusually
low historical baseline could trigger the alert
without a major service issue.

An increase in normal application traffic could
also lead to a higher absolute error count.

False negatives:

A historically high error count could make
the baseline too high to detect smaller issues.

Missing logs, incorrect error-level parsing or
logging failures could hide actual middleware errors.

Cost:

Frequent false alerts can create unnecessary
investigation work and alert fatigue.

Missing genuine errors could lead to application
failures, delayed processing or poor user experience.

## Testing notes

The alert was tested using synthetic middleware
error logs in Grafana.

Both firing and recovery notifications were
verified through Telegram.

The 7-day baseline calculation was implemented,
but a full 7 days of representative production
history has not yet been validated.

Production log ingestion and baseline accuracy
must be verified before relying on this alert.
