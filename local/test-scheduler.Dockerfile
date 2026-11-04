# Newman with CronManager, for scheduled test runs (service test-scheduler in local/compose.yaml).
# Both come from their published images; only the CronManager binary is copied over.

FROM turnerrainer/cronmanager:0.2.3-alpha AS cronmanager

FROM postman/newman:6.1.3-ubuntu
COPY --from=cronmanager /app/cronmanager /usr/local/bin/cronmanager
WORKDIR /etc/newman
ENTRYPOINT ["/usr/local/bin/cronmanager", "--config", "/etc/cronmanager/cronmanager.yaml"]
