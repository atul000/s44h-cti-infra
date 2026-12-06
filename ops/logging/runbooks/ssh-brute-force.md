# SSH Brute Force

## 1. What fired

This alert fires when more than 20 failed SSH login
attempts are detected from the same IP address
within 10 minutes.

Someone could be trying to gain unauthorized access
to the server. However, it could also be a legitimate
user having trouble logging in.

Severity: Info

## 2. Where to look

Start by checking the recent SSH logs.

    journalctl -u ssh.service --since "15 minutes ago" --no-pager

Check failed login attempts in the authentication logs.

    grep -E 'Failed password|Failed publickey|Invalid user' /var/log/auth.log | tail -n 50

Check recent successful logins.

    last -a | head -n 20

Check whether the SSH service is running.

    systemctl status ssh.service --no-pager

Open Grafana and check the source IP associated
with the alert. Review the related authentication
logs to understand what happened.

In Grafana Explore, use the following query to
review failed SSH authentication events:

    {job="s44h-cti", environment="production", log_origin="auth_log"} | json | event="failed_login"

Check the src_ip field to identify the source
of the failed authentication attempts.

If authentication logs are missing, investigate
Vector and check the Log Ingestion Failure alert.

A Normal SSH alert does not necessarily mean
that authentication logs are being collected.

## 3. Real or flapping (under 2 minutes)

Check whether the failed login attempts are still
happening and whether they are coming from the
same IP address.

Find out if the IP belongs to a known employee
or an authorized system.

Check if any successful login occurred from the
same IP after the failed attempts.

A successful login following repeated failures
should be investigated and escalated immediately.

## 4. Fix

1. Identify the source IP and affected user accounts.
2. Review the authentication logs for suspicious
   activity or unexpected successful logins.
3. Notify the responsible engineer if the activity
   appears suspicious.
4. If blocking the IP is necessary, get approval
   before making firewall changes.
5. Review the SSH authentication settings and
   discuss any required security improvements.
6. Continue monitoring for further login attempts.

Do not modify SSH settings, block IP addresses
or restart the SSH service without approval.
Incorrect changes could lock authorized users
out of the server.

## 5. Close

Confirm that the failed login count has dropped
to 20 or below within the 10-minute window.

Check that no unauthorized access occurred and
that authentication logs are still reaching Grafana.

Confirm that the alert has resolved.

Record the source IP, investigation findings and
any actions taken during the incident.

If unauthorized access is suspected, keep the
incident open and escalate it to the security team.

## 6. If alert wrong

False positives:

A legitimate user repeatedly entering incorrect
credentials or a misconfigured automated process
could trigger this alert.

Multiple users sharing the same public IP could
also increase the failed login count.

False negatives:

Attempts spread across multiple IP addresses may
not reach the threshold for any individual IP.

Missing authentication logs or incorrect IP parsing
could also prevent the alert from detecting an issue.

Cost:

False alerts can waste investigation time and
unnecessary IP blocking may affect legitimate users.

Missing a genuine attack could lead to unauthorized
access or compromise of the server.

## Testing notes

The alert was tested using 25 synthetic failed
login events from a reserved test IP address.

Grafana detected the events and sent a Telegram
notification. Alert resolution was also verified.

Vector SSH parsing has been tested using IPv4,
IPv6 and successful authentication log samples.

No actual SSH login attempts were performed
against the production server for alert testing.

No Data is treated as Normal because failed
authentication events may not always be present.

A separate Log Ingestion Failure alert has been
added to detect interruptions in the logging pipeline.

This alert does not independently guarantee that
authentication logs are being collected correctly.

The production rule remains paused until deployment
and end-to-end validation are completed.