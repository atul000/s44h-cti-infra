# Alert Testing Evidence

The screenshots in this directory were collected during
synthetic alert testing in Grafana.

## Available evidence

- HTTP 5xx: alert firing and recovery history.
- Service Down: Telegram firing notification and recovery history.
- SSH Brute Force: alert firing.
- Middleware Errors: alert firing using both a temporary
  threshold and the seven-day baseline calculation.

## Testing limitations

Screenshots for disk usage, log ingestion failure and
some recovery events are not included.

The tests were performed in an isolated test environment
using synthetic logs. They do not represent actual
production incidents.

Production log ingestion, notification routing and
end-to-end alert behaviour still need to be validated
after the approved deployment.

No production services were stopped or disrupted
during testing.