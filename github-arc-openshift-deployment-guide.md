# GitHub ARC on OpenShift - Deployment Guide

This guide provides step-by-step instructions for securely deploying GitHub Action Runner Controller (ARC) on OpenShift, based on the Red Hat Developer article.

## Overview

GitHub Actions Runner Controller (ARC) enables self-hosted deployments to run CI/CD workloads in your own environment. This guide addresses the security context constraints (SCCs) required for OpenShift deployment.

## Architecture

ARC consists of three main components deployed across namespaces:

1. **The Controller**: Orchestrates lifecycle of custom resources:
   - `AutoscalingListener`
   - `AutoscalingRunnerSet`
   - `EphemeralRunner`
   - `EphemeralRunnerSet`

2. **The Listener**: Queues and assigns jobs to `EphemeralRunner`s when actions are triggered from GitHub

3. **The Runners**: Helm chart scale sets - containers that execute workflow jobs on demand

The controller and listener are deployed together in a single namespace (ARC system). There is one primary controller and N listeners depending on the number of runner groups.

## Prerequisites

Before starting, ensure you have:
- Access to an OpenShift cluster with admin privileges
- `oc` CLI tool installed and configured
- `helm` CLI tool installed
- GitHub Personal Access Token (PAT) with appropriate permissions
- GitHub repository or organization URL

## Deployment Steps

### Step 1: Set Environment Variables

Export the following variables to reference in Helm charts:

```bash
export GITHUB_ARC_SYSTEM_NAMESPACE="ibm-github-arc-system"
export GITHUB_ARC_SYSTEM_INSTALLATION_NAME="github-arc-system"
export GITHUB_ARC_RUNNER_NAMESPACE="ibm-github-arc-runners"
export GITHUB_ARC_RUNNER_INSTALLATION_NAME="github-arc-runners"
```

**Note**: The `GITHUB_ARC_RUNNER_INSTALLATION_NAME` value will be surfaced in the GitHub Actions UI and referenced in Action YAML definitions.

### Step 2: Create Custom SecurityContextConstraint

Out-of-the-box ARC runner images specify user ID `1001` and group ID `123`. OpenShift doesn't allow containers to execute with these IDs by default.

Create a custom SCC based on the `restricted` profile:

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

Apply the SCC:
```bash
oc apply -f github-arc-scc.yaml
```

### Step 3: Define ClusterRole

Create a ClusterRole that allows use of the custom SCC:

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

Apply the ClusterRole:
```bash
oc apply -f github-arc-clusterrole.yaml
```

### Step 4: Deploy the ARC System

Deploy the ARC system (controller and listener) using Helm:

```bash
GITHUB_CONFIG_URL="https://github.com/<your_enterprise/org/repo>"
GITHUB_PAT="<PAT>"

helm install "${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  --create-namespace \
  --set ServiceAccount.name="${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}-gha-rs-controller" \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set-controller
```

After deployment, verify a single pod is running in the system namespace:
```bash
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
```

### Step 5: Create values.yaml for Runners

Create a `values.yaml` file to override runner image specs:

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

This configuration:
- Drops all capabilities from the container
- Sets `runAsNonRoot: true`
- Forces `runAsUser: 1001` and `runAsGroup: 123`

### Step 6: Deploy ARC Runners

Deploy the runners with custom security settings:

```bash
GITHUB_CONFIG_URL="https://github.com/<your_enterprise/org/repo>"
GITHUB_PAT="<PAT>"

helm install "${GITHUB_ARC_RUNNER_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_RUNNER_NAMESPACE}" \
  --create-namespace \
  --set githubConfigUrl="${GITHUB_CONFIG_URL}" \
  --set githubConfigSecret.github_token="${GITHUB_PAT}" \
  --set controllerServiceAccount.name="${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}-gha-rs-controller" \
  --set controllerServiceAccount.namespace="${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -f values.yaml \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set
```

### Step 7: Bind ClusterRole to ServiceAccount

Add a policy binding to allow runners to use the custom ClusterRole:

```bash
oc policy add-role-to-user system:openshift:scc:github-arc -z ${GITHUB_ARC_RUNNER_INSTALLATION_NAME}-gha-rs-no-permission --role-namespace=${GITHUB_ARC_RUNNER_NAMESPACE}
```

Verify deployment - you should see both controller and listener pods:
```bash
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
```

### Step 8: Test the ARC

Create a test GitHub Action workflow in your repository:

```yaml
name: ARC Demo
on:
  workflow_dispatch:
jobs:
  Explore-GitHub-Actions:
    # Use the INSTALLATION_NAME from the previous step
    runs-on: github-arc-runners
    steps:
    - run: echo "🎉 This job uses runner scale set runners on OpenShift!"
```

Execute the action in GitHub UI. You should see a pod spin up in the ARC runners namespace to execute the job.

### Step 9: Deploy Additional Runners (Optional)

To deploy additional runner groups:

1. Set environment variables for the additional runners:
```bash
export GITHUB_ARC_SYSTEM_INSTALLATION_NAME="github-arc-system"
export GITHUB_ARC_RUNNER_NAMESPACE_ADDITIONAL="ibm-github-arc-runners-additional"
export GITHUB_ARC_RUNNER_INSTALLATION_NAME_ADDITIONAL="github-arc-runners-additional"
```

2. Deploy using the same Helm command with new variables:
```bash
GITHUB_CONFIG_URL="https://github.com/<your_enterprise/org/repo>"
GITHUB_PAT="<PAT>"

helm install "${GITHUB_ARC_RUNNER_INSTALLATION_NAME_ADDITIONAL}" \
  --namespace "${GITHUB_ARC_RUNNER_NAMESPACE_ADDITIONAL}" \
  --create-namespace \
  --set githubConfigUrl="${GITHUB_CONFIG_URL}" \
  --set githubConfigSecret.github_token="${GITHUB_PAT}" \
  --set controllerServiceAccount.name="${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}-gha-rs-controller" \
  --set controllerServiceAccount.namespace="${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -f values.yaml \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set
```

3. Bind the ClusterRole:
```bash
oc policy add-role-to-user system:openshift:scc:github-arc -z ${GITHUB_ARC_RUNNER_INSTALLATION_NAME_ADDITIONAL}-gha-rs-no-permission --role-namespace=${GITHUB_ARC_RUNNER_NAMESPACE_ADDITIONAL}
```

4. Verify additional listener pod:
```bash
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
```

5. Test by updating workflow to use the new runner:
```yaml
runs-on: github-arc-runners-additional
```

## Key Security Considerations

1. **Custom SCC**: Forces specific uid/gid (1001/123) to match runner image requirements
2. **Capability Dropping**: Removes ALL capabilities for enhanced security
3. **Non-root Execution**: Ensures containers run as non-root user
4. **Privilege Escalation**: Disabled to prevent security vulnerabilities
5. **ClusterRole Binding**: Limits SCC usage to specific ServiceAccounts

## Troubleshooting

### Pods not starting
- Check SCC is applied: `oc get scc github-arc`
- Verify ClusterRole binding: `oc get rolebinding -n <namespace>`
- Check pod events: `oc describe pod <pod-name> -n <namespace>`

### Runners not picking up jobs
- Verify listener pod is running in system namespace
- Check GitHub PAT has correct permissions
- Ensure `githubConfigUrl` matches your repository/org
- Verify `runs-on` label in workflow matches installation name

### Permission errors
- Ensure ServiceAccount has ClusterRole binding
- Check SCC allows required capabilities
- Verify uid/gid match between SCC and container spec

## Summary

This deployment provides a secure way to run GitHub Actions on OpenShift infrastructure by:
- Creating custom security contexts that work with OpenShift's security model
- Enabling independent runner groups for different workloads
- Maintaining security through capability dropping and non-root execution
- Providing scalable, on-demand runner infrastructure

## References

- Original Article: https://developers.redhat.com/articles/2025/02/17/how-securely-deploy-github-arc-openshift
- GitHub ARC Documentation: https://docs.github.com/en/actions/hosting-your-own-runners/managing-self-hosted-runners-with-actions-runner-controller
- OpenShift Security Context Constraints: https://docs.openshift.com/container-platform/latest/authentication/managing-security-context-constraints.html