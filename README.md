# DevOps Assignment – Flask, Docker, Kubernetes and AWS

A small Flask REST application packaged with Docker, tested with pytest, validated by GitHub Actions, deployed to a local Kubernetes cluster (Kind), and published to Amazon ECR for deployment on Amazon EC2.

## Project architecture

![DevOps Assignment end-to-end architecture](docs/architecture-diagram.svg)

[Open the architecture diagram](docs/architecture-diagram.svg)

### CI and delivery flow

```mermaid
flowchart LR
    A[Developer] --> B[GitHub repository]
    B --> C[GitHub Actions]
    C --> D[Install Python dependencies]
    D --> E[Run pytest]
    E --> F[Build Docker image]
    F --> G[CI result]
    G --> H[Build/tag image for release]
    H --> I[Amazon ECR]
    I --> J[Amazon EC2]
    J --> K[Docker container]
    K --> L[Gunicorn]
    L --> M[Flask API]
```

The GitHub Actions workflow currently performs automated tests and a Docker build. Publishing to ECR and deploying to EC2 are separate, manually executed release steps; they are not an automatic GitHub Actions deployment.

### Kubernetes architecture (Kind)

```mermaid
flowchart TB
    U[Developer / curl] --> PF[kubectl port-forward<br/>localhost:8080 to Service:80]
    subgraph KIND[Kind Kubernetes cluster]
      S[Service: devops-service<br/>port 80 to targetPort 5000]
      S --> P1[Flask Pod 1]
      S --> P2[Flask Pod 2]
      D[Deployment: devops-app<br/>replicas: 2] -. manages .-> P1
      D -. manages .-> P2
      C[ConfigMap: app-config<br/>APP_NAME] -. environment .-> P1
      C -. environment .-> P2
    end
    PF --> S
```

### AWS deployment architecture

```mermaid
flowchart TB
    DEV[Developer workstation] -->|docker push| ECR[Amazon ECR<br/>devops-assignment:v1]
    ROLE[EC2 instance profile<br/>ECR read-only permissions] -->|authorizes image pull| EC2
    ECR -->|docker pull| EC2[Amazon EC2<br/>Ubuntu]
    INTERNET[Internet client] -->|HTTP :80| SG[EC2 Security Group]
    SG -->|TCP :80| DOCKER[Docker container<br/>host 80 to container 5000]
    EC2 --> DOCKER
    DOCKER --> G[Gunicorn]
    G --> APP[Flask application]
```

## Application endpoints

| Method | Path | Purpose | Expected response |
|---|---|---|---|
| GET | `/` | Welcome message | HTTP 200 JSON |
| GET | `/health` | Health check | HTTP 200 JSON |

The application reads `APP_NAME` from the environment. If it is not set, it uses `DevOps Assignment Application`.

## Repository layout

```text
.
├── app/
│   ├── __init__.py
│   └── main.py
├── tests/
│   └── test_app.py
├── .github/
│   └── workflows/
│       └── ci.yml
├── Dockerfile
├── requirements.txt
├── requirements-dev.txt
└── README.md
```

## Run locally (Ubuntu / WSL)

From the repository root:

```bash
python3 -m venv venv
source venv/bin/activate
pip install -r requirements-dev.txt
pytest -v
python app/main.py
```

In another terminal:

```bash
curl -i http://127.0.0.1:5000/
curl -i http://127.0.0.1:5000/health
```

Stop the development server with `Ctrl+C`.

## Build and run with Docker

```bash
docker build -t devops-assignment:v1 .
docker run -d --name devops-app -p 5000:5000 \
  -e APP_NAME="My Docker DevOps Project" \
  devops-assignment:v1
```

Verify:

```bash
docker ps
docker logs devops-app
curl -i http://127.0.0.1:5000/
curl -i http://127.0.0.1:5000/health
```

The Dockerfile uses Python 3.12 slim, installs dependencies, copies the Flask application, runs as a non-root user, and starts Gunicorn on port 5000.

## Kubernetes deployment (Kind)

The project was deployed to a local Kind cluster in namespace `devops`. The deployment uses two replicas, a ConfigMap for `APP_NAME`, HTTP liveness/readiness probes on `/health`, and a Service that targets container port 5000.

Check resources:

```bash
kubectl get nodes
kubectl get deployments,pods,services,configmaps -n devops
kubectl rollout status deployment/devops-app -n devops
```

Access the Service from the workstation:

```bash
kubectl port-forward -n devops service/devops-service 8080:80
```

In a second terminal:

```bash
curl -i http://127.0.0.1:8080/
curl -i http://127.0.0.1:8080/health
```

The port-forward process must remain running while testing. Stop it with `Ctrl+C`.

### Self-healing verification

Delete one Pod and confirm that the Deployment's ReplicaSet creates a replacement:

```bash
kubectl get pods -n devops
kubectl delete pod <pod-name> -n devops
kubectl get pods -n devops -w
kubectl get deployments -n devops
```

The expected Deployment state is `2/2` ready replicas.

## AWS deployment (Mumbai: ap-south-1)

The release image was pushed to the private ECR repository:

```text
< AWS_ACCOUNT_ID >.dkr.ecr.ap-south-1.amazonaws.com/devops-assignment:v1
```

Replace `AWS_ACCOUNT_ID` with the account ID from your own AWS environment. Do not commit AWS access keys, secret keys, passwords, private key files, or credential files to this repository.

### Push an image to ECR from a trusted workstation

Prerequisites: AWS CLI v2, Docker, and an IAM identity with the required ECR push permissions.

```bash
export AWS_REGION=ap-south-1
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export ECR_URI=$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/devops-assignment

aws ecr get-login-password --region "$AWS_REGION" | \
  docker login --username AWS --password-stdin \
  "$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"

docker build -t devops-assignment:v1 .
docker tag devops-assignment:v1 "$ECR_URI:v1"
docker push "$ECR_URI:v1"
```

### Run the image on EC2

The EC2 instance should have an instance profile with ECR pull permissions (for example, `AmazonEC2ContainerRegistryReadOnly`). Its security group should allow inbound HTTP on port 80. Restrict SSH access to trusted sources; do not expose port 5000 publicly.

On the EC2 Ubuntu instance, install Docker and AWS CLI v2 if they are not already installed. Then:

```bash
export AWS_REGION=ap-south-1
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export ECR_URI=$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/devops-assignment

aws ecr get-login-password --region "$AWS_REGION" | \
  docker login --username AWS --password-stdin \
  "$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"

docker pull "$ECR_URI:v1"
docker run -d --name devops-production-app \
  --restart unless-stopped \
  -p 80:5000 \
  "$ECR_URI:v1"
```

Verify on EC2:

```bash
docker ps
docker logs devops-production-app
curl -i http://localhost/
curl -i http://localhost/health
```

Then browse to `http://<EC2_PUBLIC_IPV4>/`. The public address can change when an instance is stopped and started unless an Elastic IP is associated.

## CI pipeline and tests

The workflow at `.github/workflows/ci.yml` runs on pushes to `main` and pull requests targeting `main`. It checks out the source, configures Python 3.12, installs `requirements-dev.txt`, runs `python -m pytest -v`, and builds the Docker image.

The test suite covers the home endpoint and health endpoint. See [CI/CD and testing](docs/ci-cd-testing.md) for the pipeline stages and verification commands.

## Documentation

- [Architecture diagrams and deployment notes](docs/architecture.md)
- [CI/CD pipeline and testing](docs/ci-cd-testing.md)

## Security and operations notes

- Use IAM roles/instance profiles on EC2 rather than long-lived access keys on servers.
- Keep secrets out of source control and container images.
- Limit inbound SSH to trusted IP addresses or use Systems Manager Session Manager.
- Expose only required ports (HTTP/HTTPS); keep the Flask container port private behind the host/service.
- Use immutable image tags or commit-SHA tags for traceable releases in a production workflow.
- The current GitHub Actions workflow builds and tests; ECR publishing and EC2 deployment are manual release steps.
- Stop or terminate cloud resources when they are no longer needed to avoid ongoing charges.
