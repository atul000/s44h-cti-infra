# HTTP 5xx Error Rate

## 1. What fired

This alert fires when more than 1% of HTTP requests
return a 5xx status code within a 5-minute window.

This usually means something is going wrong on the
server side. It could be an application issue,
a middleware failure or a problem with an upstream
service.

Severity: Page

## 2. Where to look

Start by checking whether all the services are running.

    systemctl status s44h-cti.service --no-pager
    systemctl status s44h-middleware.service --no-pager
    systemctl status caddy.service --no-pager

If the services are running, check their recent logs
to see if anything unusual happened.

    journalctl -u s44h-cti.service --since "15 minutes ago" --no-pager

    journalctl -u s44h-middleware.service --since "15 minutes ago" --no-pager

    journalctl -u caddy.service --since "15 minutes ago" --no-pager

Also check the Grafana dashboard. Look at the request
count, error rate and response latency. The Error Log
Tail panel might help narrow down the issue.

In Grafana Explore, use the following query to
inspect production Caddy access logs:

    {job="s44h-cti", environment="production", service_name="caddy", log_origin="journald"} | json

To inspect HTTP 5xx responses specifically, use:

    {job="s44h-cti", environment="production", service_name="caddy", log_origin="journald"} | json | status >= 500 | status < 600 | __error__=""

Review the HTTP status code, request URI and
response duration to identify affected endpoints.

Sensitive headers and query parameter values
are removed or redacted during log processing.

If Caddy access logs are missing, check whether
access logging is enabled and investigate Vector.

Also check the Log Ingestion Failure alert.

## 3. Real or flapping (under 2 minutes)

Before taking any action, check whether the errors
are still occurring or if it was just a temporary spike.

Look at the total number of requests as well.
For example, if there were only two requests and one
failed, the error rate would be 50%.

Check if there was a recent deployment or configuration
change around the time the errors started.

Make sure logs are still reaching Grafana. Missing
logs should not be considered a sign of recovery.

## 4. Fix

1. Find out which service or endpoint is returning
   the errors.
2. Go through the relevant logs and look for exceptions,
   connection failures or timeout errors.
3. Check whether the issue is related to an upstream
   service or resource availability.
4. If the issue started after a deployment, discuss
   a possible rollback with the responsible engineer.
5. If a service restart or configuration change is
   required, get approval before proceeding.
6. Keep monitoring Grafana after the fix to make sure
   the errors are not coming back.

Do not make changes to production without approval.

## 5. Close

The incident can be closed once the error rate drops
to 1% or below and successful requests are visible
again.

Check that response times are back to normal and
the alert has resolved.

Make a short note of what caused the issue, what was
done to fix it and when the service recovered.

## 6. If alert wrong

False positives:

Low traffic or a short-lived upstream failure can
trigger this alert even when there is no major outage.
Synthetic traffic could also affect the results if
the environment filters are incorrect.

False negatives:

If Caddy access logging is disabled, logs are not
reaching Loki or HTTP status codes are not being
parsed correctly, the alert might miss actual errors.

Cost:

Too many false alerts can lead to unnecessary paging
and alert fatigue. Missing a genuine alert could leave
users experiencing errors for longer than necessary.

## Testing notes

The alert was tested using synthetic HTTP access
logs submitted to Grafana Cloud Loki.

The alert condition and Telegram notifications
were verified in the test environment.

The proposed Caddy access logging configuration
was tested locally using sample HTTP requests.

Removal of selected sensitive headers and query
parameters was verified using dummy credentials.

The production LogQL query has been executed
in Grafana Explore without reported errors.

The production alert remains paused until Caddy
access logging, log ingestion and notification
routing have been verified.

End-to-end production HTTP monitoring has not
yet been tested.

## Threshold decision

The HTTP error threshold is kept at 1% over
a 5-minute window without a minimum request count.

This allows the alert to detect failures even
during periods of low application traffic.

The trade-off is that a single failed request
could trigger an alert when request volume is low.

Engineers should check the total request count
before deciding whether immediate intervention
is necessary.

The threshold can be reviewed after collecting
representative production traffic data.