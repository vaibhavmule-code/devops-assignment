# Architecture and deployment notes

## 1. Application

The workload is a Flask JSON API served by Gunicorn on container TCP port 5000.

- `GET /`: returns a welcome message.
- `GET /health`: returns `{"status":"healthy"}`.
- `APP_NAME`: optional environment variable used in the welcome message.

The Docker image is based on Python 3.12 slim. The Dockerfile installs the runtime dependencies, copies the `app/` package, changes ownership to an unprivileged user, runs as that user, and starts Gunicorn.

## 2. Kubernetes on Kind

### Logical architecture

```mermaid
flowchart TB
  Client[Local curl / browser] --> PF[kubectl port-forward<br/>127.0.0.1:8080 to Service port 80]
  subgraph Cluster[Kind cluster: devops-cluster]
    subgraph NS[Namespace: devops]
      SVC[devops-service<br/>Service port 80 / targetPort 5000]
      DEP[devops-app Deployment<br/>desired replicas: 2]
      CM[app-config ConfigMap<br/>APP_NAME]
      P1[Pod replica 1<br/>Gunicorn :5000]
      P2[Pod replica 2<br/>Gunicorn :5000]
      DEP --> P1
      DEP --> P2
      CM -. environment variable .-> P1
      CM -. environment variable .-> P2
      SVC --> P1
      SVC --> P2
    end
  end
  PF --> SVC
```

### Key configuration

| Resource | Configuration |
|---|---|
| Namespace | `devops` |
| Deployment | `devops-app` |
| Replicas | 2 |
| ConfigMap | `app-config`, key `APP_NAME` |
| Service | `devops-service` |
| Container port | 5000 |
| Service port | 80 |
| Liveness probe | HTTP GET `/health` on port 5000 |
| Readiness probe | HTTP GET `/health` on port 5000 |
| Resource requests | 100m CPU, 64Mi memory |
| Resource limits | 500m CPU, 256Mi memory |

### Request path

1. Start port forwarding with `kubectl port-forward -n devops service/devops-service 8080:80`.
2. Send requests to `http://127.0.0.1:8080`.
3. The Service selects the application Pods and forwards to target port 5000.
4. Gunicorn serves the Flask application.

Port-forward is a local development/testing access path, not a public production ingress.

### Self-healing

The Deployment declares two desired replicas. Its ReplicaSet controller maintains that count. When a Pod is deleted or becomes unavailable, Kubernetes creates a replacement to restore the desired state. The liveness probe detects an unresponsive container; the readiness probe controls whether a Pod receives Service traffic.

## 3. AWS ECR and EC2

### Logical architecture

```mermaid
flowchart TB
  Workstation[Developer workstation<br/>Docker + AWS CLI] -->|authenticate and push| ECR[Amazon ECR<br/>devops-assignment:v1]
  Profile[EC2 instance profile<br/>ECR read-only policy] -->|temporary role credentials| DockerHost
  ECR -->|docker pull over HTTPS| DockerHost[Amazon EC2 Ubuntu<br/>Docker Engine]
  Browser[Client browser] -->|HTTP TCP 80| SG[EC2 security group]
  SG --> DockerHost
  DockerHost -->|host port 80 maps to container 5000| Container[Container]
  Container --> Gunicorn[Gunicorn WSGI server]
  Gunicorn --> Flask[Flask API]
```

### AWS components

- **Region:** Asia Pacific (Mumbai), `ap-south-1`.
- **ECR repository:** `devops-assignment`.
- **Image tag:** `v1`.
- **Compute:** Ubuntu EC2 instance, `t3.micro` as selected for the lab.
- **Instance profile:** `DevOpsEC2ECRRole`, attached to the EC2 instance with ECR read-only access.
- **Network:** public IPv4 and a subnet route to an Internet Gateway.
- **Security group:** inbound TCP 80 from intended clients; SSH 22 restricted to a trusted source or browser EC2 Instance Connect prefix list. Do not expose container port 5000 to the internet.
- **Container mapping:** host TCP 80 to container TCP 5000.

### Deployment sequence

1. Build the image from the repository Dockerfile.
2. Authenticate Docker to the ECR registry using AWS CLI.
3. Tag and push the image to ECR.
4. Launch or select an EC2 instance with an IAM instance profile that permits ECR image pulls.
5. Authenticate the EC2 Docker client to ECR using the instance role.
6. Pull `devops-assignment:v1`.
7. Run the container with `--restart unless-stopped` and host port 80 mapped to container port 5000.
8. Verify the root and health endpoints locally and through the instance public IPv4.

## 4. Design boundaries

The Kind cluster is a local Kubernetes demonstration. The AWS deployment described here runs the container directly on EC2 with Docker; it is not an EKS deployment. The CI workflow builds and tests the image, while ECR publication and EC2 rollout are currently manual steps.
