# GitHub ARC OpenShift Deployment Plan

## Executive Summary

This plan outlines the complete deployment process for GitHub Action Runner Controller (ARC) on an OpenShift cluster. The deployment addresses OpenShift's security context constraints while maintaining secure runner operations.

## Prerequisites Checklist

Before beginning deployment, ensure you have:

- [ ] OpenShift cluster access with admin privileges
- [ ] `oc` CLI tool installed and authenticated
- [ ] `helm` CLI tool installed (version 3.x)
- [ ] GitHub Personal Access Token (PAT) with permissions:
  - `repo` (for repository-level runners)
  - `admin:org` (for organization-level runners)
- [ ] GitHub repository or organization URL
- [ ] Network connectivity from OpenShift cluster to GitHub

## Architecture Overview

```mermaid
graph TB
    subgraph "GitHub"
        GH[GitHub Actions]
    end
    
    subgraph "OpenShift Cluster"
        subgraph "ibm-github-arc-system namespace"
            Controller[ARC Controller]
            Listener[ARC Listener]
        end
        
        subgraph "ibm-github-arc-runners namespace"
            Runner1[Ephemeral Runner 1]
            Runner2[Ephemeral Runner 2]
            RunnerN[Ephemeral Runner N]
        end
        
        SCC[Custom SecurityContextConstraint]
        CR[ClusterRole]
    end
    
    GH -->|Webhook| Listener
    Listener -->|Queue Jobs| Controller
    Controller -->|Spin Up| Runner1
    Controller -->|Spin Up| Runner2
    Controller -->|Spin Up| RunnerN
    
    SCC -.->|Enforces Security| Runner1
    SCC -.->|Enforces Security| Runner2
    SCC -.->|Enforces Security| RunnerN
    
    CR -.->|Grants Access| SCC
```

### Components

1. **Controller**: Manages lifecycle of runner resources
2. **Listener**: Receives webhooks from GitHub and queues jobs
3. **Runners**: Ephemeral containers that execute workflow jobs
4. **SecurityContextConstraint**: Custom SCC allowing uid/gid 1001/123
5. **ClusterRole**: Grants permission to use the custom SCC

## Deployment Steps

### Phase 1: Environment Setup

**Objective**: Configure environment variables and verify prerequisites

**Actions**:
1. Set namespace and installation names
2. Verify cluster access
3. Prepare GitHub credentials

**Commands**:
```bash
# Set environment variables
export GITHUB_ARC_SYSTEM_NAMESPACE="ibm-github-arc-system"
export GITHUB_ARC_SYSTEM_INSTALLATION_NAME="github-arc-system"
export GITHUB_ARC_RUNNER_NAMESPACE="ibm-github-arc-runners"
export GITHUB_ARC_RUNNER_INSTALLATION_NAME="github-arc-runners"

# Verify cluster access
oc whoami
oc cluster-info

# Verify helm installation
helm version
```

**Success Criteria**:
- All environment variables set
- Cluster access confirmed
- Helm version 3.x confirmed

---

### Phase 2: Create Security Context Constraint

**Objective**: Create custom SCC that allows ARC runners to operate within OpenShift security model

**Why This Is Needed**: 
- Default ARC runner images use uid 1001 and gid 123
- OpenShift's default SCCs don't permit these specific IDs
- Creating custom SCC maintains security while allowing runners to function

**Configuration File**: `github-arc-scc.yaml`

```yaml
---
kind: SecurityContextConstraints
metadata:
  annotations:
    kubernetes.io/description: Based on restricted SCC, but forces uid/gid 1001/123
  name: github-arc
allowHostDirVolumePlugin: false
allowHostIPC: false
allowHostNetwork: false
allowHostPID: false
allowHostPorts: false
allowPrivilegeEscalation: true
allowPrivilegedContainer: false
allowedCapabilities: null
apiVersion: security.openshift.io/v1
defaultAddCapabilities: null
fsGroup:
  ranges:
  - max: 123
    min: 123
  type: MustRunAs
groups: []
priority: null
readOnlyRootFilesystem: false
requiredDropCapabilities:
- KILL
- MKNOD
- SETUID
- SETGID
runAsUser:
  type: MustRunAs
  uid: 1001
seLinuxContext:
  type: MustRunAs
supplementalGroups:
  ranges:
  - max: 123
    min: 123
  type: MustRunAs
users: []
volumes:
- configMap
- csi
- downwardAPI
- emptyDir
- ephemeral
- persistentVolumeClaim
- projected
- secret
```

**Commands**:
```bash
# Create the SCC file
cat > github-arc-scc.yaml << 'EOF'
[paste content above]
EOF

# Apply the SCC
oc apply -f github-arc-scc.yaml

# Verify creation
oc get scc github-arc
oc describe scc github-arc
```

**Success Criteria**:
- SCC created successfully
- SCC visible in `oc get scc` output
- Description shows correct uid/gid ranges

---

### Phase 3: Create ClusterRole

**Objective**: Define ClusterRole that grants permission to use the custom SCC

**Configuration File**: `github-arc-clusterrole.yaml`

```yaml
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: system:openshift:scc:github-arc
rules:
- apiGroups:
  - security.openshift.io
  resourceNames:
  - github-arc
  resources:
  - securitycontextconstraints
  verbs:
  - use
```

**Commands**:
```bash
# Create the ClusterRole file
cat > github-arc-clusterrole.yaml << 'EOF'
[paste content above]
EOF

# Apply the ClusterRole
oc apply -f github-arc-clusterrole.yaml

# Verify creation
oc get clusterrole system:openshift:scc:github-arc
oc describe clusterrole system:openshift:scc:github-arc
```

**Success Criteria**:
- ClusterRole created successfully
- ClusterRole references the github-arc SCC
- Verb "use" is granted

---

### Phase 4: Deploy ARC System

**Objective**: Deploy the ARC controller and initial listener

**Prerequisites**:
- GitHub PAT ready
- GitHub config URL determined (repo or org level)

**Commands**:
```bash
# Set GitHub credentials (replace with your values)
export GITHUB_CONFIG_URL="https://github.com/<your_enterprise/org/repo>"
export GITHUB_PAT="<your_github_pat>"

# Deploy ARC system using Helm
helm install "${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  --create-namespace \
  --set ServiceAccount.name="${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}-gha-rs-controller" \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set-controller

# Wait for deployment
oc wait --for=condition=ready pod \
  -l app.kubernetes.io/name=gha-rs-controller \
  -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  --timeout=300s

# Verify deployment
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
oc get all -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
```

**Success Criteria**:
- Namespace created
- Controller pod running
- No error messages in pod logs

**Troubleshooting**:
```bash
# Check pod status
oc describe pod -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"

# Check logs
oc logs -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" -l app.kubernetes.io/name=gha-rs-controller
```

---

### Phase 5: Create Runner Configuration

**Objective**: Create values.yaml file with security-hardened runner configuration

**Configuration File**: `values.yaml`

```yaml
# values.yaml
---
template:
  spec:
    containers:
    - name: runner
      image: ghcr.io/actions/actions-runner:latest
      command: ["/home/runner/run.sh"]
      securityContext:
        allowPrivilegeEscalation: false
        capabilities:
          drop:
          - ALL
        runAsNonRoot: true
        runAsUser: 1001
        runAsGroup: 123
```

**Key Security Features**:
- `allowPrivilegeEscalation: false` - Prevents privilege escalation
- `capabilities.drop: ALL` - Removes all Linux capabilities
- `runAsNonRoot: true` - Enforces non-root execution
- `runAsUser: 1001` - Matches SCC requirement
- `runAsGroup: 123` - Matches SCC requirement

**Commands**:
```bash
# Create values.yaml file
cat > values.yaml << 'EOF'
[paste content above]
EOF

# Verify file creation
cat values.yaml
```

**Success Criteria**:
- values.yaml file created
- All security settings present
- uid/gid match SCC configuration

---

### Phase 6: Deploy ARC Runners

**Objective**: Deploy runner scale set with custom security configuration

**Commands**:
```bash
# Ensure GitHub credentials are set
echo "GitHub Config URL: ${GITHUB_CONFIG_URL}"
echo "GitHub PAT: ${GITHUB_PAT:0:10}..." # Show only first 10 chars

# Deploy runners
helm install "${GITHUB_ARC_RUNNER_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_RUNNER_NAMESPACE}" \
  --create-namespace \
  --set githubConfigUrl="${GITHUB_CONFIG_URL}" \
  --set githubConfigSecret.github_token="${GITHUB_PAT}" \
  --set controllerServiceAccount.name="${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}-gha-rs-controller" \
  --set controllerServiceAccount.namespace="${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -f values.yaml \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set

# Verify deployment
oc get all -n "${GITHUB_ARC_RUNNER_NAMESPACE}"
```

**Success Criteria**:
- Runner namespace created
- Listener pod appears in system namespace
- No immediate errors

---

### Phase 7: Bind ClusterRole to ServiceAccount

**Objective**: Grant runner ServiceAccount permission to use custom SCC

**Commands**:
```bash
# Add role binding
oc policy add-role-to-user system:openshift:scc:github-arc \
  -z ${GITHUB_ARC_RUNNER_INSTALLATION_NAME}-gha-rs-no-permission \
  --role-namespace=${GITHUB_ARC_RUNNER_NAMESPACE}

# Verify binding
oc get rolebinding -n "${GITHUB_ARC_RUNNER_NAMESPACE}"
oc describe rolebinding -n "${GITHUB_ARC_RUNNER_NAMESPACE}"
```

**Success Criteria**:
- RoleBinding created
- ServiceAccount has access to SCC
- No permission errors in logs

---

### Phase 8: Verify Complete Deployment

**Objective**: Confirm all components are running correctly

**Verification Commands**:
```bash
# Check system namespace
echo "=== System Namespace ==="
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
oc get svc -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"

# Check runner namespace
echo "=== Runner Namespace ==="
oc get pods -n "${GITHUB_ARC_RUNNER_NAMESPACE}"
oc get svc -n "${GITHUB_ARC_RUNNER_NAMESPACE}"

# Check for listener pod in system namespace
echo "=== Listeners ==="
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" | grep listener

# Check logs for errors
echo "=== Controller Logs ==="
oc logs -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" -l app.kubernetes.io/name=gha-rs-controller --tail=50

echo "=== Listener Logs ==="
oc logs -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" -l app.kubernetes.io/part-of=gha-rs-${GITHUB_ARC_RUNNER_INSTALLATION_NAME} --tail=50
```

**Expected Results**:
- 1 controller pod in system namespace (Running)
- 1 listener pod in system namespace (Running)
- No runner pods yet (they spin up on demand)
- No error messages in logs

---

### Phase 9: Test with GitHub Action

**Objective**: Verify runners can execute GitHub Actions workflows

**Test Workflow File**: `.github/workflows/test-arc.yml`

```yaml
name: Test ARC on OpenShift
on:
  workflow_dispatch:
  push:
    branches: [main]

jobs:
  test-runner:
    # Use the installation name from deployment
    runs-on: github-arc-runners
    steps:
      - name: Checkout code
        uses: actions/checkout@v4
      
      - name: Display runner info
        run: |
          echo "🎉 Running on ARC runner in OpenShift!"
          echo "Runner name: $RUNNER_NAME"
          echo "Runner OS: $RUNNER_OS"
          echo "Runner arch: $RUNNER_ARCH"
          uname -a
          
      - name: Check security context
        run: |
          echo "Current user: $(whoami)"
          echo "User ID: $(id -u)"
          echo "Group ID: $(id -g)"
          echo "Groups: $(groups)"
          
      - name: Test basic commands
        run: |
          pwd
          ls -la
          env | sort
```

**Testing Steps**:
1. Create the workflow file in your GitHub repository
2. Commit and push to trigger the workflow
3. Navigate to Actions tab in GitHub
4. Watch the workflow execution

**Monitoring Commands**:
```bash
# Watch for runner pods to spin up
watch -n 2 "oc get pods -n ${GITHUB_ARC_RUNNER_NAMESPACE}"

# Check runner pod logs when it appears
oc logs -n "${GITHUB_ARC_RUNNER_NAMESPACE}" -l app.kubernetes.io/component=runner -f
```

**Success Criteria**:
- Workflow triggers successfully
- Runner pod spins up in OpenShift
- Workflow completes successfully
- Runner pod terminates after job completion
- User ID is 1001, Group ID is 123

---

### Phase 10: Deploy Additional Runner Groups (Optional)

**Objective**: Deploy additional runner scale sets for different workloads

**Use Cases**:
- Separate runners for different teams
- Different resource allocations
- Different security contexts
- Isolated workloads

**Commands**:
```bash
# Set new environment variables
export GITHUB_ARC_RUNNER_NAMESPACE_ADDITIONAL="github-arc-runners-additional"
export GITHUB_ARC_RUNNER_INSTALLATION_NAME_ADDITIONAL="github-arc-runners-additional"

# Deploy additional runners
helm install "${GITHUB_ARC_RUNNER_INSTALLATION_NAME_ADDITIONAL}" \
  --namespace "${GITHUB_ARC_RUNNER_NAMESPACE_ADDITIONAL}" \
  --create-namespace \
  --set githubConfigUrl="${GITHUB_CONFIG_URL}" \
  --set githubConfigSecret.github_token="${GITHUB_PAT}" \
  --set controllerServiceAccount.name="${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}-gha-rs-controller" \
  --set controllerServiceAccount.namespace="${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -f values.yaml \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set

# Bind ClusterRole
oc policy add-role-to-user system:openshift:scc:github-arc \
  -z ${GITHUB_ARC_RUNNER_INSTALLATION_NAME_ADDITIONAL}-gha-rs-no-permission \
  --role-namespace=${GITHUB_ARC_RUNNER_NAMESPACE_ADDITIONAL}

# Verify
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
oc get all -n "${GITHUB_ARC_RUNNER_NAMESPACE_ADDITIONAL}"
```

**Success Criteria**:
- Additional listener pod in system namespace
- New runner namespace created
- Can target new runners with `runs-on: github-arc-runners-additional`

---

## Post-Deployment Tasks

### Monitoring and Observability

**Set up monitoring**:
```bash
# Watch system namespace
oc get events -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" --watch

# Watch runner namespace
oc get events -n "${GITHUB_ARC_RUNNER_NAMESPACE}" --watch

# Check resource usage
oc adm top pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
oc adm top pods -n "${GITHUB_ARC_RUNNER_NAMESPACE}"
```

### Scaling Configuration

**Adjust runner scaling** (optional):
```bash
# Update runner scale set with custom scaling
helm upgrade "${GITHUB_ARC_RUNNER_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_RUNNER_NAMESPACE}" \
  --set minRunners=1 \
  --set maxRunners=10 \
  --reuse-values \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set
```

### Backup Configuration

**Save deployment configuration**:
```bash
# Export current configuration
helm get values "${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}" \
  -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" > arc-system-values-backup.yaml

helm get values "${GITHUB_ARC_RUNNER_INSTALLATION_NAME}" \
  -n "${GITHUB_ARC_RUNNER_NAMESPACE}" > arc-runner-values-backup.yaml

# Export SCC and ClusterRole
oc get scc github-arc -o yaml > github-arc-scc-backup.yaml
oc get clusterrole system:openshift:scc:github-arc -o yaml > github-arc-clusterrole-backup.yaml
```

---

## Troubleshooting Guide

### Issue: Pods stuck in Pending state

**Symptoms**: Runner pods don't start, remain in Pending

**Diagnosis**:
```bash
oc describe pod <pod-name> -n "${GITHUB_ARC_RUNNER_NAMESPACE}"
```

**Common Causes**:
1. SCC not applied correctly
2. ServiceAccount lacks permissions
3. Resource constraints

**Solutions**:
```bash
# Verify SCC
oc get scc github-arc

# Check ServiceAccount permissions
oc describe sa ${GITHUB_ARC_RUNNER_INSTALLATION_NAME}-gha-rs-no-permission \
  -n "${GITHUB_ARC_RUNNER_NAMESPACE}"

# Check node resources
oc describe nodes
```

---

### Issue: Runners not picking up jobs

**Symptoms**: Workflow queued but no runner starts

**Diagnosis**:
```bash
# Check listener logs
oc logs -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -l app.kubernetes.io/part-of=gha-rs-${GITHUB_ARC_RUNNER_INSTALLATION_NAME}

# Check controller logs
oc logs -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -l app.kubernetes.io/name=gha-rs-controller
```

**Common Causes**:
1. GitHub PAT expired or insufficient permissions
2. Incorrect githubConfigUrl
3. Listener not connected to GitHub
4. Wrong `runs-on` label in workflow

**Solutions**:
```bash
# Verify GitHub connection
oc logs -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -l app.kubernetes.io/part-of=gha-rs-${GITHUB_ARC_RUNNER_INSTALLATION_NAME} | grep -i "connect"

# Update GitHub PAT if needed
kubectl create secret generic github-secret \
  --from-literal=github_token="${NEW_GITHUB_PAT}" \
  -n "${GITHUB_ARC_RUNNER_NAMESPACE}" \
  --dry-run=client -o yaml | oc apply -f -

# Restart listener
oc rollout restart deployment -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
```

---

### Issue: Permission denied errors

**Symptoms**: Runner starts but fails with permission errors

**Diagnosis**:
```bash
# Check pod security context
oc get pod <runner-pod> -n "${GITHUB_ARC_RUNNER_NAMESPACE}" -o yaml | grep -A 10 securityContext

# Check SCC assignment
oc get pod <runner-pod> -n "${GITHUB_ARC_RUNNER_NAMESPACE}" \
  -o jsonpath='{.metadata.annotations.openshift\.io/scc}'
```

**Common Causes**:
1. SCC not assigned to pod
2. RoleBinding missing
3. Wrong uid/gid in values.yaml

**Solutions**:
```bash
# Verify RoleBinding
oc get rolebinding -n "${GITHUB_ARC_RUNNER_NAMESPACE}"

# Re-apply RoleBinding
oc policy add-role-to-user system:openshift:scc:github-arc \
  -z ${GITHUB_ARC_RUNNER_INSTALLATION_NAME}-gha-rs-no-permission \
  --role-namespace=${GITHUB_ARC_RUNNER_NAMESPACE}

# Delete and recreate pod
oc delete pod <runner-pod> -n "${GITHUB_ARC_RUNNER_NAMESPACE}"
```

---

### Issue: Image pull errors

**Symptoms**: Cannot pull runner image from ghcr.io

**Diagnosis**:
```bash
oc describe pod <pod-name> -n "${GITHUB_ARC_RUNNER_NAMESPACE}" | grep -A 5 "Events:"
```

**Common Causes**:
1. Network connectivity issues
2. Rate limiting from ghcr.io
3. Image doesn't exist

**Solutions**:
```bash
# Test connectivity
oc run test-curl --image=curlimages/curl --rm -it -- curl -I https://ghcr.io

# Check if image exists
oc run test-pull --image=ghcr.io/actions/actions-runner:latest --rm -it -- /bin/sh

# Use image pull secret if needed (for private images)
oc create secret docker-registry ghcr-secret \
  --docker-server=ghcr.io \
  --docker-username=<username> \
  --docker-password=<token> \
  -n "${GITHUB_ARC_RUNNER_NAMESPACE}"
```

---

## Maintenance Procedures

### Updating ARC Components

**Update controller**:
```bash
# Check current version
helm list -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"

# Update to latest version
helm upgrade "${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set-controller

# Verify update
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
```

**Update runners**:
```bash
# Update runner scale set
helm upgrade "${GITHUB_ARC_RUNNER_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_RUNNER_NAMESPACE}" \
  --reuse-values \
  -f values.yaml \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set

# Verify update
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" | grep listener
```

### Rotating GitHub PAT

```bash
# Create new secret with updated PAT
export NEW_GITHUB_PAT="<new_pat>"

kubectl create secret generic github-secret \
  --from-literal=github_token="${NEW_GITHUB_PAT}" \
  -n "${GITHUB_ARC_RUNNER_NAMESPACE}" \
  --dry-run=client -o yaml | oc apply -f -

# Restart listener to pick up new secret
oc delete pod -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -l app.kubernetes.io/part-of=gha-rs-${GITHUB_ARC_RUNNER_INSTALLATION_NAME}
```

### Cleanup/Uninstall

```bash
# Uninstall runners
helm uninstall "${GITHUB_ARC_RUNNER_INSTALLATION_NAME}" \
  -n "${GITHUB_ARC_RUNNER_NAMESPACE}"

# Uninstall system
helm uninstall "${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}" \
  -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"

# Delete namespaces
oc delete namespace "${GITHUB_ARC_RUNNER_NAMESPACE}"
oc delete namespace "${GITHUB_ARC_SYSTEM_NAMESPACE}"

# Remove ClusterRole and SCC
oc delete clusterrole system:openshift:scc:github-arc
oc delete scc github-arc
```

---

## Security Best Practices

1. **Rotate GitHub PAT regularly** (every 90 days recommended)
2. **Use organization-level runners** when possible for better control
3. **Implement network policies** to restrict runner network access
4. **Monitor runner logs** for suspicious activity
5. **Use separate runner groups** for different security zones
6. **Keep ARC components updated** to latest stable versions
7. **Limit PAT permissions** to minimum required scope
8. **Use secrets management** for sensitive data in workflows
9. **Implement resource quotas** to prevent resource exhaustion
10. **Regular security audits** of SCC and RBAC configurations

---

## Success Metrics

Track these metrics to ensure successful deployment:

- **Deployment Success Rate**: 100% of components deployed successfully
- **Runner Availability**: Runners spin up within 30 seconds of job trigger
- **Job Success Rate**: >95% of jobs complete successfully
- **Security Compliance**: All pods use custom SCC, no privilege escalation
- **Resource Utilization**: Runners use <80% of allocated resources
- **Uptime**: Controller and listener maintain >99.9% uptime

---

## Next Steps

After successful deployment:

1. **Document your configuration** - Save all YAML files and commands used
2. **Train your team** - Share this guide with developers who will use the runners
3. **Set up monitoring** - Implement alerting for runner failures
4. **Create runbooks** - Document common issues and solutions
5. **Plan for scaling** - Determine when additional runner groups are needed
6. **Schedule maintenance** - Plan regular updates and PAT rotation
7. **Review security** - Conduct periodic security audits

---

## Additional Resources

- [GitHub ARC Documentation](https://docs.github.com/en/actions/hosting-your-own-runners/managing-self-hosted-runners-with-actions-runner-controller)
- [OpenShift Security Context Constraints](https://docs.openshift.com/container-platform/latest/authentication/managing-security-context-constraints.html)
- [Helm Documentation](https://helm.sh/docs/)
- [GitHub Actions Documentation](https://docs.github.com/en/actions)
- [Original Red Hat Article](https://developers.redhat.com/articles/2025/02/17/how-securely-deploy-github-arc-openshift)

---

## Appendix: Quick Reference Commands

```bash
# Check deployment status
oc get pods -n github-arc-system
oc get pods -n github-arc-runners

# View logs
oc logs -n github-arc-system -l app.kubernetes.io/name=gha-rs-controller
oc logs -n github-arc-system -l app.kubernetes.io/part-of=gha-rs-github-arc-runners

# Check SCC assignment
oc get pod <pod-name> -n github-arc-runners -o jsonpath='{.metadata.annotations.openshift\.io/scc}'

# List Helm releases
helm list -n github-arc-system
helm list -n github-arc-runners

# Check resource usage
oc adm top pods -n github-arc-system
oc adm top pods -n github-arc-runners

# View events
oc get events -n github-arc-system --sort-by='.lastTimestamp'
oc get events -n github-arc-runners --sort-by='.lastTimestamp'