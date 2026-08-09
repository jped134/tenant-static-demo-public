# Tenant static demo

This is the disposable acceptance application for Control Plane Deployments v2.
It deliberately uses the normal tenant container workflow: CodeBuild builds an
immutable ECR image, ECS deploys it behind the application load balancer, and
the control plane observes the same health and log surfaces exposed to users.

## Control Plane preset

Use the **Deploy demo** action (or the normal release API) with these values:

- Dockerfile: `examples/tenant-static-demo/Dockerfile`
- Build context: `examples/tenant-static-demo`
- Container port: `8080`
- Health path: `/healthz`
- Runtime profile: **Quick**

`DEMO_VERSION` is a non-secret build argument used to make releases visibly
different. `HEALTH_STATUS=503` intentionally makes `/healthz` fail and is used
to verify the ECS circuit-breaker rollback path.

## Local smoke test

```sh
docker build \
  --build-arg DEMO_VERSION=v1 \
  --build-arg HEALTH_STATUS=200 \
  -t agentplane-tenant-demo:v1 \
  examples/tenant-static-demo
docker run --rm -p 8080:8080 agentplane-tenant-demo:v1
curl -i http://127.0.0.1:8080/healthz
curl -s http://127.0.0.1:8080/version.json
```

For the failure case, build with `--build-arg HEALTH_STATUS=503`; the container
still serves its page but fails the target-group health probe, so the deployment
worker must leave the previous healthy release active.
