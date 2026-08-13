# Pin the demo to a concrete public-ECR nginx release so it exercises the same
# immutable-image path as a tenant application.
FROM public.ecr.aws/docker/library/nginx:1.27.5-alpine

ARG DEMO_VERSION=dev
ARG HEALTH_STATUS=200

COPY nginx.conf /etc/nginx/nginx.conf
COPY index.html /usr/share/nginx/html/index.html

# The demo deliberately accepts only the statuses used by the acceptance
# sequence. A bad health release is therefore explicit and reproducible.
RUN case "${HEALTH_STATUS}" in 200|503) ;; *) exit 64 ;; esac \
    && sed -i "s/__DEMO_VERSION__/${DEMO_VERSION}/g" /usr/share/nginx/html/index.html \
    && printf '{"version":"%s","health_status":%s}\n' "${DEMO_VERSION}" "${HEALTH_STATUS}" > /usr/share/nginx/html/version.json \
    && sed -i "s/__HEALTH_STATUS__/${HEALTH_STATUS}/g" /etc/nginx/nginx.conf \
    && mkdir -p /tmp/nginx/client_temp /tmp/nginx/proxy_temp /tmp/nginx/fastcgi_temp /tmp/nginx/uwsgi_temp /tmp/nginx/scgi_temp \
    && chown -R nginx:nginx /tmp/nginx /usr/share/nginx/html /etc/nginx/nginx.conf

# nginx normally starts as root so it can write its PID and cache files. This
# config moves those files under /tmp, allowing the demo to run non-root.
USER nginx
EXPOSE 8080

# DEGRADE_AFTER_SECONDS / DEGRADE_AT_EPOCH (plaintext RuntimeConfig.environment,
# not baked into the image) are optional and unset by default -- when set, a
# background timer touches /tmp/degraded, flipping /healthz from HEALTH_STATUS
# to 503. Lets a release start healthy, register real ALB targets, then
# degrade mid-flight, for testing rollback paths that need a target to go
# unhealthy rather than never register at all.
#
# DEGRADE_AFTER_SECONDS is relative to *this container's* start -- confirmed
# live 2026-08-13 that this lets a Protected-profile bake dodge its own
# rollback alarm: when ECS replaces an unhealthy task, the replacement is a
# fresh container whose relative timer restarts from zero, so it is healthy
# again for the same window before degrading again. That heal-degrade-replace
# cycle can run faster than the alarm's evaluation window (2 consecutive
# 60s periods > 0), so CloudWatch's UnHealthyHostCount alternates 0/2/0/2 and
# never alarms even though the release never actually recovers.
#
# DEGRADE_AT_EPOCH is an absolute Unix timestamp instead -- every task,
# including ones ECS spawns as replacements *after* the epoch has passed, is
# already past it and touches the marker (near-)immediately, so the escape
# above isn't available. Takes precedence if both are set.
CMD ["/bin/sh", "-c", "if [ -n \"$DEGRADE_AT_EPOCH\" ]; then d=$(( DEGRADE_AT_EPOCH - $(date +%s) )); if [ \"$d\" -lt 0 ]; then d=0; fi; (sleep \"$d\" && touch /tmp/degraded) & elif [ -n \"$DEGRADE_AFTER_SECONDS\" ]; then (sleep \"$DEGRADE_AFTER_SECONDS\" && touch /tmp/degraded) & fi; exec nginx -g 'daemon off;'"]
