# CI/CD pipeline and testing

## 1. Pipeline implementation

Workflow file: `.github/workflows/ci.yml`

### Triggers

- Push to `main`.
- Pull request targeting `main`.

### Workflow stages

```mermaid
flowchart TD
  A[Push or pull request to main] --> B[GitHub Actions runner: ubuntu-latest]
  B --> C[Checkout source: actions/checkout@v4]
  C --> D[Set up Python 3.12: actions/setup-python@v5]
  D --> E[Install requirements-dev.txt]
  E --> F[Run python -m pytest -v]
  F -->|tests pass| G[Build Docker image]
  F -->|tests fail| X[Fail workflow]
  G --> H[CI job succeeds]
```

### Exact workflow actions

1. **Checkout:** retrieves the repository source code.
2. **Python setup:** configures Python 3.12 on the GitHub-hosted Ubuntu runner.
3. **Dependency installation:** upgrades pip and installs packages from `requirements-dev.txt`.
4. **Automated tests:** executes `python -m pytest -v`.
5. **Container build:** executes `docker build -t devops-assignment:ci .`.

The workflow is a CI pipeline: it validates the application and builds a Docker image. It does not currently push the image to ECR or deploy to EC2 automatically. Those release steps were performed manually using AWS CLI and Docker.

## 2. Automated test coverage

The pytest suite contains two endpoint tests:

| Test | Request | Expected result |
|---|---|---|
| Home endpoint | `GET /` | HTTP 200 and welcome-message JSON |
| Health endpoint | `GET /health` | HTTP 200 and `{"status":"healthy"}` |

Run tests locally from the repository root:

```bash
python3 -m venv venv
source venv/bin/activate
pip install -r requirements-dev.txt
python -m pytest -v
```

The completed local test run reported:

```text
tests/test_app.py::test_home_endpoint PASSED
tests/test_app.py::test_health_endpoint PASSED
2 passed
```

## 3. Docker verification

Build and start the container:

```bash
docker build -t devops-assignment:v1 .
docker run -d --name devops-app -p 5000:5000 devops-assignment:v1
```

Inspect runtime status and logs:

```bash
docker ps
docker logs devops-app
docker exec devops-app whoami
```

The Dockerfile configures a non-root user named `appuser`. The container should run as that user.

Test the API:

```bash
curl -i http://127.0.0.1:5000/
curl -i http://127.0.0.1:5000/health
```

Expected HTTP status for both endpoints: `200 OK`.

## 4. Kubernetes verification

Check cluster and workload:

```bash
kubectl get nodes
kubectl get deployments,pods,services -n devops
kubectl rollout status deployment/devops-app -n devops
kubectl logs -n devops deployment/devops-app
```

Expected deployment state: two available replicas (`2/2`).

Forward the Service locally and test:

```bash
kubectl port-forward -n devops service/devops-service 8080:80
```

In a second terminal:

```bash
curl -i http://127.0.0.1:8080/
curl -i http://127.0.0.1:8080/health
```

The port-forward command remains active in the foreground while the local endpoint is used.

### Self-healing test

```bash
kubectl get pods -n devops
kubectl delete pod <one-current-pod-name> -n devops
kubectl get pods -n devops -w
```

Expected: Kubernetes creates a replacement Pod and the Deployment returns to two ready replicas.

## 5. AWS deployment verification

On the EC2 instance:

```bash
docker ps
docker logs devops-production-app
curl -i http://localhost/
curl -i http://localhost/health
```

The verified deployment returned HTTP 200 for both endpoints. The Gunicorn logs showed the server listening on `0.0.0.0:5000`; Docker published host port 80 to container port 5000.

From a browser or external client, request:

```text
http://<EC2_PUBLIC_IPV4>/
http://<EC2_PUBLIC_IPV4>/health
```

This requires the EC2 security group to permit inbound TCP 80.

## 6. Release and security notes

- Keep AWS credentials out of GitHub, source files, screenshots, and Docker images.
- Use an EC2 instance profile for ECR pulls rather than configuring long-lived credentials on the server.
- Limit ECR push permissions to the required repository and publishing identity.
- Restrict SSH ingress to trusted sources. Prefer Systems Manager Session Manager where configured.
- Use versioned or commit-SHA image tags for release traceability.
- A future CD enhancement could add an authenticated GitHub Actions deployment job to push to ECR and update EC2, but that automation is not part of the current workflow.
