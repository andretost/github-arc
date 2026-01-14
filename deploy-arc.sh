#!/bin/bash
# GitHub ARC Deployment Script for OpenShift
# This script deploys GitHub Action Runner Controller with IBM namespace conventions

set -e  # Exit on error

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}GitHub ARC OpenShift Deployment${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""

# Check if GitHub PAT is provided
if [ -z "$GITHUB_PAT" ]; then
    echo -e "${RED}ERROR: GITHUB_PAT environment variable is not set${NC}"
    echo ""
    echo "Please set your GitHub Personal Access Token:"
    echo "  export GITHUB_PAT='your_github_pat_here'"
    echo ""
    exit 1
fi

# Set environment variables
export GITHUB_ARC_SYSTEM_NAMESPACE="ibm-github-arc-system"
export GITHUB_ARC_SYSTEM_INSTALLATION_NAME="github-arc-system"
export GITHUB_ARC_RUNNER_NAMESPACE="ibm-github-arc-runners"
export GITHUB_ARC_RUNNER_INSTALLATION_NAME="github-arc-runners"
export GITHUB_CONFIG_URL="https://github.ibm.com/andretost"

echo -e "${YELLOW}Configuration:${NC}"
echo "  System Namespace: ${GITHUB_ARC_SYSTEM_NAMESPACE}"
echo "  Runner Namespace: ${GITHUB_ARC_RUNNER_NAMESPACE}"
echo "  GitHub URL: ${GITHUB_CONFIG_URL}"
echo "  Installation Name: ${GITHUB_ARC_RUNNER_INSTALLATION_NAME}"
echo ""

# Verify prerequisites
echo -e "${YELLOW}Verifying prerequisites...${NC}"

# Check oc authentication
if ! oc whoami &> /dev/null; then
    echo -e "${RED}ERROR: Not authenticated to OpenShift cluster${NC}"
    echo "Please run: oc login"
    exit 1
fi
echo -e "${GREEN}✓${NC} OpenShift authentication verified ($(oc whoami))"

# Check if SCC exists
if ! oc get scc github-arc &> /dev/null; then
    echo -e "${RED}ERROR: SecurityContextConstraint 'github-arc' not found${NC}"
    echo "Please run: oc apply -f github-arc-scc.yaml"
    exit 1
fi
echo -e "${GREEN}✓${NC} SecurityContextConstraint 'github-arc' exists"

# Check if ClusterRole exists
if ! oc get clusterrole system:openshift:scc:github-arc &> /dev/null; then
    echo -e "${RED}ERROR: ClusterRole 'system:openshift:scc:github-arc' not found${NC}"
    echo "Please run: oc apply -f github-arc-clusterrole.yaml"
    exit 1
fi
echo -e "${GREEN}✓${NC} ClusterRole 'system:openshift:scc:github-arc' exists"

# Check if values.yaml exists
if [ ! -f "values.yaml" ]; then
    echo -e "${RED}ERROR: values.yaml file not found${NC}"
    exit 1
fi
echo -e "${GREEN}✓${NC} values.yaml file exists"

echo ""
echo -e "${YELLOW}========================================${NC}"
echo -e "${YELLOW}Phase 1: Deploy ARC System${NC}"
echo -e "${YELLOW}========================================${NC}"
echo ""

# Deploy ARC system (controller)
echo "Deploying ARC controller..."
helm install "${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  --create-namespace \
  --set ServiceAccount.name="${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}-gha-rs-controller" \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set-controller

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓${NC} ARC system deployed successfully"
else
    echo -e "${RED}✗${NC} Failed to deploy ARC system"
    exit 1
fi

echo ""
echo "Waiting for controller pod to be ready..."
sleep 5

# Wait for controller pod
oc wait --for=condition=ready pod \
  -l app.kubernetes.io/name=gha-rs-controller \
  -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  --timeout=300s

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓${NC} Controller pod is ready"
else
    echo -e "${RED}✗${NC} Controller pod failed to become ready"
    echo "Checking pod status..."
    oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"
    exit 1
fi

echo ""
echo -e "${YELLOW}========================================${NC}"
echo -e "${YELLOW}Phase 2: Deploy ARC Runners${NC}"
echo -e "${YELLOW}========================================${NC}"
echo ""

# Deploy ARC runners
echo "Deploying ARC runners..."
helm install "${GITHUB_ARC_RUNNER_INSTALLATION_NAME}" \
  --namespace "${GITHUB_ARC_RUNNER_NAMESPACE}" \
  --create-namespace \
  --set githubConfigUrl="${GITHUB_CONFIG_URL}" \
  --set githubConfigSecret.github_token="${GITHUB_PAT}" \
  --set controllerServiceAccount.name="${GITHUB_ARC_SYSTEM_INSTALLATION_NAME}-gha-rs-controller" \
  --set controllerServiceAccount.namespace="${GITHUB_ARC_SYSTEM_NAMESPACE}" \
  -f values.yaml \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓${NC} ARC runners deployed successfully"
else
    echo -e "${RED}✗${NC} Failed to deploy ARC runners"
    exit 1
fi

echo ""
echo "Waiting for listener pod to be ready..."
sleep 5

# Check for listener pod
LISTENER_POD=$(oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}" -l app.kubernetes.io/part-of=gha-rs-${GITHUB_ARC_RUNNER_INSTALLATION_NAME} -o name 2>/dev/null | head -1)

if [ -n "$LISTENER_POD" ]; then
    echo -e "${GREEN}✓${NC} Listener pod created: ${LISTENER_POD}"
else
    echo -e "${YELLOW}⚠${NC} Listener pod not yet visible (this may take a moment)"
fi

echo ""
echo -e "${YELLOW}========================================${NC}"
echo -e "${YELLOW}Phase 3: Configure Permissions${NC}"
echo -e "${YELLOW}========================================${NC}"
echo ""

# Add role binding
echo "Adding role binding for runner ServiceAccount..."
oc policy add-role-to-user system:openshift:scc:github-arc \
  -z ${GITHUB_ARC_RUNNER_INSTALLATION_NAME}-gha-rs-no-permission \
  --role-namespace=${GITHUB_ARC_RUNNER_NAMESPACE}

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓${NC} Role binding created successfully"
else
    echo -e "${RED}✗${NC} Failed to create role binding"
    exit 1
fi

echo ""
echo -e "${YELLOW}========================================${NC}"
echo -e "${YELLOW}Deployment Verification${NC}"
echo -e "${YELLOW}========================================${NC}"
echo ""

echo "System namespace pods:"
oc get pods -n "${GITHUB_ARC_SYSTEM_NAMESPACE}"

echo ""
echo "Runner namespace resources:"
oc get all -n "${GITHUB_ARC_RUNNER_NAMESPACE}"

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Deployment Complete!${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo "Next steps:"
echo "1. Create a test workflow in your GitHub repository"
echo "2. Use 'runs-on: ${GITHUB_ARC_RUNNER_INSTALLATION_NAME}' in your workflow"
echo "3. Trigger the workflow and watch for runner pods to spin up"
echo ""
echo "Monitoring commands:"
echo "  oc get pods -n ${GITHUB_ARC_SYSTEM_NAMESPACE}"
echo "  oc get pods -n ${GITHUB_ARC_RUNNER_NAMESPACE}"
echo "  oc logs -n ${GITHUB_ARC_SYSTEM_NAMESPACE} -l app.kubernetes.io/name=gha-rs-controller"
echo ""